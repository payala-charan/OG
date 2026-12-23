# frozen_string_literal: true

require "caxlsx"

module CostAnalyticsComparison
  # Color-coded comparison workbook: Summary, Comparison (every cell), and
  # Differences (only the cells that do not match).
  class ResultWorkbook
    FONT = "Arial"
    COLORS = {
      Comparator::MATCH => { bg: "C6EFCE", fg: "006100" },
      Comparator::MISMATCH => { bg: "FFC7CE", fg: "9C0006" },
      Comparator::STAGING_ONLY => { bg: "FFEB9C", fg: "9C5700" },
      Comparator::PRODUCTION_ONLY => { bg: "FFEB9C", fg: "9C5700" }
    }.freeze
    STATUS_LABELS = {
      Comparator::MATCH => "Match",
      Comparator::MISMATCH => "Mismatch",
      Comparator::STAGING_ONLY => "Only in staging",
      Comparator::PRODUCTION_ONLY => "Only in production"
    }.freeze
    HEADERS = [ "Generic group", "Table", "Row", "Column", "Staging", "Production", "Difference", "Status" ].freeze
    WIDTHS = [ 28, 26, 26, 30, 18, 18, 14, 18 ].freeze

    def initialize(result, run:)
      @result = result
      @run = run
    end

    def write(path)
      FileUtils.mkdir_p(File.dirname(path))
      package = Axlsx::Package.new
      package.use_shared_strings = true
      @workbook = package.workbook
      build_styles
      add_summary
      add_cells("Comparison", @result.cells)
      add_cells("Differences", @result.differences)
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
        cell: add.call,
        status: COLORS.to_h { |status, color| [ status, add.call(bg_color: color[:bg], fg_color: color[:fg]) ] },
        status_bold: COLORS.to_h { |status, color| [ status, add.call(bg_color: color[:bg], fg_color: color[:fg], b: true) ] },
        status_number: COLORS.to_h { |status, color| [ status, add.call(bg_color: color[:bg], fg_color: color[:fg], num_fmt: 4) ] }
      }
    end

    def add_summary
      counts = @result.counts
      @workbook.add_worksheet(name: "Summary") do |sheet|
        sheet.add_row([ "Cost Analytics detail: staging vs production" ], style: @styles[:title], height: 22)
        sheet.add_row([])
        summary_rows(counts).each do |label, value|
          sheet.add_row([ label, value ], style: [ @styles[:label], @styles[:plain] ], types: [ :string, value.is_a?(Numeric) ? :integer : :string ])
        end
        sheet.add_row([])
        sheet.add_row([ "Legend" ], style: @styles[:label])
        [
          [ Comparator::MATCH, "Value is identical in staging and production" ],
          [ Comparator::MISMATCH, "Value differs between staging and production" ],
          [ Comparator::STAGING_ONLY, "Row or column exists only in staging" ],
          [ Comparator::PRODUCTION_ONLY, "Row or column exists only in production" ]
        ].each do |status, text|
          sheet.add_row([ STATUS_LABELS[status], text ], style: [ @styles[:status_bold][status], @styles[:plain] ])
        end
        sheet.column_widths(34, 80)
      end
    end

    def summary_rows(counts)
      staging = @result.staging_quarters.compact.join(" vs ")
      production = @result.production_quarters.compact.join(" vs ")
      [
        [ "Team", @run.team_id ],
        [ "Staging quarters", staging.presence || "—" ],
        [ "Production quarters", production.presence || "—" ],
        [ "Quarters match", @result.quarters_match? ? "Yes" : "No" ],
        [ "Generic groups", counts[:total_groups] ],
        [ "Rows compared", counts[:total_rows] ],
        [ "Cells compared", counts[:total_cells] ],
        [ "Matching cells", counts[:matched_cells] ],
        [ "Mismatching cells", counts[:mismatched_cells] ],
        [ "Only in staging", counts[:staging_only_cells] ],
        [ "Only in production", counts[:production_only_cells] ]
      ]
    end

    def add_cells(name, cells)
      @workbook.add_worksheet(name: name) do |sheet|
        sheet.add_row(HEADERS, style: @styles[:header], height: 30)
        cells.each do |cell|
          sheet.add_row(
            [ cell.group, cell.table, cell.row, cell.column, cell.staging, cell.production,
              cell.difference.nil? ? "" : cell.difference.to_f, STATUS_LABELS[cell.status] ],
            style: [ @styles[:cell], @styles[:cell], @styles[:cell], @styles[:cell], @styles[:cell], @styles[:cell],
                     @styles[:status_number][cell.status], @styles[:status][cell.status] ],
            types: [ :string, :string, :string, :string, :string, :string, cell.difference.nil? ? :string : :float, :string ]
          )
        end
        sheet.column_widths(*WIDTHS)
        sheet.auto_filter = "A1:H#{[ cells.size + 1, 2 ].max}" if cells.any?
      end
    end
  end
end
