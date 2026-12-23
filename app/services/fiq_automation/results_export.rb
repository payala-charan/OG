# frozen_string_literal: true

require "csv"
require "caxlsx"

module FiqAutomation
  # One row per combination, the same columns as the results table.
  class ResultsExport
    HEADERS = [
      "Seq", "Group", "Quarter", "Strategy", "Tier", "Filters", "Filter count", "Rows", "Status",
      "FIQ version name", "FIQ history id", "Live total units", "Saved total units",
      "Live cost difference", "Saved cost difference", "Live margin difference", "Saved margin difference",
      "Live total purchase cost", "Saved total purchase cost", "Live total margin", "Saved total margin",
      "Flash message", "Error", "Page URL", "Duration (ms)", "Scenario", "Failed checks", "Checks", "Files"
    ].freeze

    DIFF_HEADERS = [ "Seq", "Scenario", "Strategy", "Kind", "Check", "Row", "Row id", "Field", "Expected", "Actual" ].freeze

    DECIMAL_KEYS = %w[total_units blended_conversion_cost_diff blended_conversion_margin_diff total_purchase_cost total_margin].freeze

    def initialize(run, combinations)
      @run = run
      @combinations = combinations
    end

    def csv
      CSV.generate do |csv|
        csv << HEADERS
        each_row { |row| csv << row.map { |value| value.is_a?(BigDecimal) ? value.to_s("F") : value } }
      end
    end

    def xlsx
      package = Axlsx::Package.new
      workbook = package.workbook
      header = workbook.styles.add_style(b: true, fg_color: "FFFFFF", bg_color: "2B2D42")
      workbook.add_worksheet(name: "Combinations") do |sheet|
        sheet.add_row HEADERS, style: header
        each_row { |row| sheet.add_row row.map { |value| value.is_a?(BigDecimal) ? value.to_s("F") : value }, types: [ :string ] * row.size }
      end
      if @combinations.where.not(diffs: []).exists?
        workbook.add_worksheet(name: "Diffs") do |sheet|
          sheet.add_row DIFF_HEADERS, style: header
          @combinations.where.not(diffs: []).find_each(batch_size: 500) do |combination|
            Array(combination.diffs).each do |diff|
              values = [ combination.seq, combination.scenario_name, combination.strategy, diff["warning"] ? "warning" : "diff",
                         diff["check"], diff["row"], diff["id"], diff["field"], diff["expected"], diff["actual"] ]
              sheet.add_row values, types: [ :string ] * values.size
            end
          end
        end
      end
      package.to_stream.read
    end

    def filename(extension)
      "fiq-automation-run-#{@run.id}.#{extension}"
    end

    private

    def each_row
      @combinations.find_each(batch_size: 500) do |combination|
        yield row_for(combination)
      end
    end

    def row_for(combination)
      live = combination.totals_live || {}
      saved = combination.totals_saved || {}
      totals = DECIMAL_KEYS.flat_map { |key| [ live[key], saved[key] ] }
      [
        combination.seq, combination.group, combination.quarter, combination.strategy, combination.tier,
        combination.filters.to_json, combination.filter_count, combination.row_count, combination.status,
        combination.fiq_version_name, combination.fiq_history_id, *totals,
        combination.flash_message, combination.error_message, combination.page_url, combination.duration_ms,
        combination.scenario_name, combination.failed_checks.join(", "), combination.checks.presence&.to_json, combination.artifacts_path
      ]
    end
  end
end
