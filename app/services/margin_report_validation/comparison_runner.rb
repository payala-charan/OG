# frozen_string_literal: true

module MarginReportValidation
  # Reads the two saved environment workbooks back, compares every cell, and
  # writes the color-coded result workbook into the same folder.
  class ComparisonRunner
    def initialize(run)
      @run = run
    end

    def call
      return if @run.finished?

      staging_path = required_path("staging")
      production_path = required_path("production")
      @run.update!(progress_message: "Comparing staging and production")

      staging = SheetReader.new(staging_path, environment: "staging").read
      production = SheetReader.new(production_path, environment: "production").read
      result = Comparator.new.compare(staging: staging, production: production)

      result_path = MarginReportValidation.storage_dir.join(result_file_name)
      ResultWorkbook.new(result, run: @run, staging_file: staging_path.basename.to_s, production_file: production_path.basename.to_s).write(result_path)

      counts = result.counts
      @run.update!(
        status: :completed,
        result_file: result_path.basename.to_s,
        total_rows: counts[:total_rows],
        total_cells: counts[:total_cells],
        matched_cells: counts[:matched_cells],
        mismatched_cells: counts[:mismatched_cells],
        staging_only_rows: counts[:staging_only_rows],
        production_only_rows: counts[:production_only_rows],
        summary: counts.merge(
          quarters_match: result.quarters_match?,
          differences: result.differences.first(200).map do |row, cell|
            { medication: row.label, column: cell.column, staging: cell.staging, production: cell.production,
              difference: cell.difference, status: cell.status }
          end
        ),
        progress_message: counts[:total_cells] == counts[:matched_cells] ? "All cells match" : "Differences found",
        completed_at: Time.current
      )
    rescue StandardError => e
      @run.update!(status: :failed, error_message: "Comparison: #{e.class.name.demodulize}: #{e.message}".truncate(500),
                   progress_message: "Failed", completed_at: Time.current)
      Rails.logger.error("[MarginReportValidation] run=#{@run.id} comparison failed: #{e.class.name}")
    end

    private

    def required_path(kind)
      @run.file_path(kind) || raise(MissingReportError, "The #{kind} workbook is missing.")
    end

    def result_file_name
      "team#{@run.team_id}_run#{@run.id}_comparison_#{Time.current.strftime('%Y%m%d-%H%M%S')}.xlsx"
    end
  end
end
