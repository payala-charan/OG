# frozen_string_literal: true

require "roo"

module MarginReportValidation
  # Reads a workbook written by SheetWriter back into a Table.
  class SheetReader
    def initialize(path, environment:)
      @path = path.to_s
      @environment = environment
    end

    def read
      book = Roo::Excelx.new(@path)
      data = book.sheet(SheetWriter::DATA_SHEET)
      raise MissingReportError, "#{File.basename(@path)} has no #{SheetWriter::DATA_SHEET} sheet." if data.last_row.to_i < 1

      width = data.last_column.to_i
      headers = (1..width).map { |col| text(data.cell(1, col)) }
      rows = (2..data.last_row.to_i).map { |row| (1..width).map { |col| text(data.cell(row, col)) } }
      info = read_info(book)

      Table.new(
        environment: @environment,
        headers: headers,
        rows: rows.reject { |row| row.all?(&:blank?) },
        baseline_quarter: info["Baseline quarter"].presence,
        comparitor_quarter: info["Comparitor quarter"].presence,
        url: info["URL"].presence,
        extracted_at: info["Extracted at"].presence
      )
    ensure
      book&.close
    end

    private

    def read_info(book)
      return {} unless book.sheets.include?(SheetWriter::INFO_SHEET)

      sheet = book.sheet(SheetWriter::INFO_SHEET)
      (1..sheet.last_row.to_i).to_h { |row| [ text(sheet.cell(row, 1)), text(sheet.cell(row, 2)) ] }
    end

    def text(value)
      value.nil? ? "" : value.to_s
    end
  end
end
