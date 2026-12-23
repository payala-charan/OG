# frozen_string_literal: true

require "test_helper"
require "tmpdir"

class CostAnalyticsComparisonRunnerTest < ActiveSupport::TestCase
  setup do
    @previous_dir = ENV["COST_ANALYTICS_COMPARISONS_DIR"]
    @dir = Dir.mktmpdir("cac-compare")
    ENV["COST_ANALYTICS_COMPARISONS_DIR"] = @dir
    @user = User.create!(email: "cac-runner-#{SecureRandom.hex(4)}@example.com", password: "password")
  end

  teardown do
    ENV["COST_ANALYTICS_COMPARISONS_DIR"] = @previous_dir
    FileUtils.remove_entry(@dir) if @dir && File.directory?(@dir)
  end

  def groups(brand_b_value)
    [ {
      "name" => "Alpha",
      "url" => "https://example.test/alpha",
      "error" => nil,
      "tables" => [ {
        "metric_key" => "drug_spend",
        "metric_label" => "Drug Spend",
        "title" => "Quarterly - Drug Spend",
        "header_rows" => [ [ "Brand", "Quarter 1 2026", "Quarter 2 2026" ] ],
        "rows" => [ [ "Brand A", "$10.00", "$12.00" ], [ "Brand B", "$5.00", brand_b_value ], [ "Grand Total", "$15.00", "$17.00" ] ],
        "grand_total_row" => 2
      } ]
    } ]
  end

  def run_with(staging_value:, production_value:)
    CostAnalyticsComparisonRun.create!(
      user: @user,
      team_id: "147",
      status: :running,
      staging_status: "completed",
      production_status: "completed",
      details: {
        "staging" => { "baseline_quarter" => "Quarter 1 2026", "comparitor_quarter" => "Quarter 2 2026", "groups" => groups(staging_value) },
        "production" => { "baseline_quarter" => "Quarter 1 2026", "comparitor_quarter" => "Quarter 2 2026", "groups" => groups(production_value) }
      }
    )
  end

  test "identical pulls complete with every cell matching and a workbook saved" do
    run = run_with(staging_value: "$6.00", production_value: "$6.00")

    CostAnalyticsComparison::ComparisonRunner.new(run).call

    run.reload
    assert run.completed?
    assert_equal 6, run.total_cells
    assert_equal 6, run.matched_cells
    assert_equal 0, run.mismatched_cells
    assert_equal "All cells match", run.progress_message
    assert run.file_path.present?, "the result workbook should exist"
  end

  test "a different value is counted, listed, and written to the workbook" do
    run = run_with(staging_value: "$6.00", production_value: "$7.50")

    CostAnalyticsComparison::ComparisonRunner.new(run).call

    run.reload
    assert run.completed?
    assert_equal 6, run.total_cells
    assert_equal 5, run.matched_cells
    assert_equal 1, run.mismatched_cells
    assert_equal 1, run.differences.size
    assert_equal "Brand B", run.differences.first["row"]
    assert_equal "Quarter 2 2026", run.differences.first["column"]
    assert_equal 1.5, run.differences.first["difference"]
    assert_equal "Differences found", run.progress_message
    assert run.file_path.present?, "the result workbook should exist"
  end

  test "a run that is already finished is left alone" do
    run = run_with(staging_value: "$6.00", production_value: "$6.00")
    run.update!(status: :failed)

    CostAnalyticsComparison::ComparisonRunner.new(run).call

    assert run.reload.failed?
    assert_nil run.result_file
  end
end
