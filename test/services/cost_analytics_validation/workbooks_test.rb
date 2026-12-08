# frozen_string_literal: true

require "test_helper"
require "roo"

class CostAnalyticsValidation::WorkbooksTest < ActiveSupport::TestCase
  Comparator = CostAnalyticsValidation::Comparator

  setup { @dir = Pathname.new(Dir.mktmpdir("cost-analytics-workbook")) }
  teardown { FileUtils.rm_rf(@dir) }

  test "result workbook colors exact matches green, rounded matches blue, and mismatches red" do
    margin = MarginReportValidation::Table.new(
      environment: "staging",
      headers: [ "MEDICATION", "TOTAL UNITS USED - Q2 2026", "DRUG SPEND - Q2 2026", "PRODUCT COST PER UNIT - Q2 2026",
                 "TOTAL MARGIN - Q2 2026", "MARGIN PER UNIT (Q2 2026)", "MARGIN AS % OF DRUG COST - Q2 2026" ],
      rows: [ [ "Filgrastim", "66,480", "$67,687", "1", "50", "1", "1" ] ],
      baseline_quarter: "Quarter 2 2026", comparitor_quarter: "Quarter 2 2026",
      url: "https://example.test/margin_report", extracted_at: Time.current
    )
    metrics = CostAnalyticsValidation::METRICS.to_h { |metric| [ metric[:key], { "baseline" => "1", "comparator" => "1" } ] }
    metrics["total_units"] = { "baseline" => "66,480.00", "comparator" => "66,480.00" }
    metrics["drug_spend"] = { "baseline" => "$67,687.20", "comparator" => "$67,687" }
    metrics["total_margin"] = { "baseline" => "100.00", "comparator" => "50" }
    group = CostAnalyticsValidation::Group.new(name: "Filgrastim", metrics: metrics, url: "https://example.test/cost")
    result = Comparator.new.compare(margin: margin, groups: [ group ])
    run = CostAnalyticsValidationRun.new(id: 4, team_id: "147", environment: "staging")
    path = @dir.join("result.xlsx")

    CostAnalyticsValidation::ResultWorkbook.new(result, run: run, margin_file: "margin.xlsx", cost_file: "cost.xlsx").write(path)

    book = Roo::Excelx.new(path.to_s)
    assert_equal [ "Summary", "Validation", "Differences" ], book.sheets
    validation = book.sheet("Validation")
    units = (2..validation.last_row).map { |row| (1..7).map { |col| validation.cell(row, col) } }
      .find { |row| row[1] == "Total Units Used" && row[2] == "Quarter 2 2026" }
    spend = (2..validation.last_row).map { |row| (1..7).map { |col| validation.cell(row, col) } }
      .find { |row| row[1] == "Drug Spend" && row[2] == "Quarter 2 2026" }

    assert_equal "Match", units[6]
    assert_equal "Match (rounded)", spend[6]
    assert_equal "C6EFCE", fill(path, "Validation", "A#{row_number(validation, units)}")
    assert_equal "DDEBF7", fill(path, "Validation", "A#{row_number(validation, spend)}")

    differences = book.sheet("Differences")
    assert_equal [ "Filgrastim", "Total Margin", "Quarter 2 2026" ], [ differences.cell(2, 1), differences.cell(2, 2), differences.cell(2, 3) ]
    assert_equal "Mismatch", differences.cell(2, 7)
    assert_equal "FFC7CE", fill(path, "Differences", "A2")
    assert_nil differences.cell(3, 1)
  end

  test "cost analytics sheet keeps the displayed grand totals" do
    group = CostAnalyticsValidation::Group.new(
      name: "Filgrastim",
      metrics: { "total_units" => { "baseline" => "66,480.00", "comparator" => "64,500.00" } },
      url: "https://example.test/cost?group=Filgrastim"
    )
    path = @dir.join("cost.xlsx")
    CostAnalyticsValidation::SheetWriter.new(
      [ group ], team_id: "147", environment: "staging",
      baseline_quarter: "Quarter 2 2026", comparitor_quarter: "Quarter 3 2026"
    ).write(path)

    sheet = Roo::Excelx.new(path.to_s).sheet("Cost Analytics")
    assert_equal "Filgrastim", sheet.cell(2, 1)
    assert_equal "66,480.00", sheet.cell(2, 2)
    assert_equal "64,500.00", sheet.cell(2, 8)
    assert_equal "https://example.test/cost?group=Filgrastim", sheet.cell(2, 14)
  end

  private

  def row_number(sheet, values)
    (2..sheet.last_row).find { |row| values[0..2] == [ sheet.cell(row, 1), sheet.cell(row, 2), sheet.cell(row, 3) ] }
  end

  def fill(path, sheet_name, ref)
    xlsx = Zip::File.open(path.to_s)
    workbook = Nokogiri::XML(xlsx.read("xl/workbook.xml"))
    workbook.remove_namespaces!
    sheets = workbook.xpath("//sheet")
    index = sheets.index { |sheet| sheet["name"] == sheet_name } + 1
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
