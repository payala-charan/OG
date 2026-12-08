# frozen_string_literal: true

require "test_helper"

class CostAnalyticsDetail::TablesTest < ActiveSupport::TestCase
  test "keeps every brand row and marks the grand total row" do
    raw = [
      {
        "title" => "Quarterly - Total Units Export XLSX",
        "header_rows" => [ [ "Brand", "Quarter 2 2026", "Quarter 3 2026", "Total" ] ],
        "rows" => [
          [ "Brand A", "1,000.00", "900.00", "1,900.00" ],
          [ "Brand B", "  500.00 ", "400.00", "900.00" ],
          [ "Grand Total", "1,500.00", "1,300.00", "2,800.00" ]
        ]
      }
    ]

    table = CostAnalyticsDetail::Tables.build(raw).first

    assert_equal "total_units", table["metric_key"]
    assert_equal "Total Units Used", table["metric_label"]
    assert_equal [ [ "Brand", "Quarter 2 2026", "Quarter 3 2026", "Total" ] ], table["header_rows"]
    assert_equal 3, table["rows"].size
    assert_equal "500.00", table["rows"][1][1]
    assert_equal 2, table["grand_total_row"]
  end

  test "orders the six metric tables first and keeps unmatched tables last" do
    raw = [
      { "title" => "Quarterly - Margin Per Unit", "header_rows" => [], "rows" => [ [ "Grand Total", "1" ] ] },
      { "title" => "Quarterly - Something Else", "header_rows" => [], "rows" => [ [ "Grand Total", "2" ] ] },
      { "title" => "Quarterly - Total Units", "header_rows" => [], "rows" => [ [ "Grand Total", "3" ] ] }
    ]

    tables = CostAnalyticsDetail::Tables.build(raw)

    assert_equal [ "total_units", "margin_per_unit", nil ], tables.map { |table| table["metric_key"] }
    assert_equal "Quarterly - Something Else", tables.last["metric_label"]
  end

  test "a table without a grand total row has no grand total index" do
    raw = [ { "title" => "Quarterly - Total Units", "header_rows" => [], "rows" => [ [ "Brand A", "1" ] ] } ]

    assert_nil CostAnalyticsDetail::Tables.build(raw).first["grand_total_row"]
  end
end
