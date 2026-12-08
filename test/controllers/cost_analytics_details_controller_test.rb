# frozen_string_literal: true

require "test_helper"
require "sidekiq/testing"

class CostAnalyticsDetailsControllerTest < ActionDispatch::IntegrationTest
  setup do
    Sidekiq::Testing.fake!
    Sidekiq::Job.clear_all
    @previous_password = ENV["FAT_TEAM_147_PASSWORD"]
    ENV["FAT_TEAM_147_PASSWORD"] = "controller-test-password"
    @user = User.create!(email: "cad-ui-#{SecureRandom.hex(4)}@example.com", password: "password")
    post login_path, params: { email: @user.email, password: "password" }
  end

  teardown do
    Sidekiq::Job.clear_all
    Sidekiq::Testing.disable!
    ENV["FAT_TEAM_147_PASSWORD"] = @previous_password
  end

  test "guests are sent to login" do
    delete logout_path
    get cost_analytics_details_path
    assert_redirected_to login_path
  end

  test "starting queues one job for the chosen environment" do
    assert_difference -> { CostAnalyticsDetailRun.count }, 1 do
      post cost_analytics_details_path, params: { team_id: "147", environment: "production" }
    end

    run = CostAnalyticsDetailRun.order(:id).last
    assert_redirected_to cost_analytics_details_path(run_id: run.id)
    assert_equal @user, run.user
    assert_equal "production", run.environment
    assert run.pending?
    assert_equal [ [ run.id ] ], CostAnalyticsDetailJob.jobs.map { |job| job["args"] }
  end

  test "index shows the start form and the watched run" do
    run = @user.cost_analytics_detail_runs.create!(team_id: "147", environment: "staging", status: :running, progress_message: "Cost Analytics 1/5: Filgrastim")

    get cost_analytics_details_path(run_id: run.id)

    assert_response :success
    assert_select "button", text: /Start/
    assert_select "#cad-live", count: 1
    assert_select "td", text: "staging"
  end

  test "unknown teams and environments are rejected" do
    assert_no_difference -> { CostAnalyticsDetailRun.count } do
      post cost_analytics_details_path, params: { team_id: "298", environment: "staging" }
    end
    assert_match "Choose a team", flash[:alert]

    assert_no_difference -> { CostAnalyticsDetailRun.count } do
      post cost_analytics_details_path, params: { team_id: "147", environment: "local" }
    end
    assert_match "Choose Staging or Production", flash[:alert]
  end

  test "show returns status json for the owner" do
    run = @user.cost_analytics_detail_runs.create!(team_id: "147", environment: "staging", status: :running, progress_message: "Cost Analytics 2/10: Filgrastim")

    get cost_analytics_detail_path(run, format: :json)

    body = JSON.parse(response.body)
    assert_equal "running", body["status"]
    assert_equal "Cost Analytics 2/10: Filgrastim", body["progress_message"]
  end

  test "another user's run is not found" do
    other = User.create!(email: "cad-other-#{SecureRandom.hex(4)}@example.com", password: "password")
    foreign = other.cost_analytics_detail_runs.create!(team_id: "147", environment: "staging", status: :completed)

    get cost_analytics_detail_path(foreign)

    assert_response :not_found
  end

  test "a completed run shows every group and every table row" do
    details = [
      {
        "name" => "Filgrastim", "url" => "https://example.test/cost", "error" => nil,
        "tables" => [
          {
            "title" => "Quarterly - Total Units", "metric_key" => "total_units", "metric_label" => "Total Units Used",
            "header_rows" => [ [ "Brand", "Quarter 2 2026" ] ],
            "rows" => [ [ "Brand A", "1,000" ], [ "Grand Total", "1,000" ] ],
            "grand_total_row" => 1
          }
        ]
      }
    ]
    run = @user.cost_analytics_detail_runs.create!(
      team_id: "147", environment: "staging", status: :completed, baseline_quarter: "Quarter 2 2026",
      comparitor_quarter: "Quarter 3 2026", total_groups: 1, total_tables: 1, details: details
    )

    get cost_analytics_detail_path(run)

    assert_response :success
    assert_select "h2", text: "Filgrastim"
    assert_select "td", text: "Brand A"
    assert_select "tr.cad-grand td", text: "Grand Total"
    assert_select "button", text: /Validate against database/
  end

  test "validate queues a database check for a finished pull" do
    run = @user.cost_analytics_detail_runs.create!(
      team_id: "147", environment: "staging", status: :completed,
      baseline_quarter: "Quarter 2 2026", comparitor_quarter: "Quarter 3 2026"
    )

    assert_difference -> { CostAnalyticsDetailValidationJob.jobs.size }, 1 do
      post validate_cost_analytics_detail_path(run)
    end

    assert_redirected_to cost_analytics_detail_path(run)
    assert_equal "pending", run.reload.validation_status
  end

  test "an unfinished pull is not validated" do
    run = @user.cost_analytics_detail_runs.create!(team_id: "147", environment: "staging", status: :running)

    assert_no_difference -> { CostAnalyticsDetailValidationJob.jobs.size } do
      post validate_cost_analytics_detail_path(run)
    end

    assert_nil run.reload.validation_status
  end

  test "a finished validation colors pass and mismatch cells" do
    results = {
      "groups" => [
        {
          "name" => "Bevacizumab", "url" => "https://example.test", "error" => nil,
          "rows" => [
            {
              "name" => "MVASI", "grand_total" => false,
              "quarters" => [
                {
                  "label" => "Quarter 2 2026",
                  "metrics" => [
                    { "key" => "total_units", "label" => "Quarterly Total Units", "extracted" => "2,910.10", "database" => "2,910.10", "status" => "pass", "message" => nil },
                    { "key" => "drug_spend", "label" => "Quarterly Total Product Cost", "extracted" => "$40,000.00", "database" => "$40,537.69", "status" => "mismatch", "message" => "Difference -$537.69" }
                  ]
                }
              ]
            }
          ]
        }
      ]
    }
    run = @user.cost_analytics_detail_runs.create!(
      team_id: "147", environment: "staging", status: :completed, validation_status: "completed",
      validation_results: results, pass_count: 1, mismatch_count: 1, missing_count: 0,
      baseline_quarter: "Quarter 2 2026", comparitor_quarter: "Quarter 3 2026"
    )

    get cost_analytics_detail_path(run)

    assert_response :success
    assert_select "td.cad-status-pass", text: /Pass/
    assert_select "td.cad-status-mismatch", text: /Mismatch/
    assert_select "td", text: "$40,537.69"
  end
end
