# frozen_string_literal: true

require "roo"
require "tempfile"

module FiqAutomation
  # Reads FIQ's Utilization Report export (sheet "UTILIZATION REPORT"): a header
  # row, one row per line, and a last row whose first cell is "TOTAL". Columns
  # are found by header name, because a Roll up export leaves some out.
  class ExportReader
    Export = Struct.new(:headers, :rows, :total, keyword_init: true) do
      def column?(name) = headers.include?(name)
    end

    def self.read(bytes)
      new(bytes).call
    end

    def initialize(bytes)
      @bytes = bytes.to_s.b
    end

    def call
      raise ScreenError, "The export was empty." if @bytes.empty?
      raise ScreenError, "The export is not an xlsx file." unless @bytes.start_with?("PK")

      Tempfile.create([ "fiq_export", ".xlsx" ], binmode: true) do |file|
        file.write(@bytes)
        file.flush
        parse(Roo::Excelx.new(file.path))
      end
    end

    private

    def parse(book)
      sheet = book.sheet(0)
      return Export.new(headers: [], rows: [], total: nil) if sheet.last_row.nil?

      headers = sheet.row(1).map { |cell| cell.to_s.strip }
      rows = []
      total = nil
      (2..sheet.last_row).each do |index|
        values = sheet.row(index)
        record = headers.each_with_index.to_h { |header, column| [ header, values[column] ] }
        if values.first.to_s.strip.casecmp?("TOTAL")
          total = record
        else
          rows << record
        end
      end
      Export.new(headers: headers, rows: rows, total: total)
    end
  end
end
