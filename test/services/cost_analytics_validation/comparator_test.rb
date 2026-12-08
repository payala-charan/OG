# frozen_string_literal: true

require "test_helper"

class CostAnalyticsValidation::ComparatorTest < ActiveSupport::TestCase
  Table = MarginReportValidation::Table
  Comparator = CostAnalyticsValidation::Comparator
  Metrics = CostAnalyticsValidation::Metrics

  HEADERS = [
    "MEDICATION",
    "TOTAL UNITS USED - Q2 2026",
    "DRUG SPEND - Q2 2026",
    "PRODUCT COST PER UNIT - Q2 2026",
    "TOTAL MARGIN - Q2 2026",
    "MARGIN PER UNIT (Q2 2026)",
    "MARGIN AS % OF DRUG COST - Q2 2026",
    "TOTAL UNITS USED - Q3 2026",
    "PROJECTED DRUG SPEND Q3 2026",
    "DRUG SPEND - Q3 2026",
    "PRODUCT COST PER UNIT - Q3 2026",
    "PROJECTED TOTAL MARGIN Q3 2026",
    "VERSION",
    "PROJECTED BLENDED TOTAL MARGIN Q3 2026",
    "TOTAL MARGIN - Q3 2026",
    "MARGIN PER UNIT (Q3 2026)",
    "MARGIN PER UNIT DIFFERENCE Q2-Q3",
    "TOTAL MARGIN DIFFERENCE Q2-Q3",
    "MARGIN AS % OF DRUG COST - Q3 2026",
    "PERCENT MARGIN DIFFERENCE Q2-Q3",
    "MARGIN PER UNIT IMPACT Q3 2026"
  ].freeze

  FILGRASTIM = [
    "Filgrastim", "66,480", "$67,687", "$1.02", "-$40,559", "-$0.61", "-60%",
    "64,500", "$17,614", "$85,507", "$1.33", "$9,798", "Select Version", "—",
    "-$58,815", "-$0.91", "-$0.30", "-$18,256", "-69%", "-9%", "-$19,350.00"
  ].freeze

  setup do
    @margin = Table.new(
      environment: "staging", headers: HEADERS, rows: [ FILGRASTIM, [ "Leuprolide acetate", *Array.new(HEADERS.size - 1, "1") ] ],
      baseline_quarter: "Quarter 2 2026", comparitor_quarter: "Quarter 3 2026",
      url: "https://example.test/margin_report", extracted_at: Time.current
    )
  end

  test "Filgrastim grand totals align, using display rounding and ignoring projected columns" do
    result = Comparator.new.compare(margin: @margin, groups: [ filgrastim_group ])
    row = result.rows.sole

    assert row.aligned?
    assert_equal 6, result.counts[:matched_cells]
    assert_equal 6, result.counts[:rounded_cells]
    assert_equal 0, result.counts[:mismatched_cells]

    spend = row.cells.find { |cell| cell.metric == "drug_spend" && cell.quarter == "Quarter 3 2026" }
    assert_equal "$85,507", spend.margin
    assert_equal Comparator::ROUNDED, spend.status
    assert_in_delta(-0.4, spend.difference, 0.001)

    percent = row.cells.find { |cell| cell.metric == "margin_percent" && cell.quarter == "Quarter 2 2026" }
    assert_equal Comparator::ROUNDED, percent.status
    assert_equal "-60%", percent.margin
  end

  test "a group name matches the medication regardless of case" do
    group = filgrastim_group
    group.name = "LEUPROLIDE ACETATE"
    group.metrics = full_metrics("1", "1")

    result = Comparator.new.compare(margin: @margin, groups: [ group ])

    assert result.rows.sole.on_margin
    assert result.rows.sole.aligned?
  end

  test "a generic group missing from the Margin Report is not treated as a value mismatch" do
    group = filgrastim_group
    group.name = "Denosumab"

    result = Comparator.new.compare(margin: @margin, groups: [ group ])

    assert_not result.rows.sole.on_margin
    assert_equal 12, result.counts[:missing_on_margin]
    assert_equal 0, result.counts[:mismatched_cells]
  end

  test "a total that does not round to the Margin Report figure mismatches" do
    metrics = filgrastim_metrics
    metrics["total_units"] = { "baseline" => "100.00", "comparator" => "64,500.00" }
    group = filgrastim_group
    group.metrics = metrics

    result = Comparator.new.compare(margin: @margin, groups: [ group ])
    cell = result.rows.sole.cells.find { |item| item.metric == "total_units" && item.quarter == "Quarter 2 2026" }

    assert_equal Comparator::MISMATCH, cell.status
    assert_equal 1, result.counts[:mismatched_cells]
  end

  test "table titles map onto the six metrics and the quarter columns" do
    metrics = Metrics.from_tables([
      { "title" => "Quarterly - Total Units Export XLSX", "headers" => [ "Brand", "Quarter 2 2026", "Quarter 3 2026", "Total" ], "cells" => [ "Grand Total", "66,480.00", "64,500.00", "130,980.00" ] },
      { "title" => "Quarterly - Margin as a Percentage of Cost", "headers" => [ "Brand", "Q2 2026", "Q3 2026", "Difference" ], "cells" => [ "Grand Total", "-59.92%", "-68.78%", "-8.86%" ] }
    ], baseline: "Quarter 2 2026", comparator: "Quarter 3 2026")

    assert_equal "66,480.00", metrics.dig("total_units", "baseline")
    assert_equal "-68.78%", metrics.dig("margin_percent", "comparator")
    assert Metrics.complete?(filgrastim_metrics)
    assert_not Metrics.complete?(metrics)
  end

  private

  def filgrastim_group
    CostAnalyticsValidation::Group.new(name: "Filgrastim", metrics: filgrastim_metrics, url: "https://example.test/cost")
  end

  def filgrastim_metrics
    {
      "total_units" => { "baseline" => "66,480.00", "comparator" => "64,500.00" },
      "drug_spend" => { "baseline" => "$67,687.20", "comparator" => "$85,506.60" },
      "product_cost_per_unit" => { "baseline" => "$1.02", "comparator" => "$1.33" },
      "total_margin" => { "baseline" => "-$40,559.42", "comparator" => "-$58,814.92" },
      "margin_per_unit" => { "baseline" => "-$0.61", "comparator" => "-$0.91" },
      "margin_percent" => { "baseline" => "-59.92%", "comparator" => "-68.78%" }
    }
  end

  def full_metrics(baseline, comparator)
    CostAnalyticsValidation::METRICS.to_h { |metric| [ metric[:key], { "baseline" => baseline, "comparator" => comparator } ] }
  end
end
