# frozen_string_literal: true

module CostAnalyticsComparison
  # Opens one FAT environment, reads the two quarters from its Margin Report
  # (or uses the quarters it was given), then reads every grand-total row of
  # every generic group on Cost Analytics. Staging and production run as
  # separate jobs at the same time. The one that finishes second decides the
  # next step: re-read production on staging's quarters if they differ, or
  # compare.
  class ExtractionRunner
    WINDOW_SLOTS = { "staging" => 0, "production" => 1 }.freeze

    def initialize(run, environment, quarters: nil, browser: nil)
      @run = run
      @environment = environment.to_s
      @quarters = Array(quarters).compact
      @browser = browser || FatValidation::Selenium::SeleniumRunner.new(visible: run.visible)
      raise Error, "Unknown environment #{@environment}." unless ENVIRONMENTS.include?(@environment)
    end

    def call
      return unless mark_running

      fat = FatValidation::FatEnvironment.new(environment: @environment, team_id: @run.team_id)
      driver = @browser.start
      place_window(driver)
      FatValidation::Selenium::AuthenticationHandler.new(driver, fat).login

      baseline, comparator = quarters_for(driver, fat)
      progress("Reading Cost Analytics for #{baseline} vs #{comparator}")
      groups = read_groups(driver, fat, baseline, comparator)
      assert_structure!(groups)

      hand_off(groups, baseline, comparator)
    rescue StandardError => e
      fail!(e)
    ensure
      @browser.quit
    end

    private

    def mark_running
      @run.with_lock do
        next false if @run.finished?

        @run.update!(
          status: :running,
          started_at: @run.started_at || Time.current,
          "#{@environment}_status" => "running",
          progress_message: "Opening #{@environment}"
        )
        true
      end
    end

    # A realign run is given staging's quarters and skips the Margin Report.
    def quarters_for(driver, fat)
      return @quarters if @quarters.size == 2 && @quarters.all?(&:present?)

      progress("Reading #{@environment} Margin Report for the quarters")
      margin = MarginReportValidation::Selenium::ReportExtractor.new(driver, fat).extract
      if margin.baseline_quarter.blank? || margin.comparitor_quarter.blank?
        raise Error, "Margin Report on #{@environment} did not show both quarters."
      end

      [ margin.baseline_quarter, margin.comparitor_quarter ]
    end

    def read_groups(driver, fat, baseline, comparator)
      CostAnalyticsDetail::Selenium::TableExtractor.new(driver, fat).extract(
        baseline_quarter: baseline, comparitor_quarter: comparator
      ) do |index, total, name|
        progress("#{@environment.capitalize} Cost Analytics #{index}/#{total}: #{name}")
      end
    end

    def assert_structure!(groups)
      return if groups.any? { |group| Array(group["tables"]).any? }

      raise CostAnalyticsDetail::MissingReportError,
            "Cost Analytics did not show any grand-total tables for any generic group on #{@environment}."
    end

    def hand_off(groups, baseline, comparator)
      next_step = nil
      @run.with_lock do
        details = @run.details.merge(@environment => {
          "baseline_quarter" => baseline,
          "comparitor_quarter" => comparator,
          "groups" => groups,
          "extracted_at" => Time.current.iso8601
        })
        @run.assign_attributes(details: details, "#{@environment}_status" => "completed")
        next_step = decide_next_step
        @run.save!
      end

      case next_step
      when :realign
        staging_quarters = @run.side_quarters("staging")
        CostAnalyticsComparison.extract(@run, "production", quarters: staging_quarters)
      when :compare
        CostAnalyticsComparison.compare(@run)
      end
    end

    def decide_next_step
      other = (ENVIRONMENTS - [ @environment ]).first
      unless @run.side_status(other) == "completed"
        @run.progress_message = "#{@environment.capitalize} saved, waiting for #{other}" unless @run.failed?
        return nil
      end

      staging = @run.side_quarters("staging")
      production = @run.side_quarters("production")
      if staging != production && staging.all?(&:present?) && !@run.quarters_realigned
        @run.assign_attributes(
          quarters_realigned: true,
          production_status: "pending",
          progress_message: "Production showed #{production.compact.join(' vs ')}; re-reading it for #{staging.join(' vs ')}"
        )
        return :realign
      end

      @run.progress_message = "Comparing staging and production"
      :compare
    end

    def fail!(error)
      message = safe_message(error)
      @run.with_lock do
        @run.update!(
          "#{@environment}_status" => "failed",
          status: :failed,
          error_message: @run.error_message.presence || "#{@environment.capitalize}: #{message}",
          progress_message: "Failed",
          completed_at: @run.completed_at || Time.current
        )
      end
      Rails.logger.error("[CostAnalyticsComparison] run=#{@run.id} env=#{@environment} failed: #{error.class.name}")
    end

    def progress(message)
      @run.update_column(:progress_message, message) unless @run.reload.finished?
    end

    def place_window(driver)
      return unless @run.visible

      width = 900
      driver.manage.window.rect = ::Selenium::WebDriver::Rectangle.new(WINDOW_SLOTS.fetch(@environment) * width, 0, width, 1000)
    rescue StandardError
      nil
    end

    def safe_message(error)
      text = "#{error.class.name.demodulize}: #{error.message}"
      FatValidation::FatEnvironment.secret_values.each { |secret| text = text.gsub(secret, "[filtered]") }
      text.truncate(500)
    end
  end
end
