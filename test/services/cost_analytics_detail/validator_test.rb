# frozen_string_literal: true

require "test_helper"

class CostAnalyticsDetail::ValidatorTest < ActiveSupport::TestCase
  class FixedSource
    def initialize(calculations)
      @calculations = calculations
    end

    def measure(group:, brand:, period_id:)
      @calculations[[ group, brand, period_id ]]
    end
  end

  setup do
    @run = CostAnalyticsDetailRun.create!(
      team_id: "198", environment: "staging", status: :completed,
      baseline_quarter: "Quarter 2 2026", comparitor_quarter: "Quarter 3 2026",
      total_groups: 1, total_tables: 6, details: [ group_payload ]
    )
  end

  test "a matching brand and its grand total pass" do
    validate_with("MVASI" => inputs(units: 10, reimbursement: 50, invoice: 20, billing: 10))

    @run.reload
    assert @run.validation_completed?
    row = brand_row("MVASI")
    quarter = row["quarters"].first
    assert_equal [ "pass" ], quarter["metrics"].map { |metric| metric["status"] }.uniq
    assert_equal "10.00", quarter["metrics"].first["database"]
    assert_equal "$2.00", metric(quarter, "product_cost_per_unit")["database"]

    total = brand_row("Grand Total")["quarters"].first
    assert_equal "pass", metric(total, "total_units")["status"]
    assert_equal "10.00", metric(total, "total_units")["database"]
  end

  test "a different extracted number is a mismatch and a blank cell stays missing" do
    @run.update!(details: [ group_payload(q2_units: "11.00", q3_units: "—") ])
    validate_with("MVASI" => inputs(units: 10, reimbursement: 50, invoice: 20, billing: 10))

    units = metric(brand_row("MVASI")["quarters"].first, "total_units")
    assert_equal "mismatch", units["status"]
    assert_equal "11.00", units["extracted"]
    assert_equal "10.00", units["database"]

    second = brand_row("MVASI")["quarters"].second
    assert_equal "missing", metric(second, "total_units")["status"]
    assert_equal "Extracted value is blank.", metric(second, "total_units")["message"]
    assert_equal "10.00", metric(second, "total_units")["database"]
  end

  test "no utilization rows do not compare as zero" do
    missing = CostAnalyticsDetail::Formulas.brand(
      units: nil, units_error: "No utilization rows were found.",
      reimbursement: nil, reimbursement_error: "No utilization rows were found.",
      invoice_total: nil, billing_total: nil, purchase_error: "No purchase lines were found."
    )
    validate_with("MVASI" => missing)

    units = metric(brand_row("MVASI")["quarters"].first, "total_units")
    assert_equal "missing", units["status"]
    assert_nil units["database"]
    assert_equal "No utilization rows were found.", units["message"]
  end

  private

  def validate_with(brands)
    calculations = {}
    brands.each do |name, calculation|
      calculations[[ "Bevacizumab", name, 7 ]] = calculation
      calculations[[ "Bevacizumab", name, 8 ]] = calculation
    end
    CostAnalyticsDetail::Validator.new(@run, source: FixedSource.new(calculations)).call
  end

  def inputs(units:, reimbursement:, invoice:, billing:)
    CostAnalyticsDetail::Formulas.brand(
      units: units, units_error: nil,
      reimbursement: reimbursement, reimbursement_error: nil,
      invoice_total: invoice, billing_total: billing, purchase_error: nil
    )
  end

  def brand_row(name)
    @run.validation_results["groups"].first["rows"].find { |row| row["name"] == name }
  end

  def metric(quarter, key)
    quarter["metrics"].find { |item| item["key"] == key }
  end

  def group_payload(q2_units: "10.00", q3_units: "10.00")
    values = {
      "total_units" => [ q2_units, q3_units ],
      "product_cost_per_unit" => [ "$2.00", "$2.00" ],
      "drug_spend" => [ "$20.00", "$20.00" ],
      "total_margin" => [ "$30.00", "$30.00" ],
      "margin_per_unit" => [ "$3.00", "$3.00" ],
      "margin_percent" => [ "150.00%", "150.00%" ]
    }
    tables = values.map do |key, (first, second)|
      {
        "metric_key" => key,
        "metric_label" => key,
        "header_rows" => [ [ "Brand", "Quarter 2 2026", "Quarter 3 2026", "Total" ] ],
        "rows" => [
          [ "MVASI", first, second, first ],
          [ "Grand Total", first, second, first ]
        ]
      }
    end
    { "name" => "Bevacizumab", "url" => "https://example.test/cost", "error" => nil, "tables" => tables }
  end
end
