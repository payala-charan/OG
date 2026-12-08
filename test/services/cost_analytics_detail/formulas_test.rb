# frozen_string_literal: true

require "test_helper"

class CostAnalyticsDetail::FormulasTest < ActiveSupport::TestCase
  test "the MVASI example rounds cost per unit before the later metrics" do
    calculation = brand(
      units: BigDecimal("2910.10"),
      reimbursement: BigDecimal("95841.94"),
      invoice_total: BigDecimal("45006.83"),
      billing_total: BigDecimal("3230")
    )

    assert_equal BigDecimal("2910.10"), value(calculation, "total_units")
    assert_equal BigDecimal("13.93"), value(calculation, "product_cost_per_unit")
    assert_equal BigDecimal("40537.69"), value(calculation, "drug_spend")
    assert_equal BigDecimal("55304.25"), value(calculation, "total_margin")
    assert_equal BigDecimal("19.00"), value(calculation, "margin_per_unit")
    assert_equal BigDecimal("136.43"), value(calculation, "margin_percent")
  end

  test "a float total just under the displayed cents still rounds to those cents" do
    calculation = brand(units: 2910.0999999999995, reimbursement: 0, invoice_total: 0, billing_total: 1)

    assert_equal BigDecimal("2910.10"), value(calculation, "total_units")
  end

  test "missing utilization is an error and is not stored as zero" do
    calculation = CostAnalyticsDetail::Formulas.brand(
      units: nil, units_error: "No utilization rows were found.",
      reimbursement: nil, reimbursement_error: "No utilization rows were found.",
      invoice_total: BigDecimal("10"), billing_total: BigDecimal("1"), purchase_error: nil
    )

    assert_nil value(calculation, "total_units")
    assert_equal "No utilization rows were found.", calculation.metrics["total_units"][:error]
    assert_nil value(calculation, "drug_spend")
    assert_equal BigDecimal("10.00"), value(calculation, "product_cost_per_unit")
  end

  test "a real zero unit total is kept and blocks margin per unit" do
    calculation = brand(units: 0, reimbursement: 10, invoice_total: 5, billing_total: 1)

    assert_equal BigDecimal("0.00"), value(calculation, "total_units")
    assert_equal "Total units are zero.", calculation.metrics["margin_per_unit"][:error]
  end

  test "grand total sums money and units and recomputes rates" do
    first = brand(units: 10, reimbursement: 100, invoice_total: 100, billing_total: 10)
    second = brand(units: 10, reimbursement: 100, invoice_total: 300, billing_total: 10)
    total = CostAnalyticsDetail::Formulas.total([ first, second ])

    assert_equal BigDecimal("20.00"), value(total, "total_units")
    assert_equal BigDecimal("400.00"), value(total, "drug_spend")
    assert_equal BigDecimal("-200.00"), value(total, "total_margin")
    assert_equal BigDecimal("20.00"), value(total, "product_cost_per_unit")
    assert_equal BigDecimal("-10.00"), value(total, "margin_per_unit")
    assert_equal BigDecimal("-50.00"), value(total, "margin_percent")
  end

  test "one brand error blocks the grand total instead of dropping that brand" do
    healthy = brand(units: 10, reimbursement: 10, invoice_total: 10, billing_total: 1)
    broken = CostAnalyticsDetail::Formulas.brand(
      units: nil, units_error: "cms_total_units is nil on 1 utilization row.",
      reimbursement: 10, reimbursement_error: nil,
      invoice_total: 10, billing_total: 1, purchase_error: nil
    )

    total = CostAnalyticsDetail::Formulas.total([ healthy, broken ])

    assert_nil value(total, "total_units")
    assert_match "cms_total_units is nil", total.metrics["total_units"][:error]
  end

  private

  def brand(units:, reimbursement:, invoice_total:, billing_total:)
    CostAnalyticsDetail::Formulas.brand(
      units: units, units_error: nil,
      reimbursement: reimbursement, reimbursement_error: nil,
      invoice_total: invoice_total, billing_total: billing_total, purchase_error: nil
    )
  end

  def value(calculation, key)
    calculation.metrics[key][:value]
  end
end
