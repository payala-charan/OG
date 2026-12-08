# frozen_string_literal: true

require "test_helper"

class CostAnalyticsDetail::DatabaseSourceTest < ActiveSupport::TestCase
  test "zero prices and zero quantities stay in the billing and invoice totals" do
    packages = CostAnalyticsDetail::PackageSizes.new([
      [ "55513020721", nil, nil, 40 ],
      [ "55513020621", nil, nil, 10 ]
    ])
    lines = [
      { price: BigDecimal("10"), quantity: 1, ndc: "55513020721" },
      { price: BigDecimal("0"), quantity: 5, ndc: "55513020621" }
    ]

    error, invoice, billing = CostAnalyticsDetail::DatabaseSource.purchase_totals(lines, packages)

    assert_nil error
    assert_equal BigDecimal("10"), invoice
    assert_equal BigDecimal("90"), billing
  end

  test "a nil invoice price is an error and is not counted as zero" do
    packages = CostAnalyticsDetail::PackageSizes.new([ [ "55513020721", nil, nil, 40 ] ])
    lines = [ { price: nil, quantity: 2, ndc: "55513020721" } ]

    error, invoice, billing = CostAnalyticsDetail::DatabaseSource.purchase_totals(lines, packages)

    assert_equal "Invoice price is nil for NDC 55513020721.", error
    assert_nil invoice
    assert_nil billing
  end

  test "a missing package size names the ndc" do
    packages = CostAnalyticsDetail::PackageSizes.new([])
    lines = [ { price: 1, quantity: 1, ndc: "55513020721" } ]

    error, = CostAnalyticsDetail::DatabaseSource.purchase_totals(lines, packages)

    assert_equal "No billing unit per package size was found for NDC 55513020721.", error
  end
end
