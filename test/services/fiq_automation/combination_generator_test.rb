# frozen_string_literal: true

require "test_helper"

class FiqAutomation::CombinationGeneratorTest < ActiveSupport::TestCase
  # The sizes of Pegfilgrastim in Quarter 3 2026: 7 hospitals, 12 departments, 46 payors, 6 products.
  CATALOG = {
    "hospitals" => (1..7).map { |n| "Hospital #{n}" },
    "departments" => (1..12).map { |n| "Department #{n}" },
    "payors" => (1..46).map { |n| "Payor #{format('%02d', n)}" },
    "products" => (1..6).map { |n| "Brand #{n};peg;package_size-#{n}" }
  }.freeze

  test "the same seed and the same catalog give the same list in the same order" do
    first = generate(seed: 1)
    second = generate(seed: 1)
    shuffled = generate(seed: 1, catalog: CATALOG.transform_values(&:reverse))

    assert_equal first.entries.map(&:to_a), second.entries.map(&:to_a)
    assert_equal first.entries.map(&:to_a), shuffled.entries.map(&:to_a), "the order the page lists options in must not matter"
  end

  test "another seed changes the sampled tiers but not the enumerated ones" do
    one = generate(seed: 1, max: 1000)
    two = generate(seed: 2, max: 1000)

    %w[baseline one_value select_all].each do |tier|
      assert_equal tier_entries(one, tier), tier_entries(two, tier)
    end
    refute_equal tier_entries(one, "two_filters"), tier_entries(two, "two_filters")
    refute_equal tier_entries(one, "two_values"), tier_entries(two, "two_values"), "the payor pair sample follows the seed"
  end

  test "tier counts are right for 7 hospitals, 12 departments, 46 payors and 6 products" do
    result = generate(seed: 1)
    generated = result.tiers.transform_values { |counts| counts["generated"] }

    assert_equal 1, generated["baseline"]
    assert_equal 71, generated["one_value"]
    assert_equal 21 + 66 + 15 + 50, generated["two_values"]
    assert_equal 4, generated["select_all"]
    assert_equal({ "hospitals" => 7, "departments" => 12, "payors" => 46, "products" => 6 }, result.catalog_sizes)
  end

  test "every pair of hospitals, departments and products is listed once" do
    pairs = generate(seed: 1).entries.select { |entry| entry.tier == "two_values" }
    by_filter = FiqAutomation::FILTER_KEYS.index_with { |key| pairs.select { |entry| entry.filters[key].any? }.map { |entry| entry.filters[key] } }

    assert_equal 21, by_filter["hospitals"].uniq.size
    assert_equal 21, by_filter["hospitals"].size
    assert_equal 66, by_filter["departments"].size
    assert_equal 15, by_filter["products"].size
    assert_equal 50, by_filter["payors"].uniq.size
    assert(pairs.all? { |entry| entry.filter_count == 1 })
  end

  test "the cap is respected and the cut is recorded per tier" do
    result = generate(seed: 1, max: 300)

    assert_equal 300, result.entries.size
    assert_equal 300, result.tiers.values.sum { |counts| counts["generated"] }
    assert_equal 8, result.tiers.values.sum { |counts| counts["cut"] }
    assert_equal({ "planned" => 15, "generated" => 7, "cut" => 8 }, result.tiers["four_filters"])
    assert_equal 0, result.tiers["two_filters"]["cut"]
  end

  test "a small cap keeps the earlier tiers first" do
    result = generate(seed: 1, max: 10)

    assert_equal 10, result.entries.size
    assert_equal "baseline", result.entries.first.tier
    assert_equal [ "baseline" ] + [ "one_value" ] * 9, result.entries.map(&:tier)
    assert_equal 62, result.tiers["one_value"]["cut"]
    assert_equal 152, result.tiers["two_values"]["cut"]
    assert_equal 4, result.tiers["select_all"]["cut"]
    assert_equal 0, result.tiers["two_filters"]["generated"]
  end

  test "Select All combinations carry every value of one filter" do
    entries = generate(seed: 1).entries.select { |entry| entry.tier == "select_all" }

    assert_equal 4, entries.size
    assert_equal FiqAutomation::FILTER_KEYS, entries.map { |entry| entry.filters.find { |_key, values| values.any? }.first }
    entries.each do |entry|
      key, values = entry.filters.find { |_k, v| v.any? }
      assert_equal CATALOG.fetch(key).sort, values.sort
      assert_equal 1, entry.filter_count
    end
  end

  test "multi-filter tiers use the right number of filters, one or two values each, and never repeat" do
    result = generate(seed: 1, max: 1000)

    { "two_filters" => 2, "three_filters" => 3, "four_filters" => 4 }.each do |tier, count|
      entries = result.entries.select { |entry| entry.tier == tier }
      assert entries.any?, "#{tier} has combinations"
      assert(entries.all? { |entry| entry.filter_count == count })
      assert(entries.all? { |entry| entry.filters.values.reject(&:empty?).all? { |values| values.size.between?(1, 2) } })
      assert_equal entries.size, entries.map { |entry| entry.filters.values }.uniq.size
    end
    assert_equal 40, result.tiers["two_filters"]["generated"]
    assert_equal 25, result.tiers["three_filters"]["generated"]
    assert_equal 15, result.tiers["four_filters"]["generated"]
  end

  test "every value in a combination is a value of the catalog, in catalog order" do
    generate(seed: 3, max: 1000).entries.each do |entry|
      entry.filters.each do |key, values|
        assert_empty values - CATALOG.fetch(key)
        assert_equal values, values.sort_by { |value| [ value.downcase, value ] }
      end
    end
  end

  test "the four-filter tier can be left out" do
    generator = FiqAutomation::CombinationGenerator.new(catalog: CATALOG, seed: 1, max_combinations: 1000, include_all_four: false)

    assert_equal 0, generator.call.tiers["four_filters"]["planned"]
  end

  test "an empty catalog still gives the baseline" do
    result = FiqAutomation::CombinationGenerator.new(catalog: {}, seed: 1).call

    assert_equal [ "baseline" ], result.entries.map(&:tier)
    assert_equal FiqAutomation::FILTER_KEYS.index_with { [] }, result.entries.first.filters
    assert_equal 0, result.entries.first.filter_count
  end

  test "a filter with a single value gets no pairs" do
    catalog = { "hospitals" => [ "Only" ], "departments" => [ "A", "B" ] }
    result = FiqAutomation::CombinationGenerator.new(catalog: catalog, seed: 1, max_combinations: 100).call

    pairs = result.entries.select { |entry| entry.tier == "two_values" }
    assert_equal [ [ "A", "B" ] ], pairs.map { |entry| entry.filters["departments"] }
  end

  private

  def generate(seed:, max: 300, catalog: CATALOG)
    FiqAutomation::CombinationGenerator.new(catalog: catalog, seed: seed, max_combinations: max).call
  end

  def tier_entries(result, tier)
    result.entries.select { |entry| entry.tier == tier }.map(&:to_a)
  end
end
