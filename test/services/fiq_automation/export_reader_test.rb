# frozen_string_literal: true

require "test_helper"
require "caxlsx"

class FiqAutomation::ExportReaderTest < ActiveSupport::TestCase
  test "reads the header, the line rows and the TOTAL row by header name" do
    export = FiqAutomation::ExportReader.read(xlsx([
      [ "BRAND NAME", "TOTAL UNITS", "BLENDED CONVERSION COST DIFFERENCE" ],
      [ "Alpha", 10.5, "$1,234.50" ],
      [ "Beta", 3, "-$4.00" ],
      [ "TOTAL", 14, "$1,231" ]
    ]))

    assert_equal [ "BRAND NAME", "TOTAL UNITS", "BLENDED CONVERSION COST DIFFERENCE" ], export.headers
    assert_equal [ "Alpha", "Beta" ], export.rows.map { |row| row["BRAND NAME"] }
    assert_equal BigDecimal("1234.5"), FiqAutomation.parse_number(export.rows.first["BLENDED CONVERSION COST DIFFERENCE"])
    assert_equal "$1,231", export.total["BLENDED CONVERSION COST DIFFERENCE"]
    assert export.column?("TOTAL UNITS")
  end

  test "a response that is not an xlsx file is refused" do
    error = assert_raises(FiqAutomation::ScreenError) { FiqAutomation::ExportReader.read("<html>Sign in</html>") }
    assert_match "not an xlsx", error.message
  end

  private

  def xlsx(rows)
    package = Axlsx::Package.new
    package.workbook.add_worksheet(name: "UTILIZATION REPORT") { |sheet| rows.each { |row| sheet.add_row row } }
    package.to_stream.read
  end
end
