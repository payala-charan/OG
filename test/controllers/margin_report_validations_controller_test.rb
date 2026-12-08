# frozen_string_literal: true

require "test_helper"
require "sidekiq/testing"

class MarginReportValidationsControllerTest < ActionDispatch::IntegrationTest
  setup do
    Sidekiq::Testing.fake!
    Sidekiq::Job.clear_all
    @previous_password = ENV["FAT_TEAM_147_PASSWORD"]
    ENV["FAT_TEAM_147_PASSWORD"] = "controller-test-password"
    @user = User.create!(email: "mr-ui-#{SecureRandom.hex(4)}@example.com", password: "password")
    post login_path, params: { email: @user.email, password: "password" }
  end

  teardown do
    Sidekiq::Job.clear_all
    Sidekiq::Testing.disable!
    ENV["FAT_TEAM_147_PASSWORD"] = @previous_password
  end

  test "guests are sent to login" do
    delete logout_path
    get margin_report_validations_path
    assert_redirected_to login_path
  end

  test "starting with only a team queues staging and production extracts" do
    assert_difference -> { MarginReportValidationRun.count }, 1 do
      post margin_report_validations_path, params: { team_id: "147" }
    end

    run = MarginReportValidationRun.order(:id).last
    assert_redirected_to margin_report_validations_path(run_id: run.id)
    assert_equal @user, run.user
    assert run.pending?
    assert_equal [ [ run.id, "staging", nil ], [ run.id, "production", nil ] ], MarginReportExtractJob.jobs.map { |job| job["args"] }
  end

  test "unknown teams are rejected" do
    assert_no_difference -> { MarginReportValidationRun.count } do
      post margin_report_validations_path, params: { team_id: "298" }
    end
    assert_match "Choose a team", flash[:alert]
  end

  test "downloads only files that belong to the user's run" do
    dir = Dir.mktmpdir("margin-report-download")
    previous = ENV["MARGIN_REPORT_VALIDATIONS_DIR"]
    ENV["MARGIN_REPORT_VALIDATIONS_DIR"] = dir
    File.write(File.join(dir, "result.xlsx"), "xlsx")
    run = @user.margin_report_validation_runs.create!(team_id: "147", status: :completed, result_file: "result.xlsx")

    get download_margin_report_validation_path(run, kind: "result")
    assert_response :success
    assert_match "attachment", response.headers["Content-Disposition"]

    get download_margin_report_validation_path(run, kind: "staging")
    assert_redirected_to margin_report_validation_path(run)

    other = User.create!(email: "mr-other-#{SecureRandom.hex(4)}@example.com", password: "password")
    foreign = other.margin_report_validation_runs.create!(team_id: "147", status: :completed, result_file: "result.xlsx")
    get download_margin_report_validation_path(foreign, kind: "result")
    assert_response :not_found
  ensure
    ENV["MARGIN_REPORT_VALIDATIONS_DIR"] = previous
    FileUtils.rm_rf(dir) if dir
  end

  test "show returns status json" do
    run = @user.margin_report_validation_runs.create!(team_id: "147", status: :running, staging_status: "completed")
    get margin_report_validation_path(run, format: :json)
    body = JSON.parse(response.body)
    assert_equal "running", body["status"]
    assert_equal "completed", body["staging_status"]
    assert_equal({ "staging" => false, "production" => false, "result" => false }, body["files"])
  end
end
