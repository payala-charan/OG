# frozen_string_literal: true

require "test_helper"

class FiqAutomation::AiReviewTest < ActiveSupport::TestCase
  setup do
    user = User.create!(email: "fiq-ai-#{SecureRandom.hex(4)}@example.com", password: "password")
    @run = user.fiq_automation_runs.create!(team_id: "147", base_url: "http://localhost:3000", groups: [ "Pegfilgrastim" ], quarter: "Quarter 3 2026",
                                            strategies: [ "low_cost" ], seed: 1, status: :completed, mode: "scenarios")
    @run.combinations.create!(seq: 1, group: "Pegfilgrastim", quarter: "Quarter 3 2026", strategy: "low_cost", tier: "pairwise", status: "version_mismatch",
                              scenario: { "bulk" => "none", "edit" => "none" },
                              filters: { "payors" => [ "MEDICARE PART A AND B" ], "hospitals" => [ "Kettering Health Dayton" ] },
                              checks: { "version_vs_live" => { "passed" => false } },
                              diffs: [ { "check" => "version_vs_live", "row" => "1", "id" => "72542", "label" => "MEDICARE PART A AND B · UDENYCA → Ziextenzo",
                                         "field" => "units", "expected" => "live \"15.67\"", "actual" => "version \"15.69\"" } ])
  end

  test "names are masked before sending and put back in the stored review" do
    sent = nil
    client = lambda do |messages|
      sent = messages.last["content"]
      key = JSON.parse(sent).dig("findings", 0, "key")
      JSON.generate("overview" => "PAYER_1 differs on PRODUCT_2.",
                    "findings" => [ { "key" => key, "summary" => "Units on PAYER_1 · PRODUCT_1 → PRODUCT_2 differ.", "severity" => "medium", "confidence" => "high",
                                      "reproduce_steps" => [ "Filter HOSPITAL_1" ], "what_to_check" => [ "Rounding" ] } ])
    end

    review = FiqAutomation::AiReview.new(@run, client: client, api_key: "sk-test", model: "gpt-test").call

    [ "MEDICARE", "Kettering", "UDENYCA", "Ziextenzo" ].each { |name| refute_includes sent, name }
    assert_includes sent, "15.67"
    assert_includes sent, "72542"
    assert_equal "done", review["status"]
    assert_equal "MEDICARE PART A AND B differs on Ziextenzo.", review["overview"]
    assert_equal "Units on MEDICARE PART A AND B · UDENYCA → Ziextenzo differ.", review["findings"].first["summary"]
    assert_equal [ "Filter Kettering Health Dayton" ], review["findings"].first["reproduce_steps"]
    assert_equal "done", @run.reload.ai_review["status"]
    refute_includes @run.ai_review["sent"].to_json, "MEDICARE"
  end

  test "without a key nothing is sent and the page says how to turn it on" do
    client = ->(_messages) { flunk "nothing may be sent without a key" }
    review = FiqAutomation::AiReview.new(@run, client: client, api_key: nil).call

    assert_equal "unavailable", review["status"]
    assert_match "OPENAI_API_KEY", review["error"]
  end

  test "a failed call is stored without the key" do
    client = ->(_messages) { raise FiqAutomation::Error, "bad key sk-secret-123" }
    review = FiqAutomation::AiReview.new(@run, client: client, api_key: "sk-secret-123").call

    assert_equal "failed", review["status"]
    refute_includes review["error"], "sk-secret-123"
  end

  test "a run where everything passed needs no call" do
    @run.combinations.update_all(status: "passed", diffs: [])
    client = ->(_messages) { flunk "no call when nothing failed" }

    assert_equal "done", FiqAutomation::AiReview.new(@run, client: client, api_key: "sk-test").call["status"]
  end
end
