# frozen_string_literal: true

require "test_helper"

class FiqAutomation::ScenarioGeneratorTest < ActiveSupport::TestCase
  CATALOG = {
    "hospitals" => [ "North Hospital", "South Hospital" ],
    "departments" => [ "Oncology", "Pharmacy" ],
    "payors" => [ "Aetna", "Cigna" ],
    "products" => [ "Alpha;pegfilgrastim;package_size-1", "Beta;pegfilgrastim;package_size-2" ]
  }.freeze
  ANCHOR = { "hospitals" => "South Hospital", "departments" => "Oncology", "payors" => "Cigna", "products" => "Beta" }.freeze
  STRATEGIES = FiqAutomation::STRATEGIES.keys

  test "21 pairwise rows cover every pair of criterion, filter level, bulk and edit" do
    pairwise = generate.entries.select { |entry| entry.tier == "pairwise" }
    assert_equal 21, pairwise.size

    factors = pairwise.map do |entry|
      { "criterion" => entry.strategy, "filters" => entry.scenario["filter_level"], "bulk" => entry.scenario["bulk"], "edit" => entry.scenario["edit"] }
    end
    values = {
      "criterion" => STRATEGIES,
      "filters" => FiqAutomation::ScenarioGenerator::FILTER_LEVELS.map(&:first),
      "bulk" => FiqAutomation::ScenarioGenerator::BULK_LEVELS,
      "edit" => FiqAutomation::ScenarioGenerator::EDIT_LEVELS
    }
    values.keys.combination(2).each do |a, b|
      seen = factors.map { |factor| [ factor[a], factor[b] ] }.uniq
      expected = values[a].product(values[b])
      assert_empty expected - seen, "#{a} x #{b} misses #{(expected - seen).inspect}"
    end
  end

  test "filter values come from the anchor, and a product brand picks that brand's option" do
    entries = generate.entries
    four = entries.find { |entry| entry.scenario["filter_level"] == "all_four" }

    assert_equal({ "hospitals" => [ "South Hospital" ], "departments" => [ "Oncology" ], "payors" => [ "Cigna" ],
                   "products" => [ "Beta;pegfilgrastim;package_size-2" ] }, four.filters)
    assert_equal 4, four.filter_count
    none = entries.find { |entry| entry.scenario["filter_level"] == "none" }
    assert_equal 0, none.filter_count
  end

  test "an anchor value the filter panel does not list falls back to the panel's first value" do
    entries = generate(anchor: ANCHOR.merge("payors" => "Gone Plan")).entries
    payer = entries.find { |entry| entry.scenario["filter_level"] == "payer" }

    assert_equal [ "Aetna" ], payer.filters["payors"]
  end

  test "full runs every pairwise row on every criterion" do
    pairwise = generate(full: true).entries.select { |entry| entry.tier == "pairwise" }

    assert_equal 63, pairwise.size
    assert_equal STRATEGIES.sort, pairwise.map(&:strategy).uniq.sort
  end

  test "the focused scenarios follow, on the first criterion" do
    focused = generate.entries.select { |entry| entry.tier == "focused" }

    assert_equal FiqAutomation::ScenarioGenerator::FOCUSED, focused.map { |entry| entry.scenario["focus"] }
    assert_equal [ "highest_margin" ], focused.map(&:strategy).uniq
    switch = focused.find { |entry| entry.scenario["focus"] == "version_strategy_switch" }
    assert_equal "low_cost", switch.scenario["switch_to"]
  end

  test "bulk and edit percentages are set on the scenario" do
    entries = generate.entries.select { |entry| entry.tier == "pairwise" }

    assert_equal [ FiqAutomation::GLOBAL_BULK_PERCENT ], entries.select { |entry| entry.scenario["bulk"] == "global" }.map { |entry| entry.scenario["bulk_percent"] }.uniq
    assert_equal [ FiqAutomation::FILTERED_BULK_PERCENT ], entries.select { |entry| entry.scenario["bulk"] == "filtered" }.map { |entry| entry.scenario["bulk_percent"] }.uniq
    assert entries.select { |entry| entry.scenario["bulk"] == "none" }.none? { |entry| entry.scenario.key?("bulk_percent") }
  end

  test "the same inputs give the same list" do
    assert_equal generate.entries.map(&:to_h), generate.entries.map(&:to_h)
  end

  test "a group with no departments drops the department level" do
    entries = generate(catalog: CATALOG.merge("departments" => [])).entries.select { |entry| entry.tier == "pairwise" }

    assert_equal 18, entries.size
    refute_includes entries.map { |entry| entry.scenario["filter_level"] }, "department"
  end

  private

  def generate(catalog: CATALOG, anchor: ANCHOR, full: false)
    FiqAutomation::ScenarioGenerator.new(catalog: catalog, anchor: anchor, strategies: STRATEGIES, full: full).call
  end
end
