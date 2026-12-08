# frozen_string_literal: true

require "test_helper"

class FiqAutomation::LocalOnlyTest < ActiveSupport::TestCase
  setup do
    @previous = ENV["FAT_LOCAL_URL"]
  end

  teardown do
    ENV["FAT_LOCAL_URL"] = @previous
  end

  test "localhost and 127.0.0.1 on port 3000 are accepted" do
    assert_equal "http://localhost:3000", FiqAutomation.assert_local_url!("http://localhost:3000")
    assert_equal "http://127.0.0.1:3000", FiqAutomation.assert_local_url!("http://127.0.0.1:3000/")
  end

  test "staging, production, other ports and look-alike hosts are refused" do
    [
      "https://stg-savings.inpharmd.ai",
      "https://savings.inpharmd.ai",
      "http://localhost:3001",
      "http://localhost",
      "https://localhost:3000",
      "http://localhost.evil.test:3000",
      "http://evil.test:3000@localhost:3000",
      "http://user@localhost:3000",
      "http://localhost:3000/login",
      "http://[::1]:3000",
      "http://0.0.0.0:3000",
      "",
      "not a url"
    ].each do |url|
      error = assert_raises(FiqAutomation::ConfigurationError, "#{url.inspect} must be refused") { FiqAutomation.assert_local_url!(url) }
      assert_match(/never runs against staging or production|not a valid URL/, error.message)
    end
  end

  test "a team on a configured staging address does not start" do
    ENV["FAT_LOCAL_URL"] = "https://stg-savings.inpharmd.ai"

    assert_raises(FiqAutomation::ConfigurationError) { FiqAutomation.environment_for("147") }
  end

  test "the configured local address gives FIQ on this computer" do
    ENV["FAT_LOCAL_URL"] = "http://localhost:3000"

    assert_equal "http://localhost:3000", FiqAutomation.environment_for("147").base_url
  end

  test "a run with another base URL is not valid" do
    run = FiqAutomationRun.new(team_id: "147", base_url: "https://savings.inpharmd.ai", groups: [ "Pegfilgrastim" ], quarter: "Quarter 3 2026", strategies: [ "low_cost" ], seed: 1)

    refute run.valid?
    assert_includes run.errors[:base_url].join, "staging or production"
  end

  test "money is parsed to decimals and a missing total stays nil" do
    assert_equal BigDecimal("1234.5"), FiqAutomation.parse_money("$1,234.50")
    assert_equal BigDecimal("-12"), FiqAutomation.parse_money("-$12")
    assert_equal BigDecimal("-12.25"), FiqAutomation.parse_money("($12.25)")
    assert_equal BigDecimal("0"), FiqAutomation.parse_money("$0")
    assert_equal BigDecimal("1000"), FiqAutomation.parse_money("1,000")
    assert_nil FiqAutomation.parse_money("")
    assert_nil FiqAutomation.parse_money(nil)
    assert_nil FiqAutomation.parse_money("—")
    assert_nil FiqAutomation.parse_money("N/A")
    assert_equal "1234.5", FiqAutomation.decimal_string(BigDecimal("1234.50"))
    assert_nil FiqAutomation.decimal_string(nil)
  end
end
