# frozen_string_literal: true

require "caxlsx"

module MarginReportValidation
  # Writes one environment's Margin Report as displayed text, so the file
  # read back for comparison holds exactly what FAT showed.
  class SheetWriter
    DATA_SHEET = "Margin Report"
    INFO_SHEET = "Info"

    def initialize(table, team_id:)
      @table = table
      @team_id = team_id
    end

    def write(path)
      FileUtils.mkdir_p(File.dirname(path))
      package = Axlsx::Package.new
      package.use_shared_strings = true
      workbook = package.workbook
      header = workbook.styles.add_style(b: true, font_name: "Arial", sz: 10, fg_color: "FFFFFF", bg_color: "2B2D42",
                                         alignment: { horizontal: :center, vertical: :center, wrap_text: true },
                                         border: { style: :thin, color: "BFBFBF" })
      cell = workbook.styles.add_style(font_name: "Arial", sz: 10, border: { style: :thin, color: "DDDDDD" })
      label = workbook.styles.add_style(b: true, font_name: "Arial", sz: 10)
      plain = workbook.styles.add_style(font_name: "Arial", sz: 10)

      workbook.add_worksheet(name: DATA_SHEET) do |sheet|
        types = Array.new(@table.headers.size, :string)
        sheet.add_row(@table.headers, style: header, types: types, height: 42)
        @table.rows.each { |row| sheet.add_row(row, style: cell, types: types) }
        sheet.column_widths(*([ 26 ] + Array.new(@table.headers.size - 1, 18)))
        sheet.sheet_view.pane do |pane|
          pane.state = :frozen
          pane.top_left_cell = "B2"
          pane.x_split = 1
          pane.y_split = 1
        end
      end

      workbook.add_worksheet(name: INFO_SHEET) do |sheet|
        info_rows.each { |key, value| sheet.add_row([ key, value.to_s ], style: [ label, plain ], types: [ :string, :string ]) }
        sheet.column_widths(22, 70)
      end

      package.serialize(path.to_s)
      path
    end

    private

    def info_rows
      [
        [ "Environment", @table.environment ],
        [ "Team", @team_id ],
        [ "Baseline quarter", @table.baseline_quarter ],
        [ "Comparitor quarter", @table.comparitor_quarter ],
        [ "URL", @table.url ],
        [ "Rows", @table.rows.size ],
        [ "Columns", @table.headers.size ],
        [ "Extracted at", @table.extracted_at&.iso8601 ]
      ]
    end
  end
end
