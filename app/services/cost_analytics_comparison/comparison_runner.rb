# frozen_string_literal: true

module CostAnalyticsComparison
  # Compares the two stored pulls, writes the color-coded workbook, and marks
  # the run complete with its counts and differences.
  class ComparisonRunner
    def initialize(run)
      @run = run
    end

    def call
      return if @run.finished?

      result = Comparator.new.compare(staging: side("staging"), production: side("production"))
      path = CostAnalyticsComparison.storage_dir.join(result_file_name)
      ResultWorkbook.new(result, run: @run).write(path)

      counts = result.counts
      @run.update!(
        status: :completed,
        result_file: path.basename.to_s,
        total_groups: counts[:total_groups],
        total_rows: counts[:total_rows],
        total_cells: counts[:total_cells],
        matched_cells: counts[:matched_cells],
        mismatched_cells: counts[:mismatched_cells],
        staging_only_cells: counts[:staging_only_cells],
        production_only_cells: counts[:production_only_cells],
        summary: counts.merge(
          quarters_match: result.quarters_match?,
          staging_quarters: result.staging_quarters,
          production_quarters: result.production_quarters,
          differences: result.differences.map { |cell| difference_payload(cell) }
        ),
        progress_message: counts[:matched_cells] == counts[:total_cells] ? "All cells match" : "Differences found",
        completed_at: Time.current
      )
    rescue StandardError => e
      @run.update!(status: :failed, error_message: "Comparison: #{e.class.name.demodulize}: #{e.message}".truncate(500),
                   progress_message: "Failed", completed_at: Time.current)
      Rails.logger.error("[CostAnalyticsComparison] run=#{@run.id} comparison failed: #{e.class.name}")
    end

    private

    def side(environment)
      groups = @run.groups_for(environment)
      raise Error, "The #{environment} pull is missing." if groups.empty?

      { groups: groups, quarters: @run.side_quarters(environment) }
    end

    def difference_payload(cell)
      { group: cell.group, table: cell.table, row: cell.row, column: cell.column,
        staging: cell.staging, production: cell.production, difference: cell.difference, status: cell.status }
    end

    def result_file_name
      "team#{@run.team_id}_run#{@run.id}_comparison_#{Time.current.strftime('%Y%m%d-%H%M%S')}.xlsx"
    end
  end
end
