# frozen_string_literal: true

require "test_helper"
require "sidekiq/testing"

class CostAnalyticsComparisonsControllerTest < ActionDispatch::IntegrationTest
  setup do
    Sidekiq::Testing.fake!
    Sidekiq::Job.clear_all
    @previous_password = ENV["FAT_TEAM_147_PASSWORD"]
    ENV["FAT_TEAM_147_PASSWORD"] = "controller-test-password"
    @user = User.create!(email: "cac-ui-#{SecureRandom.hex(4)}@example.com", password: "password")
    post login_path, params: { email: @user.email, password: "password" }
  end

  teardown do
    Sidekiq::Job.clear_all
    Sidekiq::Testing.disable!
    ENV["FAT_TEAM_147_PASSWORD"] = @previous_password
  end

  test "guests are sent to login" do
    delete logout_path
    get cost_analytics_comparisons_path
    assert_redirected_to login_path
  end

  test "starting queues one extraction for staging and one for production" do
    assert_difference -> { CostAnalyticsComparisonRun.count }, 1 do
      post cost_analytics_comparisons_path, params: { team_id: "147" }
    end

    run = CostAnalyticsComparisonRun.order(:id).last
    assert_redirected_to cost_analytics_comparisons_path(run_id: run.id)
    assert_equal @user, run.user
    assert run.pending?
    assert_equal [ [ run.id, "staging", nil ], [ run.id, "production", nil ] ],
                 CostAnalyticsComparisonExtractJob.jobs.map { |job| job["args"] }
  end

  test "unknown teams are rejected without creating a run" do
    assert_no_difference -> { CostAnalyticsComparisonRun.count } do
      post cost_analytics_comparisons_path, params: { team_id: "298" }
    end
    assert_match "Choose a team", flash[:alert]
    assert_empty CostAnalyticsComparisonExtractJob.jobs
  end

  test "a missing password is reported before anything is queued" do
    ENV["FAT_TEAM_147_PASSWORD"] = nil

    assert_no_difference -> { CostAnalyticsComparisonRun.count } do
      post cost_analytics_comparisons_path, params: { team_id: "147" }
    end
    assert_match "FAT password is not configured", flash[:alert]
  end

  test "index shows the start form and the watched run" do
    run = @user.cost_analytics_comparison_runs.create!(team_id: "147", status: :running, staging_status: "running", progress_message: "Staging Cost Analytics 1/5")

    get cost_analytics_comparisons_path(run_id: run.id)

    assert_response :success
    assert_select "button", text: /Start Comparison/
    assert_select "#cac-live", count: 1
  end

  test "show returns status json for the owner" do
    run = @user.cost_analytics_comparison_runs.create!(team_id: "147", status: :running, staging_status: "completed", production_status: "running", progress_message: "Production Cost Analytics 2/9")

    get cost_analytics_comparison_path(run, format: :json)

    body = JSON.parse(response.body)
    assert_equal "running", body["status"]
    assert_equal "completed", body["staging_status"]
    assert_equal "running", body["production_status"]
    assert_equal false, body["has_file"]
  end

  test "show renders differences for a completed comparison" do
    run = @user.cost_analytics_comparison_runs.create!(
      team_id: "147", status: :completed, total_cells: 4, matched_cells: 3, mismatched_cells: 1,
      summary: { "quarters_match" => true, "differences" => [
        { "group" => "Alpha", "table" => "drug_spend", "row" => "Brand A", "column" => "Quarter 2 2026",
          "staging" => "$1,100.00", "production" => "$1,250.00", "difference" => 150.0, "status" => "MISMATCH" }
      ] }
    )

    get cost_analytics_comparison_path(run)

    assert_response :success
    assert_select "td", text: "Brand A"
    assert_select "td", text: "$1,250.00"
  end

  test "download is unavailable until the workbook exists" do
    run = @user.cost_analytics_comparison_runs.create!(team_id: "147", status: :completed)

    get download_cost_analytics_comparison_path(run)

    assert_redirected_to cost_analytics_comparison_path(run)
  end

  test "another user's run is not found" do
    other = User.create!(email: "cac-other-#{SecureRandom.hex(4)}@example.com", password: "password")
    foreign = other.cost_analytics_comparison_runs.create!(team_id: "147", status: :completed)

    get cost_analytics_comparison_path(foreign)

    assert_response :not_found
  end
end
