# frozen_string_literal: true

module MarginReportValidation
  # Opens one FAT environment, reads the Margin Report, and saves it as Excel.
  # Staging and production run as separate jobs at the same time; the one that
  # finishes second hands off to the comparison.
  class ExtractionRunner
    WINDOW_SLOTS = { "staging" => 0, "production" => 1 }.freeze

    def initialize(run, environment, quarters: nil, browser: nil, dispatcher: Dispatcher)
      @run = run
      @environment = environment.to_s
      @quarters = Array(quarters).compact
      @browser = browser || FatValidation::Selenium::SeleniumRunner.new(visible: run.visible)
      @dispatcher = dispatcher
      raise Error, "Unknown environment #{@environment}." unless ENVIRONMENTS.include?(@environment)
    end

    def call
      return unless mark_running

      fat = FatValidation::FatEnvironment.new(environment: @environment, team_id: @run.team_id)
      driver = @browser.start
      place_window(driver)
      FatValidation::Selenium::AuthenticationHandler.new(driver, fat).login
      progress("Reading #{@environment} Margin Report")
      table = Selenium::ReportExtractor.new(driver, fat).extract(
        baseline_quarter: @quarters[0], comparitor_quarter: @quarters[1]
      )
      path = MarginReportValidation.storage_dir.join(file_name)
      SheetWriter.new(table, team_id: @run.team_id).write(path)
      hand_off(table, path)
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

    def hand_off(table, path)
      next_step = nil
      @run.with_lock do
        details = @run.extraction_details.merge(@environment => {
          "baseline_quarter" => table.baseline_quarter,
          "comparitor_quarter" => table.comparitor_quarter,
          "rows" => table.rows.size,
          "columns" => table.headers.size,
          "url" => table.url,
          "extracted_at" => table.extracted_at.iso8601
        })
        @run.assign_attributes(extraction_details: details, "#{@environment}_status" => "completed", "#{@environment}_file" => path.basename.to_s)
        next_step = decide_next_step
        @run.save!
      end

      case next_step
      when :realign then @dispatcher.extract(@run, "production", quarters: @run.details_for("staging").values_at("baseline_quarter", "comparitor_quarter"))
      when :compare then @dispatcher.compare(@run)
      end
    end

    def decide_next_step
      other = (ENVIRONMENTS - [ @environment ]).first
      unless @run.side_status(other) == "completed"
        @run.progress_message = "#{@environment.capitalize} saved, waiting for #{other}" unless @run.failed?
        return nil
      end

      staging = @run.details_for("staging").values_at("baseline_quarter", "comparitor_quarter")
      production = @run.details_for("production").values_at("baseline_quarter", "comparitor_quarter")
      if staging != production && staging.all?(&:present?) && !@run.quarters_realigned
        @run.assign_attributes(quarters_realigned: true, production_status: "pending",
                               progress_message: "Production showed #{production.compact.join(' vs ')}; re-reading it for #{staging.join(' vs ')}")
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
      Rails.logger.error("[MarginReportValidation] run=#{@run.id} env=#{@environment} failed: #{error.class.name}")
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

    def file_name
      stamp = Time.current.strftime("%Y%m%d-%H%M%S")
      "team#{@run.team_id}_run#{@run.id}_#{@environment}_#{stamp}.xlsx"
    end

    def safe_message(error)
      text = "#{error.class.name.demodulize}: #{error.message}"
      FatValidation::FatEnvironment.secret_values.each { |secret| text = text.gsub(secret, "[filtered]") }
      text.truncate(500)
    end
  end
end
