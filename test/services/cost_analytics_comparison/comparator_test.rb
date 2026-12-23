# frozen_string_literal: true

require "test_helper"

class CostAnalyticsComparisonComparatorTest < ActiveSupport::TestCase
  def table(metric_key:, header_rows:, rows:)
    { "metric_key" => metric_key, "metric_label" => metric_key.humanize, "title" => "", "header_rows" => header_rows, "rows" => rows, "grand_total_row" => rows.size - 1 }
  end

  def group(name, tables)
    { "name" => name, "url" => "https://example.test/#{name}", "tables" => tables, "error" => nil }
  end

  def side(groups)
    { groups: groups, quarters: [ "Quarter 1 2026", "Quarter 2 2026" ] }
  end

  def header
    [ [ "Brand", "Quarter 1 2026", "Quarter 2 2026" ] ]
  end

  setup do
    @staging_table = table(
      metric_key: "drug_spend",
      header_rows: header,
      rows: [ [ "Brand A", "$1,000.00", "$1,100.00" ], [ "Brand B", "$50.00", "$60.00" ], [ "Grand Total", "$1,050.00", "$1,160.00" ] ]
    )
  end

  test "identical displayed values match on every cell" do
    result = CostAnalyticsComparison::Comparator.new.compare(staging: side([ group("Alpha", [ @staging_table ]) ]), production: side([ group("Alpha", [ @staging_table ]) ]))

    assert_equal 6, result.counts[:total_cells]
    assert_equal 6, result.counts[:matched_cells]
    assert_equal 0, result.counts[:mismatched_cells]
    assert result.rows.all?(&:match?)
  end

  test "a changed value is a mismatch with a numeric difference" do
    production_table = table(
      metric_key: "drug_spend",
      header_rows: header,
      rows: [ [ "Brand A", "$1,000.00", "$1,250.00" ], [ "Brand B", "$50.00", "$60.00" ], [ "Grand Total", "$1,050.00", "$1,310.00" ] ]
    )

    result = CostAnalyticsComparison::Comparator.new.compare(staging: side([ group("Alpha", [ @staging_table ]) ]), production: side([ group("Alpha", [ production_table ]) ]))

    differences = result.differences
    assert_equal [ "MISMATCH", "MISMATCH" ], differences.map(&:status)
    brand_a = differences.find { |cell| cell.row == "Brand A" }
    assert_equal "Quarter 2 2026", brand_a.column
    assert_equal "$1,100.00", brand_a.staging
    assert_equal "$1,250.00", brand_a.production
    assert_equal 150.0, brand_a.difference
  end

  test "a row only in staging is reported on each of its cells" do
    production_table = table(
      metric_key: "drug_spend",
      header_rows: header,
      rows: [ [ "Brand A", "$1,000.00", "$1,100.00" ], [ "Grand Total", "$1,000.00", "$1,100.00" ] ]
    )

    result = CostAnalyticsComparison::Comparator.new.compare(staging: side([ group("Alpha", [ @staging_table ]) ]), production: side([ group("Alpha", [ production_table ]) ]))

    assert_equal 1, result.counts[:staging_only_rows]
    only = result.rows.find { |row| row.label == "Brand B" }
    assert_equal :staging, only.presence
    assert_equal [ "STAGING_ONLY" ], only.cells.map(&:status).uniq
  end

  test "a whole group only in production is reported as production-only" do
    result = CostAnalyticsComparison::Comparator.new.compare(staging: side([]), production: side([ group("Beta", [ @staging_table ]) ]))

    assert_equal 0, result.counts[:staging_only_cells]
    assert_equal 6, result.counts[:production_only_cells]
    assert_equal "Beta", result.rows.first.group
  end

  test "duplicate row labels are matched by occurrence" do
    twice = table(
      metric_key: "drug_spend",
      header_rows: header,
      rows: [ [ "Brand A", "$1.00", "$2.00" ], [ "Brand A", "$3.00", "$4.00" ] ]
    )

    result = CostAnalyticsComparison::Comparator.new.compare(staging: side([ group("Alpha", [ twice ]) ]), production: side([ group("Alpha", [ twice ]) ]))

    assert_equal [ "Brand A", "Brand A (2)" ], result.rows.map(&:label)
    assert_equal 4, result.counts[:matched_cells]
  end

  test "quarters that differ are reported" do
    result = CostAnalyticsComparison::Comparator.new.compare(
      staging: side([]),
      production: { groups: [], quarters: [ "Quarter 3 2026", "Quarter 4 2026" ] }
    )

    refute result.quarters_match?
  end

  test "numeric parsing understands money, percent, and negatives" do
    assert_equal 1234.5, CostAnalyticsComparison::Comparator.numeric("$1,234.50")
    assert_equal(-1200.0, CostAnalyticsComparison::Comparator.numeric("(1,200)"))
    assert_equal 91.0, CostAnalyticsComparison::Comparator.numeric("91%")
    assert_nil CostAnalyticsComparison::Comparator.numeric("—")
  end
end
