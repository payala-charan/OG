# frozen_string_literal: true

require "test_helper"

class FiqAutomation::ScenarioExplainerTest < ActiveSupport::TestCase
  setup do
    user = User.create!(email: "fiq-explain-#{SecureRandom.hex(4)}@example.com", password: "password")
    @run = user.fiq_automation_runs.create!(team_id: "147", base_url: "http://localhost:3000", groups: [ "Pegfilgrastim" ], quarter: "Quarter 3 2026",
                                            strategies: [ "low_cost" ], seed: 1, status: :completed, mode: "scenarios")
    @explainer = FiqAutomation::ScenarioExplainer.new(@run)
  end

  test "a pairwise scenario is described by its filters, bulk % and edit" do
    combination = add(1, scenario: { "bulk" => "filtered", "bulk_percent" => 60, "edit" => "percent", "edit_percent" => 40 },
                         filters: { "payors" => [ "Aetna" ], "hospitals" => [ "North" ] })

    assert_equal "Hospital + Payer filters · bulk 60% after filtering · edit one row to 40%", @explainer.description(combination)
    assert_equal "Hospital: North · Payer: Aetna", @explainer.filters_text(combination)
  end

  test "the steps put the filter before a filtered bulk %, and name the edited row" do
    combination = add(1, scenario: { "bulk" => "filtered", "bulk_percent" => 60, "edit" => "percent", "edit_percent" => 40 },
                         filters: { "payors" => [ "Aetna" ] },
                         checks: { "edited_rows" => [ { "id" => "9", "kind" => "percent", "value" => 40, "label" => "Aetna · Alpha → Beta" } ] })
    steps = @explainer.steps(combination)

    filter = steps.index { |step| step.start_with?("Filters → tick Payer: Aetna") }
    bulk = steps.index { |step| step.include?("Custom 60%") }
    assert filter && bulk && filter < bulk, steps.inspect
    assert(steps.any? { |step| step == "In row Aetna · Alpha → Beta (row id 9), set Conv. % to 40%." }, steps.inspect)
    assert_includes steps.first, "Pegfilgrastim, Quarter 3 2026"
  end

  test "scenarios that fail on the same row and column are one finding; money differences are high" do
    same = { "check" => "version_vs_live", "row" => "1", "id" => "72542", "field" => "units", "expected" => "live \"15.67\"", "actual" => "version \"15.69\"" }
    money = { "check" => "version_vs_live", "row" => "TOTAL", "field" => "total_margin", "expected" => "537770", "actual" => "537734" }
    add(1, status: "version_mismatch", diffs: [ same, money ])
    add(2, status: "version_mismatch", diffs: [ same.merge("check" => "version_vs_live (after switch)"), money ])
    add(3, status: "export_mismatch", diffs: [ { "check" => "live_export", "row" => "2", "id" => "5", "field" => "percent", "expected" => "40", "actual" => "100" } ])
    add(4, status: "passed", diffs: [ { "check" => "live_export", "row" => "2", "field" => "cost_diff", "warning" => true } ])

    findings = @explainer.findings

    assert_equal 2, findings.size
    assert_equal [ 1, 2 ], findings.first.combinations.map(&:seq)
    assert_equal "high", findings.first.severity
    assert_match(/Saved version vs live screen: Units differ on row 72542; Total margin differ/, findings.first.title)
    assert_equal "medium", findings.last.severity
  end

  test "check labels and values read as words" do
    assert_equal "Saved version vs live screen (after switch)", FiqAutomation::ScenarioExplainer.check_label("version_vs_live (after switch)")
    assert_equal "15.67", FiqAutomation::ScenarioExplainer.clean_value("live \"15.67\"")
  end

  private

  def add(seq, **attrs)
    @run.combinations.create!({ seq: seq, group: "Pegfilgrastim", quarter: "Quarter 3 2026", strategy: "low_cost", tier: "pairwise", status: "passed",
                                scenario: { "bulk" => "none", "edit" => "none" } }.merge(attrs))
  end
end
