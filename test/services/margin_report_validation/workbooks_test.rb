# frozen_string_literal: true

require "test_helper"
require "roo"

class MarginReportValidation::WorkbooksTest < ActiveSupport::TestCase
  Table = MarginReportValidation::Table

  setup do
    @dir = Pathname.new(Dir.mktmpdir("margin-report-test"))
    @headers = [ "MEDICATION", "TOTAL UNITS USED - Q2 2026", "TOTAL MARGIN - Q2 2026", "VERSION" ]
  end

  teardown { FileUtils.rm_rf(@dir) }

  def table(environment, rows)
    Table.new(environment: environment, headers: @headers, rows: rows, baseline_quarter: "Quarter 2 2026",
              comparitor_quarter: "Quarter 3 2026", url: "https://example.test/margin_report", extracted_at: Time.current)
  end

  test "environment sheet round-trips the displayed text exactly" do
    original = table("staging", [ [ "Pegfilgrastim", "8,430", "$625,837", "Select Version" ], [ "Filgrastim", "66,480", "-$40,559", "" ] ])
    path = @dir.join("staging.xlsx")
    MarginReportValidation::SheetWriter.new(original, team_id: "147").write(path)

    read = MarginReportValidation::SheetReader.new(path, environment: "staging").read

    assert_equal @headers, read.headers
    assert_equal original.rows, read.rows
    assert_equal [ "Quarter 2 2026", "Quarter 3 2026" ], read.quarters
  end

  test "result workbook colors matches green and mismatches red" do
    staging = table("staging", [ [ "Pegfilgrastim", "8,430", "$625,837", "Select Version" ], [ "Bevacizumab", "33,430", "$518,070", "Select Version" ] ])
    production = table("production", [ [ "Pegfilgrastim", "8,430", "$625,837", "Select Version" ], [ "Bevacizumab", "33,430", "$518,059", "Select Version" ] ])
    result = MarginReportValidation::Comparator.new.compare(staging: staging, production: production)
    run = MarginReportValidationRun.new(id: 7, team_id: "147")
    path = @dir.join("result.xlsx")

    MarginReportValidation::ResultWorkbook.new(result, run: run, staging_file: "s.xlsx", production_file: "p.xlsx").write(path)

    book = Roo::Excelx.new(path.to_s)
    assert_equal [ "Summary", "Side by Side", "Differences" ], book.sheets

    side = book.sheet("Side by Side")
    assert_equal "Bevacizumab", side.cell(4, 1)
    assert_equal "$518,070", side.cell(4, 4)
    assert_equal "$518,059", side.cell(4, 5)
    assert_equal "FFC7CE", fill(path, 2, "D4")
    assert_equal "C6EFCE", fill(path, 2, "B4")

    differences = book.sheet("Differences")
    assert_equal "Bevacizumab", differences.cell(2, 1)
    assert_equal "TOTAL MARGIN - Q2 2026", differences.cell(2, 2)
    assert_equal(-11.0, differences.cell(2, 5).to_f)
    assert_nil differences.cell(3, 1)
  end

  private

  def fill(path, sheet_index, ref)
    xlsx = Zip::File.open(path.to_s)
    index = sheet_index
    sheet_xml = Nokogiri::XML(xlsx.read("xl/worksheets/sheet#{index}.xml"))
    sheet_xml.remove_namespaces!
    style_index = sheet_xml.at_xpath("//c[@r='#{ref}']")["s"].to_i
    styles_xml = Nokogiri::XML(xlsx.read("xl/styles.xml"))
    styles_xml.remove_namespaces!
    fill_id = styles_xml.xpath("//cellXfs/xf")[style_index]["fillId"].to_i
    styles_xml.xpath("//fills/fill")[fill_id].at_xpath(".//fgColor")["rgb"].to_s[-6..]
  ensure
    xlsx&.close
  end
end
