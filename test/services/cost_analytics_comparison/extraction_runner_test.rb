# frozen_string_literal: true

require "test_helper"
require "minitest/mock"

class CostAnalyticsComparisonExtractionRunnerTest < ActiveSupport::TestCase
  class FakeBrowser
    def start = raise("browser should not start in hand-off tests")
    def quit = nil
  end

  GROUPS = [ { "name" => "Alpha", "url" => "x", "error" => nil, "tables" => [ { "metric_key" => "drug_spend", "header_rows" => [], "rows" => [] } ] } ].freeze

  setup do
    @user = User.create!(email: "cac-hand-#{SecureRandom.hex(4)}@example.com", password: "password")
    @run = @user.cost_analytics_comparison_runs.create!(team_id: "147", status: :running, staging_status: "running", production_status: "running")
    @extracts = []
    @compares = 0
  end

  def runner_for(environment)
    CostAnalyticsComparison::ExtractionRunner.new(@run.reload, environment, browser: FakeBrowser.new)
  end

  def record_extract(run, environment, quarters: nil)
    @extracts << [ environment, quarters ]
  end

  def record_compare(_run)
    @compares += 1
  end

  def hand_off(environment, baseline, comparator)
    CostAnalyticsComparison.stub(:extract, method(:record_extract)) do
      CostAnalyticsComparison.stub(:compare, method(:record_compare)) do
        runner_for(environment).send(:hand_off, GROUPS, baseline, comparator)
      end
    end
  end

  test "the first side to finish waits for the other" do
    hand_off("staging", "Quarter 1 2026", "Quarter 2 2026")

    @run.reload
    assert_equal "completed", @run.staging_status
    assert_equal "Staging saved, waiting for production", @run.progress_message
    assert_empty @extracts
    assert_equal 0, @compares
  end

  test "matching quarters go straight to comparison" do
    hand_off("staging", "Quarter 1 2026", "Quarter 2 2026")
    hand_off("production", "Quarter 1 2026", "Quarter 2 2026")

    assert_empty @extracts
    assert_equal 1, @compares
    refute @run.reload.quarters_realigned
  end

  test "production is re-read on staging's quarters when they differ" do
    hand_off("staging", "Quarter 1 2026", "Quarter 2 2026")
    hand_off("production", "Quarter 3 2026", "Quarter 4 2026")

    assert_equal [ [ "production", [ "Quarter 1 2026", "Quarter 2 2026" ] ] ], @extracts
    assert_equal 0, @compares
    @run.reload
    assert @run.quarters_realigned
    assert_equal "pending", @run.production_status
  end

  test "after the realign, a second production pull is compared and not realigned again" do
    hand_off("staging", "Quarter 1 2026", "Quarter 2 2026")
    hand_off("production", "Quarter 3 2026", "Quarter 4 2026")
    hand_off("production", "Quarter 1 2026", "Quarter 2 2026")

    assert_equal 1, @extracts.size
    assert_equal 1, @compares
  end
end
