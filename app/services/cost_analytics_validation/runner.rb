# frozen_string_literal: true

module CostAnalyticsValidation
  # Signs in to one FAT environment, reads the Margin Report, then reads every
  # Cost Analytics generic group for those same quarters and compares them.
  class Runner
    def initialize(run, browser: nil, margin_reader: nil, cost_reader: nil)
      @run = run
      @browser = browser || FatValidation::Selenium::SeleniumRunner.new(visible: run.visible)
      @margin_reader = margin_reader
      @cost_reader = cost_reader
    end

    def call
      return unless mark_running

      fat = FatValidation::FatEnvironment.new(environment: @run.environment, team_id: @run.team_id)
      driver = @browser.start
      FatValidation::Selenium::AuthenticationHandler.new(driver, fat).login

      progress("Reading #{@run.environment} Margin Report")
      margin = read_margin(driver, fat)
      raise Error, "Margin Report did not show both quarters." if margin.baseline_quarter.blank? || margin.comparitor_quarter.blank?

      progress("Reading Cost Analytics for #{margin.baseline_quarter} vs #{margin.comparitor_quarter}")
      groups = read_cost(driver, fat, margin)
      assert_structure!(groups)

      result = Comparator.new.compare(margin: margin, groups: groups)
      margin_path = write_margin(margin)
      cost_path = write_cost(groups, margin)
      result_path = write_result(result, margin_path, cost_path)
      finish!(result, margin, groups, margin_path, cost_path, result_path)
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

    def read_cost(driver, fat, margin)
      reader = @cost_reader || Selenium::GrandTotalExtractor.new(driver, fat)
      reader.extract(baseline_quarter: margin.baseline_quarter, comparitor_quarter: margin.comparitor_quarter) do |index, total, name|
        progress("Cost Analytics #{index}/#{total}: #{name}")
      end
    end

    def assert_structure!(groups)
      return if groups.any? { |group| Metrics.complete?(group.metrics) }

      raise MissingReportError, "Cost Analytics did not show six grand-total tables for any generic group on #{@run.environment}."
    end

    def write_margin(margin)
      path = storage.join(file_name("margin"))
      MarginReportValidation::SheetWriter.new(margin, team_id: @run.team_id).write(path)
    end

    def write_cost(groups, margin)
      path = storage.join(file_name("cost_analytics"))
      SheetWriter.new(groups, team_id: @run.team_id, environment: @run.environment,
                      baseline_quarter: margin.baseline_quarter, comparitor_quarter: margin.comparitor_quarter).write(path)
    end

    def write_result(result, margin_path, cost_path)
      path = storage.join(file_name("comparison"))
      ResultWorkbook.new(result, run: @run, margin_file: margin_path.basename.to_s, cost_file: cost_path.basename.to_s).write(path)
    end

    def finish!(result, margin, groups, margin_path, cost_path, result_path)
      counts = result.counts
      problem = counts[:mismatched_cells] + counts[:missing_cells]
      @run.update!(
        status: :completed,
        margin_file: margin_path.basename.to_s,
        cost_file: cost_path.basename.to_s,
        result_file: result_path.basename.to_s,
        total_groups: counts[:total_groups],
        total_cells: counts[:total_cells],
        matched_cells: counts[:matched_cells],
        rounded_cells: counts[:rounded_cells],
        mismatched_cells: counts[:mismatched_cells],
        missing_cells: counts[:missing_cells],
        extraction_details: {
          "baseline_quarter" => margin.baseline_quarter,
          "comparitor_quarter" => margin.comparitor_quarter,
          "margin_rows" => margin.rows.size,
          "margin_url" => margin.url,
          "groups" => groups.size,
          "extracted_at" => Time.current.iso8601
        },
        summary: counts.merge(
          "baseline_quarter" => margin.baseline_quarter,
          "comparitor_quarter" => margin.comparitor_quarter,
          "rounding_note" => ROUNDING_NOTE,
          "differences" => result.differences.first(200).map { |row, cell| difference_payload(row, cell) }
        ),
        progress_message: problem.zero? ? "All totals align" : "Differences found",
        completed_at: Time.current
      )
    end

    def difference_payload(row, cell)
      {
        "group" => row.group,
        "metric" => cell.label,
        "quarter" => cell.quarter,
        "cost" => cell.cost,
        "margin" => cell.margin,
        "difference" => cell.difference,
        "status" => cell.status
      }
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
      Rails.logger.error("[CostAnalyticsValidation] run=#{@run.id} failed: #{error.class.name}")
    end

    def progress(message)
      @run.update_column(:progress_message, message) unless @run.reload.finished?
    end

    def storage
      CostAnalyticsValidation.storage_dir
    end

    def file_name(kind)
      "team#{@run.team_id}_run#{@run.id}_#{@run.environment}_#{kind}_#{Time.current.strftime('%Y%m%d-%H%M%S')}.xlsx"
    end

    def safe_message(error)
      text = "#{error.class.name.demodulize}: #{error.message}"
      FatValidation::FatEnvironment.secret_values.each { |secret| text = text.gsub(secret, "[filtered]") }
      text.truncate(500)
    end
  end
end
