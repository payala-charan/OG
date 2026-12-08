# frozen_string_literal: true

require "test_helper"

class CostAnalyticsDetail::PackageSizesTest < ActiveSupport::TestCase
  test "finds a package size on ndc, alternate, or other codes" do
    sizes = CostAnalyticsDetail::PackageSizes.new([
      [ "11111111111", nil, nil, 4 ],
      [ nil, "55513020721", nil, 40 ],
      [ nil, nil, "55513092410,55513053010, 55513053020", 10 ]
    ])

    assert_equal 4, sizes.size_for("11111111111")
    assert_equal 40, sizes.size_for("55513-0207-21")
    assert_equal 10, sizes.size_for("55513053020")
  end

  test "a short ndc matches the 11 digit code" do
    sizes = CostAnalyticsDetail::PackageSizes.new([ [ "00000000123", nil, nil, 8 ] ])

    assert_equal 8, sizes.size_for("123")
  end

  test "two package sizes for one code are multiple and a miss stays missing" do
    sizes = CostAnalyticsDetail::PackageSizes.new([
      [ "55513020721", nil, nil, 40 ],
      [ "55513020721", nil, nil, 10 ]
    ])

    assert_equal :multiple, sizes.size_for("55513020721")
    assert_equal :missing, sizes.size_for("99999999999")
  end
end
