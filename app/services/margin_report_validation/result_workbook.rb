# frozen_string_literal: true

require "caxlsx"

module MarginReportValidation
  # Color-coded comparison workbook: Summary, Side by Side, and Differences.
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

    def initialize(result, run:, staging_file:, production_file:)
      @result = result
      @run = run
      @staging_file = staging_file
      @production_file = production_file
    end

    def write(path)
      FileUtils.mkdir_p(File.dirname(path))
      package = Axlsx::Package.new
      package.use_shared_strings = true
      @workbook = package.workbook
      build_styles
      add_summary
      add_side_by_side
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
        staging_header: add.call(b: true, fg_color: "FFFFFF", bg_color: "4361EE", alignment: { horizontal: :center }),
        production_header: add.call(b: true, fg_color: "FFFFFF", bg_color: "7209B7", alignment: { horizontal: :center }),
        key: add.call(b: true),
        number: add.call(num_fmt: 4),
        status: COLORS.to_h { |status, color| [ status, add.call(bg_color: color[:bg], fg_color: color[:fg]) ] },
        status_bold: COLORS.to_h { |status, color| [ status, add.call(bg_color: color[:bg], fg_color: color[:fg], b: true) ] },
        status_number: COLORS.to_h { |status, color| [ status, add.call(bg_color: color[:bg], fg_color: color[:fg], num_fmt: 4) ] }
      }
    end

    def add_summary
      counts = @result.counts
      staging = @result.staging
      production = @result.production
      @workbook.add_worksheet(name: "Summary") do |sheet|
        sheet.add_row([ "Margin Report validation: staging vs production" ], style: @styles[:title], height: 22)
        sheet.add_row([])
        summary_rows(counts, staging, production).each do |label, value|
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
        sheet.column_widths(30, 80)
      end
    end

    def summary_rows(counts, staging, production)
      verdict = counts[:total_cells] == counts[:matched_cells] ? "ALL CELLS MATCH" : "DIFFERENCES FOUND"
      rows = [
        [ "Result", verdict ],
        [ "Team", @run.team_id ],
        [ "Run", @run.id ],
        [ "Generated at", Time.current.strftime("%Y-%m-%d %H:%M:%S %Z") ],
        [ "Staging quarters", staging.quarters.compact.join(" vs ") ],
        [ "Production quarters", production.quarters.compact.join(" vs ") ],
        [ "Staging file", @staging_file ],
        [ "Production file", @production_file ],
        [ "Staging rows", staging.rows.size ],
        [ "Production rows", production.rows.size ],
        [ "Rows compared", counts[:total_rows] ],
        [ "Rows fully matching", counts[:matched_rows] ],
        [ "Rows only in staging", counts[:staging_only_rows] ],
        [ "Rows only in production", counts[:production_only_rows] ],
        [ "Columns only in staging", counts[:staging_only_columns] ],
        [ "Columns only in production", counts[:production_only_columns] ],
        [ "Cells compared", counts[:total_cells] ],
        [ "Cells matching", counts[:matched_cells] ],
        [ "Cells mismatching", counts[:mismatched_cells] ],
        [ "Cells missing on one side", counts[:staging_only_cells] + counts[:production_only_cells] ]
      ]
      rows.insert(6, [ "Quarter warning", "Staging and production showed different quarters" ]) unless @result.quarters_match?
      rows
    end

    def add_side_by_side
      columns = @result.columns
      key, *value_columns = columns
      @workbook.add_worksheet(name: "Side by Side") do |sheet|
        top = [ key.name ] + value_columns.flat_map { |column| [ column.name, nil ] }
        sub = [ nil ] + value_columns.flat_map { %w[Staging Production] }
        sheet.add_row(top, style: @styles[:header], height: 42)
        sub_styles = [ @styles[:header] ] + value_columns.flat_map { [ @styles[:staging_header], @styles[:production_header] ] }
        sheet.add_row(sub, style: sub_styles)
        sheet.merge_cells("A1:A2")
        value_columns.each_index do |index|
          first = Axlsx.cell_r(1 + index * 2, 0)
          last = Axlsx.cell_r(2 + index * 2, 0)
          sheet.merge_cells("#{first}:#{last}")
        end

        @result.rows.each do |row|
          _key_cell, *cells = row.cells
          key_status = row.match? ? Comparator::MATCH : row_status(row)
          values = [ row.label ]
          styles = [ @styles[:status_bold][key_status] ]
          cells.each do |cell|
            values.push(cell.staging.to_s, cell.production.to_s)
            styles.push(@styles[:status][cell.status], @styles[:status][cell.status])
          end
          sheet.add_row(values, style: styles, types: Array.new(values.size, :string))
        end

        sheet.column_widths(*([ 26 ] + Array.new(value_columns.size * 2, 16)))
        freeze(sheet, "B3", x: 1, y: 2)
      end
    end

    def add_differences
      @workbook.add_worksheet(name: "Differences") do |sheet|
        sheet.add_row([ "Medication", "Column", "Staging", "Production", "Difference (production - staging)", "Status" ],
                      style: @styles[:header], height: 30)
        differences = @result.differences
        if differences.empty?
          sheet.add_row([ "No differences: every compared cell matches." ], style: @styles[:status_bold][Comparator::MATCH])
        end
        differences.each do |row, cell|
          style = @styles[:status][cell.status]
          sheet.add_row(
            [ row.label, cell.column, cell.staging.to_s, cell.production.to_s, cell.difference, STATUS_LABELS[cell.status] ],
            style: [ @styles[:status_bold][cell.status], style, style, style, @styles[:status_number][cell.status], style ],
            types: [ :string, :string, :string, :string, cell.difference.nil? ? :string : :float, :string ]
          )
        end
        sheet.auto_filter = "A1:F#{[ differences.size + 1, 2 ].max}"
        sheet.column_widths(26, 44, 20, 20, 22, 18)
        freeze(sheet, "A2", x: 0, y: 1)
      end
    end

    def row_status(row)
      case row.presence
      when :staging then Comparator::STAGING_ONLY
      when :production then Comparator::PRODUCTION_ONLY
      else Comparator::MISMATCH
      end
    end

    def freeze(sheet, top_left, x:, y:)
      sheet.sheet_view.pane do |pane|
        pane.state = :frozen
        pane.top_left_cell = top_left
        pane.x_split = x if x.positive?
        pane.y_split = y if y.positive?
      end
    end
  end
end
