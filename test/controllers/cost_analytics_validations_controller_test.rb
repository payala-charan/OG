# frozen_string_literal: true

require "test_helper"
require "sidekiq/testing"

class CostAnalyticsValidationsControllerTest < ActionDispatch::IntegrationTest
  setup do
    Sidekiq::Testing.fake!
    Sidekiq::Job.clear_all
    @previous_password = ENV["FAT_TEAM_147_PASSWORD"]
    ENV["FAT_TEAM_147_PASSWORD"] = "controller-test-password"
    @user = User.create!(email: "ca-ui-#{SecureRandom.hex(4)}@example.com", password: "password")
    post login_path, params: { email: @user.email, password: "password" }
  end

  teardown do
    Sidekiq::Job.clear_all
    Sidekiq::Testing.disable!
    ENV["FAT_TEAM_147_PASSWORD"] = @previous_password
  end

  test "guests are sent to login" do
    delete logout_path
    get cost_analytics_validations_path
    assert_redirected_to login_path
  end

  test "starting queues one job for the chosen environment" do
    assert_difference -> { CostAnalyticsValidationRun.count }, 1 do
      post cost_analytics_validations_path, params: { team_id: "147", environment: "staging" }
    end

    run = CostAnalyticsValidationRun.order(:id).last
    assert_redirected_to cost_analytics_validations_path(run_id: run.id)
    assert_equal @user, run.user
    assert_equal "staging", run.environment
    assert run.pending?
    assert_equal [ [ run.id ] ], CostAnalyticsValidationJob.jobs.map { |job| job["args"] }
  end

  test "unknown teams and environments are rejected" do
    assert_no_difference -> { CostAnalyticsValidationRun.count } do
      post cost_analytics_validations_path, params: { team_id: "298", environment: "staging" }
    end
    assert_match "Choose a team", flash[:alert]

    assert_no_difference -> { CostAnalyticsValidationRun.count } do
      post cost_analytics_validations_path, params: { team_id: "147", environment: "local" }
    end
    assert_match "Choose Staging or Production", flash[:alert]
  end

  test "downloads only files that belong to the user's run" do
    dir = Dir.mktmpdir("cost-analytics-download")
    previous = ENV["COST_ANALYTICS_VALIDATIONS_DIR"]
    ENV["COST_ANALYTICS_VALIDATIONS_DIR"] = dir
    File.write(File.join(dir, "result.xlsx"), "xlsx")
    run = @user.cost_analytics_validation_runs.create!(team_id: "147", environment: "staging", status: :completed, result_file: "result.xlsx")

    get download_cost_analytics_validation_path(run, kind: "result")
    assert_response :success
    assert_match "attachment", response.headers["Content-Disposition"]

    get download_cost_analytics_validation_path(run, kind: "margin")
    assert_redirected_to cost_analytics_validation_path(run)

    other = User.create!(email: "ca-other-#{SecureRandom.hex(4)}@example.com", password: "password")
    foreign = other.cost_analytics_validation_runs.create!(team_id: "147", environment: "production", status: :completed, result_file: "result.xlsx")
    get download_cost_analytics_validation_path(foreign, kind: "result")
    assert_response :not_found
  ensure
    ENV["COST_ANALYTICS_VALIDATIONS_DIR"] = previous
    FileUtils.rm_rf(dir) if dir
  end

  test "show returns status json" do
    run = @user.cost_analytics_validation_runs.create!(team_id: "147", environment: "production", status: :running, progress_message: "Cost Analytics 2/10: Filgrastim")
    get cost_analytics_validation_path(run, format: :json)
    body = JSON.parse(response.body)
    assert_equal "running", body["status"]
    assert_equal "production", body["environment"]
    assert_equal "Cost Analytics 2/10: Filgrastim", body["progress_message"]
    assert_equal({ "margin" => false, "cost" => false, "result" => false }, body["files"])
  end
end
