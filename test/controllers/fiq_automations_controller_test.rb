# frozen_string_literal: true

require "test_helper"
require "sidekiq/testing"
require "minitest/mock"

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
    refute run.cleanup_versions, "saved versions are kept in FIQ unless asked"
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

  test "a scenario run's page says what failed, in which scenarios, with the values and the steps to reproduce" do
    run = scenario_run
    diff = { "check" => "version_vs_live", "row" => "3", "id" => "76434", "label" => "Aetna · Alpha → Beta", "field" => "percent", "expected" => "live \"40\"", "actual" => "version \"100\"" }
    [ 1, 2 ].each do |seq|
      add_combination(run, seq, strategy: "low_cost", tier: "focused", status: "version_mismatch",
                                scenario: { "name" => "F edit under filter then clear", "focus" => "edit_under_filter_then_clear", "edit_percent" => 40 },
                                filters: { "payors" => [ "Aetna" ] },
                                checks: { "live_export" => { "passed" => true }, "version_vs_live" => { "passed" => false, "compared" => 64, "diffs" => 1 } },
                                diffs: [ diff ])
    end
    add_combination(run, 3, strategy: "low_cost", tier: "pairwise", status: "passed", scenario: { "name" => "P", "bulk" => "none", "edit" => "none" },
                            checks: { "live_export" => { "passed" => true } })
    run.refresh_status_counts!

    get fiq_automation_path(run)

    assert_response :success
    assert_select ".sd-verdict-fail", text: /2 of 3 scenarios did not pass, from 1 distinct problem/
    assert_select ".sd-finding", 1
    assert_select ".sd-finding h3", text: /Saved version vs live screen: Conv. % differ on Aetna · Alpha → Beta/
    assert_select ".sd-finding a.sd-chip", 2
    assert_select ".sd-finding .sd-diff td.fa-diff", text: "100"
    assert_select ".sd-finding th", text: "Saved version"
    assert_select ".sd-finding ol.sd-steps li", text: /Edit a row|set Conv. % to 40%/
    assert_select ".sd-finding ol.sd-steps li", text: /Clear the filters/
    assert_select ".sd-matrix td.sd-fail-cell", text: "2"
    assert_select "#scenario-3 .sd-ok"
    assert_select "#scenario-1 .sd-x"
    assert_select "#ai-review form button", text: "Run AI review"
  end

  test "a run over several drug groups shows a card per group and marks each scenario for the filters" do
    run = scenario_run
    run.update!(groups: [ "Pegfilgrastim", "Filgrastim" ])
    add_combination(run, 1, strategy: "low_cost", tier: "pairwise", status: "passed", scenario: { "bulk" => "none", "edit" => "none" }, checks: {})
    add_combination(run, 2, group: "Filgrastim", strategy: "low_cost", tier: "pairwise", status: "pending", scenario: { "bulk" => "none", "edit" => "none" })
    run.refresh_status_counts!

    get fiq_automation_path(run)

    assert_select ".sd-group-pass[data-pick-group='Pegfilgrastim']", text: /All passed/
    assert_select ".sd-group-wait[data-pick-group='Filgrastim']", text: /Not run yet/
    assert_select "tr#scenario-1[data-result='passed'][data-group='Pegfilgrastim']"
    assert_select "tr#scenario-2[data-result='pending'][data-group='Filgrastim']"
    assert_select "#sd-f-group option[value='Filgrastim']"
    assert_select ".sd-legend", text: /1 of 2 scenarios done/
  end

  test "the run page shows a finished AI review next to its problem" do
    run = scenario_run
    add_combination(run, 1, strategy: "low_cost", tier: "pairwise", status: "export_mismatch", scenario: { "name" => "P", "bulk" => "none", "edit" => "none" },
                            checks: { "live_export" => { "passed" => false } },
                            diffs: [ { "check" => "live_export", "row" => "TOTAL", "field" => "total_margin", "expected" => "screen \"$10\"", "actual" => "export \"$12\"" } ])
    run.refresh_status_counts!
    key = FiqAutomation::ScenarioExplainer.new(run).findings.first.key
    run.update_columns(ai_review: { "status" => "done", "model" => "gpt-test", "generated_at" => Time.current.iso8601, "overview" => "One export total is off.",
                                    "findings" => [ { "key" => key, "summary" => "The export margin total is $2 higher.", "confidence" => "medium",
                                                      "reproduce_steps" => [ "Open the screen", "Export Roll up" ] } ] })

    get fiq_automation_path(run)

    assert_select ".sd-ai-overview", text: "One export total is off."
    assert_select ".sd-finding .sd-ai p", text: "The export margin total is $2 higher."
    assert_select ".sd-finding ol.sd-steps li", text: "Export Roll up"
    assert_select "#ai-review form button", text: "Run AI review again"
  end

  test "review queues the AI review of a finished scenario run, and refuses other runs" do
    run = scenario_run
    post review_fiq_automation_path(run)
    assert_redirected_to fiq_automation_path(run, anchor: "ai-review")
    assert_equal "queued", run.reload.ai_review["status"]
    assert_equal [ [ run.id ] ], FiqAutomationReviewJob.jobs.map { |job| job["args"] }

    plain = create_run(status: :completed)
    post review_fiq_automation_path(plain)
    assert_equal 1, FiqAutomationReviewJob.jobs.size
    assert_equal({}, plain.reload.ai_review)
  end

  test "groups lists the team's FIQ drug groups as json" do
    result = FiqAutomation::GroupCatalog::Result.new(groups: [ "Bevacizumab", "Pegfilgrastim" ], error: nil)
    FiqAutomation::GroupCatalog.stub(:for_team, ->(team_id) { team_id == "198" ? result : flunk("wrong team #{team_id}") }) do
      get groups_fiq_automations_path(team_id: "198", format: :json)
    end
    assert_equal({ "groups" => [ "Bevacizumab", "Pegfilgrastim" ], "error" => nil }, JSON.parse(response.body))
  end

  test "ticked groups and typed groups are both started" do
    post fiq_automations_path, params: { team_id: "147", quarter: "Quarter 3 2026", groups: [ "Filgrastim", "Pegfilgrastim" ], other_groups: "Rituximab, Filgrastim" }
    assert_equal [ "Filgrastim", "Pegfilgrastim", "Rituximab" ], FiqAutomationRun.order(:id).last.groups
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

    lists = { "147" => [ "Filgrastim", "Pegfilgrastim" ], "198" => [ "Bevacizumab", "Pegfilgrastim", "Rituximab" ] }
    FiqAutomation::GroupCatalog.stub(:for_team, ->(team_id) { FiqAutomation::GroupCatalog::Result.new(groups: lists.fetch(team_id.to_s, []), error: nil) }) do
      get fiq_automations_path
    end

    assert_response :success
    assert_select "select#team_id"
    assert_select ".fa-group-list[data-team='147'] input[name='groups[]']", 2
    assert_select ".fa-group-list[data-team='147'] input[name='groups[]'][value='Pegfilgrastim'][checked]"
    assert_select ".fa-group-list[data-team='198'][hidden] input[name='groups[]'][disabled]", 3
    assert_select "input#other_groups"
    assert_select "input[type=radio][name=mode][value=scenarios][checked]"
    assert_select "table.db-runs td", text: /Filter combinations/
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

  def scenario_run
    run = create_run(status: :completed)
    run.update!(mode: "scenarios")
    run
  end

  def add_combination(run, seq, **attrs)
    run.combinations.create!({ seq: seq, group: "Pegfilgrastim", quarter: "Quarter 3 2026" }.merge(attrs))
  end

  def totals(units)
    FiqAutomationCombination::COMPARED_TOTALS.index_with { units }.merge("visible_rows" => 4, "records_total" => 4)
  end
end
