# frozen_string_literal: true

module CostAnalyticsDetail
  # Signs in to one FAT environment, takes the two quarters from its Margin
  # Report, then stores every row of the six grand-total tables for every
  # generic group on Cost Analytics.
  class Runner
    def initialize(run, browser: nil, margin_reader: nil, table_reader: nil)
      @run = run
      @browser = browser || FatValidation::Selenium::SeleniumRunner.new(visible: run.visible)
      @margin_reader = margin_reader
      @table_reader = table_reader
    end

    def call
      return unless mark_running

      fat = FatValidation::FatEnvironment.new(environment: @run.environment, team_id: @run.team_id)
      driver = @browser.start
      FatValidation::Selenium::AuthenticationHandler.new(driver, fat).login

      progress("Reading #{@run.environment} Margin Report for the quarters")
      margin = read_margin(driver, fat)
      if margin.baseline_quarter.blank? || margin.comparitor_quarter.blank?
        raise Error, "Margin Report did not show both quarters."
      end

      progress("Reading Cost Analytics for #{margin.baseline_quarter} vs #{margin.comparitor_quarter}")
      groups = read_groups(driver, fat, margin)
      assert_structure!(groups)

      finish!(margin, groups)
    rescue StandardError => e
      fail!(e)
    ensure
      @browser.quit
    end

    private

    def read_margin(driver, fat)
      return @margin_reader.call(driver, fat) if @margin_reader

      MarginReportValidation::Selenium::ReportExtractor.new(driver, fat).extract
    end

    def read_groups(driver, fat, margin)
      reader = @table_reader || Selenium::TableExtractor.new(driver, fat)
      reader.extract(baseline_quarter: margin.baseline_quarter, comparitor_quarter: margin.comparitor_quarter) do |index, total, name|
        progress("Cost Analytics #{index}/#{total}: #{name}")
      end
    end

    def assert_structure!(groups)
      return if groups.any? { |group| Array(group["tables"]).any? }

      raise MissingReportError, "Cost Analytics did not show any grand-total tables for any generic group on #{@run.environment}."
    end

    def finish!(margin, groups)
      @run.update!(
        status: :completed,
        baseline_quarter: margin.baseline_quarter,
        comparitor_quarter: margin.comparitor_quarter,
        total_groups: groups.size,
        total_tables: groups.sum { |group| Array(group["tables"]).size },
        details: groups,
        progress_message: "Captured #{groups.size} generic groups",
        completed_at: Time.current
      )
    end

    def mark_running
      @run.with_lock do
        next false if @run.finished?

        @run.update!(status: :running, started_at: @run.started_at || Time.current, progress_message: "Opening #{@run.environment}")
        true
      end
    end

    def fail!(error)
      @run.with_lock do
        @run.update!(
          status: :failed,
          error_message: @run.error_message.presence || safe_message(error),
          progress_message: "Failed",
          completed_at: @run.completed_at || Time.current
        )
      end
      Rails.logger.error("[CostAnalyticsDetail] run=#{@run.id} failed: #{error.class.name}")
    end

    def progress(message)
      @run.update_column(:progress_message, message) unless @run.reload.finished?
    end

    def safe_message(error)
      text = "#{error.class.name.demodulize}: #{error.message}"
      FatValidation::FatEnvironment.secret_values.each { |secret| text = text.gsub(secret, "[filtered]") }
      text.truncate(500)
    end
  end
end
