# frozen_string_literal: true

require "test_helper"

class FiqAutomation::ScenarioChecksTest < ActiveSupport::TestCase
  Export = FiqAutomation::ExportReader::Export
  HEADERS = FiqAutomation::ScenarioChecks::ROW_FIELDS.values.map(&:first) + [ "TOTAL PRODUCT COST", "TOTAL MARGIN" ]

  setup do
    @checks = FiqAutomation::ScenarioChecks.new
  end

  test "a screen and export that agree pass, within the row and total tolerances" do
    check = @checks.export_vs_screen("live_export", screen: screen, grouped: export, individual: export)

    assert check.passed, check.diffs.inspect
    assert_equal 2, check.compared
    assert_empty check.warnings
  end

  test "a row value off by more than the row tolerance is a difference with both values" do
    check = @checks.export_vs_screen("live_export", screen: screen, grouped: export(cost: [ "$10.05", "-$4.00" ]))

    refute check.passed
    diff = check.diffs.sole
    assert_equal [ "1", "11", "cost_diff" ], diff.values_at("row", "id", "field")
    assert_match "$10.00", diff["expected"]
    assert_match "$10.05", diff["actual"]
  end

  test "a difference of a cent is within the default row tolerance" do
    assert @checks.export_vs_screen("live_export", screen: screen, grouped: export(cost: [ "$10.01", "-$4.00" ], total_cost: "$6.01")).passed
  end

  test "a value missing on the screen but zero in the export is a warning, not a pass of equal values" do
    shown = screen
    shown["rows"][1]["cost_diff"] = ""
    shown["totals"]["blended_conversion_cost_diff"] = "$10"
    check = @checks.export_vs_screen("live_export", screen: shown, grouped: export(cost: [ "$10.00", "$0.00" ], total_cost: "$10.00"))

    assert check.passed, check.diffs.inspect
    warning = check.warnings.sole
    assert_equal [ "cost_diff", "missing on screen" ], warning.values_at("field", "expected")
  end

  test "different row counts, unread pages and a pagination total that disagrees are reported" do
    shown = screen.merge("records_total" => 3, "page_errors" => [ "page 2 answered 500" ])
    check = @checks.export_vs_screen("live_export", screen: shown, grouped: export.tap { |e| e.rows.pop })

    refute check.passed
    fields = check.diffs.map { |diff| diff["field"] }
    assert_includes fields, "pages"
    assert_equal 2, fields.count("row count")
  end

  test "export rows that do not add up to the TOTAL row are reported" do
    check = @checks.export_vs_screen("live_export", screen: screen.merge("totals" => totals.merge("blended_conversion_cost_diff" => "$9")),
                                                    grouped: export(total_cost: "$9.00"))

    refute check.passed
    assert_match "add up to 6.0", check.diffs.sole["expected"]
  end

  test "Roll up and Each line totals must agree" do
    each_line = export(total_units: 30)
    check = @checks.export_vs_screen("live_export", screen: screen, grouped: export, individual: each_line)

    refute check.passed
    assert check.diffs.any? { |diff| diff["field"] == "TOTAL UNITS" && diff["expected"].start_with?("Roll up") }
  end

  test "a version matches the live screen by row id, in any order" do
    live = screen
    version = screen.merge("rows" => screen["rows"].reverse)

    assert @checks.version_vs_live("version_vs_live", live: live, version: version).passed
  end

  test "a version row that changed, went missing or appeared is reported" do
    version = screen
    version["rows"][0]["percent"] = "60"
    version["rows"][1]["id"] = "99"
    check = @checks.version_vs_live("version_vs_live", live: screen, version: version)

    refute check.passed
    assert_equal [ [ "11", "percent" ], [ "12", "row" ], [ "99", "row" ] ], check.diffs.map { |diff| diff.values_at("row", "field") }.sort
  end

  test "expectations: rows take the bulk percentage except edited rows, rows without a product are skipped" do
    shown = screen
    shown["rows"][0]["percent"] = "40"
    shown["rows"][1]["percent"] = "60"
    shown["rows"] << { "id" => "13", "product" => "Select Products", "percent" => "100" }

    refute @checks.expectations("expectations", screen: shown, percent: 75, rows: { "11" => { "percent" => 40 } }).passed
    shown["rows"][1]["percent"] = "75"
    result = @checks.expectations("expectations", screen: shown, percent: 75, rows: { "11" => { "percent" => 40 } })
    assert result.passed, result.diffs.inspect
    assert_equal 2, result.compared
  end

  test "expectations: an edited product must show, and a missing edited row is reported" do
    result = @checks.expectations("expectations", screen: screen, rows: { "11" => { "product" => "Other" }, "77" => { "percent" => 40 } })

    refute result.passed
    assert_equal [ [ "11", "product" ], [ "77", "row" ] ], result.diffs.map { |diff| diff.values_at("row", "field") }
  end

  private

  def totals
    { "total_units" => "16", "total_purchase_cost" => "$166", "total_margin" => "$37",
      "blended_conversion_cost_diff" => "$6", "blended_conversion_margin_diff" => "-$37" }
  end

  def screen
    {
      "rows" => [
        { "id" => "11", "payer" => "Aetna", "brand" => "Alpha", "product" => "Biosim", "units" => "10.0", "percent" => "75", "cost_diff" => "$10.00", "margin_diff" => "-$25.00" },
        { "id" => "12", "payer" => "Aetna", "brand" => "—", "product" => "Biosim", "units" => "6.0", "percent" => "75", "cost_diff" => "-$4.00", "margin_diff" => "-$12.00" }
      ],
      "totals" => totals,
      "records_total" => 2,
      "page_errors" => []
    }
  end

  def export(cost: [ "$10.00", "-$4.00" ], total_cost: "$6.00", total_units: 16)
    rows = [
      { "PRIMARY PAYOR NAME" => "Aetna", "BRAND NAME" => "Alpha", "CONVERSION PRODUCT" => "Biosim", "TOTAL UNITS" => 10.0, "CONVERSION PERCENTAGE" => 75,
        "BLENDED CONVERSION COST DIFFERENCE" => cost[0], "BLENDED CONVERSION MARGIN DIFFERENCE" => "-$25.00" },
      { "PRIMARY PAYOR NAME" => "Aetna", "BRAND NAME" => nil, "CONVERSION PRODUCT" => "Biosim", "TOTAL UNITS" => 6.0, "CONVERSION PERCENTAGE" => "75.0",
        "BLENDED CONVERSION COST DIFFERENCE" => cost[1], "BLENDED CONVERSION MARGIN DIFFERENCE" => "-$12.00" }
    ]
    total = { "TOTAL UNITS" => total_units, "TOTAL PRODUCT COST" => "$166", "TOTAL MARGIN" => "$37",
              "BLENDED CONVERSION COST DIFFERENCE" => total_cost, "BLENDED CONVERSION MARGIN DIFFERENCE" => "-$37" }
    Export.new(headers: HEADERS, rows: rows, total: total)
  end
end
