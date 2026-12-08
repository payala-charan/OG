# frozen_string_literal: true

require "test_helper"

class MarginReportValidation::ComparatorTest < ActiveSupport::TestCase
  Table = MarginReportValidation::Table
  Comparator = MarginReportValidation::Comparator

  def table(environment, headers, rows, quarters = [ "Quarter 2 2026", "Quarter 3 2026" ])
    Table.new(environment: environment, headers: headers, rows: rows, baseline_quarter: quarters[0], comparitor_quarter: quarters[1])
  end

  test "matches rows by medication, not position, and flags changed cells" do
    headers = [ "MEDICATION", "TOTAL MARGIN", "VERSION" ]
    staging = table("staging", headers, [ [ "Pegfilgrastim", "$625,837", "Select Version" ], [ "Bevacizumab", "$518,070", "Select Version" ] ])
    production = table("production", headers, [ [ "Bevacizumab", "$518,059", "Select Version" ], [ "Pegfilgrastim", "$625,837", "No Saved Version" ] ])

    result = Comparator.new.compare(staging: staging, production: production)
    counts = result.counts

    assert_equal 2, counts[:total_rows]
    assert_equal 6, counts[:total_cells]
    assert_equal 4, counts[:matched_cells]
    assert_equal 2, counts[:mismatched_cells]

    margin = result.rows.find { |row| row.label == "Bevacizumab" }.cells.find { |cell| cell.column == "TOTAL MARGIN" }
    assert_equal Comparator::MISMATCH, margin.status
    assert_equal(-11.0, margin.difference)

    version = result.rows.find { |row| row.label == "Pegfilgrastim" }.cells.find { |cell| cell.column == "VERSION" }
    assert_equal Comparator::MISMATCH, version.status
    assert_nil version.difference
  end

  test "rows and columns present on one side only are reported as such" do
    staging = table("staging", [ "MEDICATION", "A", "B" ], [ [ "Filgrastim", "1", "2" ], [ "Rituximab", "3", "4" ] ])
    production = table("production", [ "MEDICATION", "A", "C" ], [ [ "Filgrastim", "1", "9" ], [ "Denosumab", "5", "6" ] ])

    result = Comparator.new.compare(staging: staging, production: production)
    counts = result.counts

    assert_equal [ "MEDICATION", "A", "B", "C" ], result.columns.map(&:name)
    assert_equal 1, counts[:staging_only_rows]
    assert_equal 1, counts[:production_only_rows]
    assert_equal 1, counts[:staging_only_columns]
    assert_equal 1, counts[:production_only_columns]

    filgrastim = result.rows.find { |row| row.label == "Filgrastim" }
    assert_equal [ Comparator::MATCH, Comparator::MATCH, Comparator::STAGING_ONLY, Comparator::PRODUCTION_ONLY ], filgrastim.cells.map(&:status)
    assert_equal :staging, result.rows.find { |row| row.label == "Rituximab" }.presence
  end

  test "whitespace differences are not mismatches and duplicate names stay separate" do
    staging = table("staging", [ "MEDICATION", "A" ], [ [ "Filgrastim", " $1.02 " ], [ "Filgrastim", "x" ] ])
    production = table("production", [ "MEDICATION", "A" ], [ [ "Filgrastim", "$1.02" ], [ "Filgrastim", "y" ] ])

    result = Comparator.new.compare(staging: staging, production: production)

    assert_equal [ "Filgrastim", "Filgrastim (2)" ], result.rows.map(&:label)
    assert result.rows.first.match?
    refute result.rows.last.match?
  end

  test "parses displayed money and percents" do
    assert_equal(-0.61, Comparator.numeric("-$0.61"))
    assert_equal 688_920.0, Comparator.numeric("$688,920")
    assert_equal 91.0, Comparator.numeric("91%")
    assert_equal(-1200.0, Comparator.numeric("(1,200)"))
    assert_nil Comparator.numeric("—")
    assert_nil Comparator.numeric("Select Version")
  end

  test "duplicate header names get their quarter group" do
    columns = [
      { name: "MEDICATION", group: "MEDICATION" },
      { name: "MARGIN PER UNIT", group: "Q2 2026" },
      { name: "MARGIN PER UNIT", group: "Q3 2026" },
      { name: "VERSION", group: "Q3 2026" }
    ]
    assert_equal [ "MEDICATION", "MARGIN PER UNIT (Q2 2026)", "MARGIN PER UNIT (Q3 2026)", "VERSION" ], Table.unique_headers(columns)
  end
end
