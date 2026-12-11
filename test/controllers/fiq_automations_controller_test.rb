# frozen_string_literal: true

require "test_helper"
require "sidekiq/testing"

class FiqAutomationsControllerTest < ActionDispatch::IntegrationTest
  setup do
    Sidekiq::Testing.fake!
    Sidekiq::Job.clear_all
    @previous = { "FAT_TEAM_147_PASSWORD" => ENV["FAT_TEAM_147_PASSWORD"], "FAT_LOCAL_URL" => ENV["FAT_LOCAL_URL"] }
    ENV["FAT_TEAM_147_PASSWORD"] = "controller-test-password"
    ENV["FAT_LOCAL_URL"] = "http://localhost:3000"
    @user = User.create!(email: "fiq-ui-#{SecureRandom.hex(4)}@example.com", password: "password")
    post login_path, params: { email: @user.email, password: "password" }
  end

  teardown do
    Sidekiq::Job.clear_all
    Sidekiq::Testing.disable!
    @previous.each { |key, value| ENV[key] = value }
  end

  test "guests are sent to login" do
    delete logout_path
    get fiq_automations_path
    assert_redirected_to login_path
  end

  test "starting stores the parameters and queues one job" do
    assert_difference -> { FiqAutomationRun.count }, 1 do
      post fiq_automations_path, params: {
        team_id: "147", groups: "Pegfilgrastim, Filgrastim", quarter: "Quarter 3 2026", seed: "7",
        max_combinations: "50", strategies: [ "", "highest_margin", "low_cost" ]
      }
    end

    run = FiqAutomationRun.order(:id).last
    assert_redirected_to fiq_automations_path(run_id: run.id)
    assert_equal @user, run.user
    assert_equal [ "Pegfilgrastim", "Filgrastim" ], run.groups
    assert_equal "Quarter 3 2026", run.quarter
    assert_equal [ "highest_margin", "low_cost" ], run.strategies
    assert_equal 7, run.seed
    assert_equal 50, run.max_combinations
    assert_equal "http://localhost:3000", run.base_url
    assert run.pending?
    refute run.dry_run
    assert_equal [ [ run.id ] ], FiqAutomationJob.jobs.map { |job| job["args"] }
  end

  test "the defaults are Pegfilgrastim, all three strategies, 300 and a stored seed" do
    post fiq_automations_path, params: { team_id: "147", quarter: "Quarter 3 2026" }

    run = FiqAutomationRun.order(:id).last
    assert_equal [ "Pegfilgrastim" ], run.groups
    assert_equal %w[highest_margin percent_margin low_cost], run.strategies
    assert_equal 300, run.max_combinations
    assert_equal 1, run.seed
  end

  test "a staging address is refused and no run is created" do
    ENV["FAT_LOCAL_URL"] = "https://stg-savings.inpharmd.ai"

    assert_no_difference -> { FiqAutomationRun.count } do
      post fiq_automations_path, params: { team_id: "147", quarter: "Quarter 3 2026" }
    end

    assert_redirected_to fiq_automations_path
    assert_match "never runs against staging or production", flash[:alert]
    assert_empty FiqAutomationJob.jobs
  end

  test "a second run is refused while one is in progress" do
    @user.fiq_automation_runs.create!(team_id: "147", base_url: "http://localhost:3000", groups: [ "Pegfilgrastim" ], quarter: "Quarter 3 2026",
                                      strategies: [ "low_cost" ], seed: 1, status: :running)

    assert_no_difference -> { FiqAutomationRun.count } do
      post fiq_automations_path, params: { team_id: "147", quarter: "Quarter 3 2026" }
    end

    assert_match "already in progress", flash[:alert]
    assert_empty FiqAutomationJob.jobs
  end

  test "the database allows only one run in progress even if the check is skipped" do
    attrs = { team_id: "147", base_url: "http://localhost:3000", groups: [ "Pegfilgrastim" ], quarter: "Quarter 3 2026", strategies: [ "low_cost" ], seed: 1 }
    @user.fiq_automation_runs.create!(attrs.merge(status: :pending))

    assert_raises(ActiveRecord::RecordNotUnique) { @user.fiq_automation_runs.create!(attrs.merge(status: :running)) }
    assert_nothing_raised { @user.fiq_automation_runs.create!(attrs.merge(status: :completed)) }
  end

  test "missing password, unknown team and bad quarter or seed are rejected" do
    ENV["FAT_TEAM_147_PASSWORD"] = ""
    post fiq_automations_path, params: { team_id: "147", quarter: "Quarter 3 2026" }
    assert_match "password is not configured", flash[:alert]

    ENV["FAT_TEAM_147_PASSWORD"] = "x"
    post fiq_automations_path, params: { team_id: "999", quarter: "Quarter 3 2026" }
    assert_match "Choose the credentials", flash[:alert]

    post fiq_automations_path, params: { team_id: "147", quarter: "" }
    assert_match "Quarter", flash[:alert]

    post fiq_automations_path, params: { team_id: "147", quarter: "Quarter 3 2026", seed: "abc" }
    assert_match "Seed", flash[:alert]

    post fiq_automations_path, params: { team_id: "147", quarter: "Quarter 3 2026", strategies: [ "" ] }
    assert_match "conversion criterion", flash[:alert]

    assert_equal 0, FiqAutomationRun.count
  end

  test "the password is never stored" do
    post fiq_automations_path, params: { team_id: "147", quarter: "Quarter 3 2026" }

    run = FiqAutomationRun.order(:id).last
    refute_includes run.attributes.values.map(&:to_s).join, "controller-test-password"
  end

  test "stop on a running run asks it to stop after the current combination" do
    run = create_run(status: :running)

    post stop_fiq_automation_path(run)

    assert_redirected_to fiq_automation_path(run)
    assert run.reload.stop_requested?
  end

  test "stop on a queued run cancels it" do
    run = create_run(status: :pending)

    post stop_fiq_automation_path(run)

    assert run.reload.stopped?
  end

  test "resume queues a stopped run that still has pending combinations" do
    run = create_run(status: :stopped)
    run.combinations.create!(seq: 1, group: "Pegfilgrastim", quarter: "Quarter 3 2026", strategy: "low_cost", tier: "baseline")

    assert_difference -> { FiqAutomationJob.jobs.size }, 1 do
      post resume_fiq_automation_path(run)
    end

    assert run.reload.pending?
    refute run.stop_requested?
  end

  test "resume is refused when nothing is pending or another run is in progress" do
    run = create_run(status: :stopped)

    assert_no_difference -> { FiqAutomationJob.jobs.size } do
      post resume_fiq_automation_path(run)
    end
    assert_match "Only a stopped or failed run", flash[:alert]

    run.combinations.create!(seq: 1, group: "Pegfilgrastim", quarter: "Quarter 3 2026", strategy: "low_cost", tier: "baseline")
    create_run(status: :running)
    assert_no_difference -> { FiqAutomationJob.jobs.size } do
      post resume_fiq_automation_path(run)
    end
    assert_match "already in progress", flash[:alert]
  end

  test "the results table shows each combination and filters by status and strategy" do
    run = create_run(status: :completed)
    add_combination(run, 1, strategy: "low_cost", tier: "baseline", status: "saved", fiq_version_name: "OZ-1-1-lc", fiq_history_id: "55", row_count: 4,
                          totals_live: totals("10.0"), totals_saved: totals("10.0"))
    add_combination(run, 2, strategy: "low_cost", tier: "one_value", status: "totals_mismatch", fiq_version_name: "OZ-1-2-lc", fiq_history_id: "56",
                          filters: { "hospitals" => [ "North" ] }, filter_count: 1, totals_live: totals("10.0"), totals_saved: totals("11.0"), error_message: "Totals differ")
    add_combination(run, 3, strategy: "highest_margin", tier: "one_value", status: "skipped_empty", filters: { "payors" => [ "Aetna" ] }, filter_count: 1)
    run.refresh_status_counts!

    get fiq_automation_path(run)
    assert_response :success
    assert_select "table.fa-table > tbody > tr", 3
    assert_select "td", text: "OZ-1-1-lc"
    assert_select "td", text: "56"
    assert_select "span.fa-status-totals_mismatch"
    assert_select "td", text: /Totals differ/
    assert_select "summary.fa-diff", text: /differ/

    get fiq_automation_path(run, status: "skipped_empty")
    assert_select "table.fa-table > tbody > tr", 1
    assert_select "td", text: /Payors:\s*Aetna/

    get fiq_automation_path(run, strategy: "low_cost")
    assert_select "table.fa-table > tbody > tr", 2

    get fiq_automation_path(run, status: "saved", strategy: "highest_margin")
    assert_select "table.fa-table > tbody > tr", 0
  end

  test "the run page tells which versions were created in FIQ" do
    run = create_run(status: :completed)
    add_combination(run, 1, strategy: "low_cost", tier: "baseline", status: "saved", fiq_version_name: "OZ-1-1-lc", fiq_history_id: "55")
    run.refresh_status_counts!

    get fiq_automation_path(run)

    assert_select ".ca-alert.warn", text: /1 versions were created in FIQ/
  end

  test "a scenario run's page shows its pairwise and focused tiers, the filter values used and each scenario's checks" do
    run = create_run(status: :completed)
    run.update!(mode: "scenarios", tier_counts: { "Pegfilgrastim" => {
      "tiers" => { "pairwise" => { "planned" => 21, "generated" => 21, "cut" => 0 }, "focused" => { "planned" => 6, "generated" => 6, "cut" => 0 } },
      "catalog" => { "hospitals" => 2, "departments" => 1, "payors" => 3, "products" => 2 }, "per_strategy" => 27,
      "anchor" => { "hospitals" => "North Hospital", "departments" => "Oncology", "payors" => "Aetna", "products" => "Alpha" }
    } })
    add_combination(run, 1, strategy: "low_cost", tier: "focused", status: "version_mismatch", scenario: { "name" => "F edit under filter then clear" },
                            checks: { "version_vs_live" => { "passed" => false, "compared" => 64, "diffs" => 1, "warnings" => 0 } },
                            diffs: [ { "check" => "version_vs_live", "row" => "76434", "field" => "percent", "expected" => "live \"40\"", "actual" => "version \"100\"" } ])
    run.refresh_status_counts!

    get fiq_automation_path(run)

    assert_response :success
    assert_select ".fa-tiers td", text: "Pairwise"
    assert_select ".fa-tiers td", text: "Focused"
    assert_match "North Hospital", response.body
    assert_match "F edit under filter then clear", response.body
    assert_match "version_vs_live: fail", response.body
  end

  test "export gives csv and xlsx with the same filters as the table" do
    run = create_run(status: :completed)
    add_combination(run, 1, strategy: "low_cost", tier: "baseline", status: "saved", fiq_version_name: "OZ-1-1-lc", fiq_history_id: "55", row_count: 4,
                          totals_live: totals("10.5"), totals_saved: totals("10.5"))
    add_combination(run, 2, strategy: "low_cost", tier: "one_value", status: "skipped_empty")

    get export_fiq_automation_path(run, format: :csv)
    assert_response :success
    assert_equal "text/csv", response.media_type
    lines = CSV.parse(response.body)
    assert_equal FiqAutomation::ResultsExport::HEADERS, lines.first
    assert_equal 3, lines.size
    assert_equal [ "1", "Pegfilgrastim", "Quarter 3 2026", "low_cost", "baseline" ], lines[1].first(5)
    assert_includes lines[1], "OZ-1-1-lc"
    assert_includes lines[1], "10.5"

    get export_fiq_automation_path(run, format: :csv, status: "skipped_empty")
    assert_equal 2, CSV.parse(response.body).size

    get export_fiq_automation_path(run, format: :xlsx)
    assert_response :success
    assert_equal FiqAutomationsController::XLSX, response.media_type
    assert response.body.start_with?("PK"), "an xlsx file is a zip"
  end

  test "status json is available to the owner only" do
    run = create_run(status: :running)

    get fiq_automation_path(run, format: :json)
    assert_equal "running", JSON.parse(response.body)["status"]

    other = User.create!(email: "fiq-other-#{SecureRandom.hex(4)}@example.com", password: "password")
    foreign = other.fiq_automation_runs.create!(team_id: "147", base_url: "http://localhost:3000", groups: [ "Pegfilgrastim" ], quarter: "Quarter 3 2026",
                                                strategies: [ "low_cost" ], seed: 1, status: :completed)
    get fiq_automation_path(foreign)
    assert_response :not_found
  end

  test "screenshots are only served from the automation folder" do
    run = create_run(status: :completed)
    dir = Rails.root.join("storage", "fiq_automation", "test_run_#{run.id}")
    FileUtils.mkdir_p(dir)
    File.binwrite(dir.join("one.png"), "png-bytes")
    inside = add_combination(run, 1, strategy: "low_cost", tier: "baseline", status: "error", screenshot_path: "storage/fiq_automation/test_run_#{run.id}/one.png")
    outside = add_combination(run, 2, strategy: "low_cost", tier: "one_value", status: "error", screenshot_path: "config/database.yml")

    get screenshot_fiq_automation_path(run, combination_id: inside.id)
    assert_response :success
    assert_equal "png-bytes", response.body

    get screenshot_fiq_automation_path(run, combination_id: outside.id)
    assert_response :not_found
  ensure
    FileUtils.rm_rf(dir) if dir
  end

  test "the index shows the form with the defaults and the recent runs" do
    create_run(status: :completed)

    get fiq_automations_path

    assert_response :success
    assert_select "select#team_id"
    assert_select "input#groups[value=?]", "Pegfilgrastim"
    assert_select "input#seed[value=?]", "1"
    assert_select "input#max_combinations[value=?]", "300"
    assert_select "input[type=checkbox][name='strategies[]']", 3
    assert_select "button", text: /Start/
    assert_select "table.ca-table td", text: "Quarter 3 2026"
  end

  private

  def create_run(status:)
    @user.fiq_automation_runs.create!(
      team_id: "147", base_url: "http://localhost:3000", groups: [ "Pegfilgrastim" ], quarter: "Quarter 3 2026",
      strategies: [ "low_cost" ], seed: 1, status: status
    )
  end

  def add_combination(run, seq, **attrs)
    run.combinations.create!({ seq: seq, group: "Pegfilgrastim", quarter: "Quarter 3 2026" }.merge(attrs))
  end

  def totals(units)
    FiqAutomationCombination::COMPARED_TOTALS.index_with { units }.merge("visible_rows" => 4, "records_total" => 4)
  end
end
