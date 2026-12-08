# frozen_string_literal: true

require "caxlsx"

module CostAnalyticsValidation
  # Color-coded workbook: Summary, Validation, and Differences.
  class ResultWorkbook
    FONT = "Arial"
    COLORS = {
      Comparator::MATCH => { bg: "C6EFCE", fg: "006100" },
      Comparator::ROUNDED => { bg: "DDEBF7", fg: "1F4E79" },
      Comparator::MISMATCH => { bg: "FFC7CE", fg: "9C0006" },
      Comparator::MISSING_ON_MARGIN => { bg: "FFEB9C", fg: "9C5700" },
      Comparator::MISSING_ON_COST => { bg: "FFEB9C", fg: "9C5700" }
    }.freeze
    STATUS_LABELS = {
      Comparator::MATCH => "Match",
      Comparator::ROUNDED => "Match (rounded)",
      Comparator::MISMATCH => "Mismatch",
      Comparator::MISSING_ON_MARGIN => "Missing on Margin Report",
      Comparator::MISSING_ON_COST => "Missing on Cost Analytics"
    }.freeze

    def initialize(result, run:, margin_file:, cost_file:)
      @result = result
      @run = run
      @margin_file = margin_file
      @cost_file = cost_file
    end

    def write(path)
      FileUtils.mkdir_p(File.dirname(path))
      package = Axlsx::Package.new
      package.use_shared_strings = true
      @workbook = package.workbook
      build_styles
      add_summary
      add_validation
      add_differences
      package.serialize(path.to_s)
      path
    end

    private

    def build_styles
      border = { style: :thin, color: "BFBFBF" }
      add = ->(**options) { @workbook.styles.add_style(font_name: FONT, sz: 10, border: border, **options) }
      @styles = {
        title: @workbook.styles.add_style(font_name: FONT, sz: 14, b: true, fg_color: "2B2D42"),
        label: @workbook.styles.add_style(font_name: FONT, sz: 10, b: true),
        plain: @workbook.styles.add_style(font_name: FONT, sz: 10),
        header: add.call(b: true, fg_color: "FFFFFF", bg_color: "2B2D42", alignment: { horizontal: :center, vertical: :center, wrap_text: true }),
        status: COLORS.to_h { |status, color| [ status, add.call(bg_color: color[:bg], fg_color: color[:fg]) ] },
        status_bold: COLORS.to_h { |status, color| [ status, add.call(bg_color: color[:bg], fg_color: color[:fg], b: true) ] },
        status_number: COLORS.to_h { |status, color| [ status, add.call(bg_color: color[:bg], fg_color: color[:fg], num_fmt: 4) ] }
      }
    end

    def add_summary
      counts = @result.counts
      margin = @result.margin
      @workbook.add_worksheet(name: "Summary") do |sheet|
        sheet.add_row([ "Cost Analytics vs Margin Report (#{@run.environment})" ], style: @styles[:title], height: 22)
        sheet.add_row([])
        summary_rows(counts, margin).each do |label, value|
          sheet.add_row([ label, value ], style: [ @styles[:label], @styles[:plain] ], types: [ :string, value.is_a?(Numeric) ? :integer : :string ])
        end
        sheet.add_row([])
        sheet.add_row([ "Legend" ], style: @styles[:label])
        [
          [ Comparator::MATCH, "Grand total equals the Margin Report figure" ],
          [ Comparator::ROUNDED, "Grand total rounds to the Margin Report's displayed dollars or percent" ],
          [ Comparator::MISMATCH, "Grand total does not round to the Margin Report figure" ],
          [ Comparator::MISSING_ON_MARGIN, "Generic group or column is not on the Margin Report" ],
          [ Comparator::MISSING_ON_COST, "Cost Analytics did not show this grand total" ]
        ].each do |status, text|
          sheet.add_row([ STATUS_LABELS[status], text ], style: [ @styles[:status_bold][status], @styles[:plain] ])
        end
        sheet.column_widths(34, 88)
      end
    end

    def summary_rows(counts, margin)
      problem = counts[:mismatched_cells] + counts[:missing_cells]
      verdict = problem.zero? ? "ALL TOTALS ALIGN" : "DIFFERENCES FOUND"
      [
        [ "Result", verdict ],
        [ "Team", @run.team_id ],
        [ "Environment", @run.environment ],
        [ "Run", @run.id ],
        [ "Generated at", Time.current.strftime("%Y-%m-%d %H:%M:%S %Z") ],
        [ "Quarters", [ margin.baseline_quarter, margin.comparitor_quarter ].compact.join(" vs ") ],
        [ "Margin Report file", @margin_file ],
        [ "Cost Analytics file", @cost_file ],
        [ "Generic groups", counts[:total_groups] ],
        [ "Groups fully aligned", counts[:aligned_groups] ],
        [ "Totals compared", counts[:total_cells] ],
        [ "Exact matches", counts[:matched_cells] ],
        [ "Rounded matches", counts[:rounded_cells] ],
        [ "Mismatches", counts[:mismatched_cells] ],
        [ "Missing on Margin Report", counts[:missing_on_margin] ],
        [ "Missing on Cost Analytics", counts[:missing_on_cost] ],
        [ "Rounding rule", ROUNDING_NOTE ]
      ]
    end

    def add_validation
      @workbook.add_worksheet(name: "Validation") do |sheet|
        sheet.add_row([ "Generic Group", "Metric", "Quarter", "Cost Analytics", "Margin Report", "Difference (cost − margin)", "Status" ],
                      style: @styles[:header], height: 30)
        @result.rows.each do |row|
          row.cells.each { |cell| add_value_row(sheet, row.group, cell) }
        end
        last = [ @result.cells.size + 1, 2 ].max
        sheet.auto_filter = "A1:G#{last}"
        sheet.column_widths(24, 28, 20, 20, 20, 28, 28)
        freeze(sheet)
      end
    end

    def add_differences
      @workbook.add_worksheet(name: "Differences") do |sheet|
        sheet.add_row([ "Generic Group", "Metric", "Quarter", "Cost Analytics", "Margin Report", "Difference (cost − margin)", "Status" ],
                      style: @styles[:header], height: 30)
        differences = @result.differences
        if differences.empty?
          sheet.add_row([ "No differences: every grand total aligns with the Margin Report." ], style: @styles[:status_bold][Comparator::MATCH])
        end
        differences.each { |row, cell| add_value_row(sheet, row.group, cell) }
        sheet.auto_filter = "A1:G#{[ differences.size + 1, 2 ].max}"
        sheet.column_widths(24, 28, 20, 20, 20, 28, 28)
        freeze(sheet)
      end
    end

    def add_value_row(sheet, group, cell)
      style = @styles[:status][cell.status]
      sheet.add_row(
        [ group, cell.label, cell.quarter, cell.cost.to_s, cell.margin.to_s, cell.difference, STATUS_LABELS[cell.status] ],
        style: [ @styles[:status_bold][cell.status], style, style, style, style, @styles[:status_number][cell.status], style ],
        types: [ :string, :string, :string, :string, :string, cell.difference.nil? ? :string : :float, :string ]
      )
    end

    def freeze(sheet)
      sheet.sheet_view.pane do |pane|
        pane.state = :frozen
        pane.top_left_cell = "A2"
        pane.y_split = 1
      end
    end
  end
end
