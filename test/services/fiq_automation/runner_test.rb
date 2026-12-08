# frozen_string_literal: true

require "test_helper"
require "minitest/mock"

class FiqAutomation::RunnerTest < ActiveSupport::TestCase
  class FakeBrowser
    attr_reader :started, :quit_count

    def initialize
      @started = 0
      @quit_count = 0
    end

    def start
      @started += 1
      :driver
    end

    def quit = @quit_count += 1
  end

  class FakeLogin
    def login = nil
  end

  # Stands in for UtilizationScreen. What each combination shows is set in
  # `scenarios`, keyed by [tier, values joined with ","].
  class FakeScreen
    CATALOG = { "hospitals" => [ "A", "B" ], "departments" => [ "X" ], "payors" => [], "products" => [] }.freeze

    attr_reader :saves, :opened, :strategies

    def initialize(scenarios: {}, on_save: nil, open_error: nil)
      @scenarios = scenarios
      @on_save = on_save
      @open_error = open_error
      @saves = []
      @opened = []
      @strategies = []
      @mode = :live
    end

    def open_live(group:, quarter_id: nil)
      raise @open_error if @open_error

      @opened << [ group, quarter_id ]
      @group = group
      @quarter_id = quarter_id
      @filters = FiqAutomation::FILTER_KEYS.index_with { [] }
      @tier = nil
      @strategy = nil
      @mode = :live
    end

    def quarter_options
      [ { "name" => "Quarter 2 2026", "id" => "11", "active" => @quarter_id == "11" },
        { "name" => "Quarter 3 2026", "id" => "12", "active" => @quarter_id.nil? || @quarter_id == "12" } ]
    end

    def catalog = CATALOG

    def choose_strategy(strategy)
      @strategy = strategy
      @strategies << strategy
    end

    def apply_filters(filters, tier:)
      @filters = filters
      @tier = tier
    end

    def state
      shown = scenario[:tamper] ? @filters.merge("departments" => [ "SOMETHING ELSE" ]) : @filters
      {
        "url" => shown, "checked" => shown, "save_form" => shown,
        "strategy" => { "url" => @strategy, "form" => @strategy, "save_form" => @strategy },
        "group" => @group, "quarter" => @quarter_id, "version_name" => nil, "has_save_button" => true
      }
    end

    def totals
      rows = scenario.fetch(:rows, 3)
      units = @mode == :saved ? scenario.fetch(:saved_units, scenario.fetch(:units, 100)) : scenario.fetch(:units, 100)
      money = ->(value) { rows.zero? ? nil : "#{value}.0" }
      {
        "total_units" => money.call(units), "blended_conversion_cost_diff" => money.call(units / 2),
        "blended_conversion_margin_diff" => money.call(units / 4), "total_purchase_cost" => money.call(units * 3),
        "total_margin" => money.call(units), "visible_rows" => rows, "records_total" => rows, "raw" => {}
      }
    end

    def save_version(name:, version_name:)
      @on_save&.call(@saves.size + 1)
      @saves << { name: name, version_name: version_name, strategy: @strategy, filters: @filters, tier: @tier }
      return { "url" => "http://localhost:3000/utilization_reports", "flash" => "#{version_name} already exists. Please choose another version name.", "history_id" => nil, "version_name" => nil } if scenario[:duplicate]

      { "url" => "http://localhost:3000/utilization_reports?history_id=#{900 + @saves.size}", "flash" => "Saved Version Successfully",
        "history_id" => (900 + @saves.size).to_s, "version_name" => version_name }
    end

    def open_saved(**_args)
      @mode = :saved
      "http://localhost:3000/utilization_reports?version_name=x"
    end

    def current_url = "http://localhost:3000/utilization_reports"
    def screenshot_png = nil

    private

    def scenario
      @scenarios.fetch([ @tier || "baseline", @filters.values.flatten.join(",") ], {})
    end
  end

  setup do
    @previous_url = ENV["FAT_LOCAL_URL"]
    ENV["FAT_LOCAL_URL"] = "http://localhost:3000"
    @browser = FakeBrowser.new
  end

  teardown do
    ENV["FAT_LOCAL_URL"] = @previous_url
  end

  test "a dry run lists every combination and saves nothing" do
    screen = FakeScreen.new
    run = create_run(dry_run: true, strategies: %w[highest_margin low_cost])

    call(run, screen)

    run.reload
    assert run.completed?
    assert_match "Nothing was saved", run.progress_message
    assert_empty screen.saves
    assert_equal({ "pending" => 14 }, run.status_counts)
    assert_equal({ "Pegfilgrastim" => "12" }, run.quarter_ids)
    assert_equal 7, run.tier_counts.dig("Pegfilgrastim", "per_strategy")
    assert_equal({ "planned" => 3, "generated" => 0, "cut" => 3 }, run.tier_counts.dig("Pegfilgrastim", "tiers", "two_filters"))
    assert_equal({ "hospitals" => 2, "departments" => 1, "payors" => 0, "products" => 0 }, run.tier_counts.dig("Pegfilgrastim", "catalog"))
    assert_equal 1, @browser.quit_count
  end

  test "combinations are listed before saving, strategy outer and filters inner" do
    screen = FakeScreen.new
    run = create_run(strategies: %w[highest_margin percent_margin], max_combinations: 3)

    call(run, screen)

    rows = run.combinations.order(:seq).pluck(:seq, :strategy, :tier)
    assert_equal [ [ 1, "highest_margin", "baseline" ], [ 2, "highest_margin", "one_value" ], [ 3, "highest_margin", "one_value" ],
                   [ 4, "percent_margin", "baseline" ], [ 5, "percent_margin", "one_value" ], [ 6, "percent_margin", "one_value" ] ], rows
    assert_equal %w[highest_margin highest_margin highest_margin percent_margin percent_margin percent_margin], screen.strategies
  end

  test "each outcome gets its own status and nothing is saved when it must not be" do
    screen = FakeScreen.new(scenarios: {
      [ "one_value", "A" ] => { saved_units: 101 },
      [ "one_value", "B" ] => { rows: 0 },
      [ "one_value", "X" ] => { tamper: true },
      [ "two_values", "A,B" ] => { duplicate: true },
      [ "select_all", "X" ] => { units: 90 }
    })
    run = create_run

    call(run, screen)

    by_seq = run.reload.combinations.index_by(&:seq)
    assert run.completed?
    assert_equal %w[saved totals_mismatch skipped_empty filter_mismatch duplicate_name saved totals_mismatch], by_seq.values_at(1, 2, 3, 4, 5, 6, 7).map(&:status)

    assert_equal "OZ-#{run.id}-1-hm", by_seq[1].fiq_version_name
    assert_equal "901", by_seq[1].fiq_history_id
    assert_equal "Saved Version Successfully", by_seq[1].flash_message
    assert_equal by_seq[1].totals_live.slice("total_units"), by_seq[1].totals_saved.slice("total_units")
    assert_equal "100.0", by_seq[2].totals_live["total_units"]
    assert_equal "101.0", by_seq[2].totals_saved["total_units"]
    assert_equal "902", by_seq[2].fiq_history_id, "a version that was saved is recorded even when its totals differ"

    assert_equal 0, by_seq[3].row_count
    assert_nil by_seq[3].fiq_history_id
    assert_nil by_seq[3].totals_live["total_units"], "a missing total is nil, not zero"
    assert_match "SOMETHING ELSE", by_seq[4].error_message
    assert_nil by_seq[4].fiq_history_id
    assert_match "already exists", by_seq[5].flash_message
    assert_nil by_seq[5].fiq_history_id

    assert_match "Select All gave different totals than the baseline", by_seq[7].error_message
    assert_equal [ 1, 2, 5, 6, 7 ], screen.saves.map { |save| save[:version_name].split("-")[2].to_i }, "only combinations that passed their checks reach Save Version"
    assert_equal({ "saved" => 2, "totals_mismatch" => 2, "skipped_empty" => 1, "filter_mismatch" => 1, "duplicate_name" => 1 }, run.status_counts)
  end

  test "stop finishes the current combination and a resume saves only what is pending" do
    run = create_run
    screen = FakeScreen.new(on_save: ->(count) { run.update_column(:stop_requested, true) if count == 2 })

    call(run, screen)

    run.reload
    assert run.stopped?
    assert_equal 2, screen.saves.size
    assert_equal 5, run.combinations.pending.count
    assert run.resumable?

    resumed = FakeScreen.new
    run.update!(status: :pending, stop_requested: false)
    call(run, resumed)

    run.reload
    assert run.completed?
    assert_equal 5, resumed.saves.size
    names = run.combinations.where.not(fiq_version_name: nil).pluck(:fiq_version_name)
    assert_equal names.uniq.size, names.size, "no combination is saved twice"
    assert_equal 7, names.size
    assert_equal names.sort, (screen.saves + resumed.saves).map { |save| save[:version_name] }.sort, "every save call was for a different combination"
    assert_equal({ "saved" => 7 }, run.status_counts)
  end

  test "a combination whose save started but was not recorded is never saved again" do
    run = create_run
    call(run, FakeScreen.new, dry_run: true)
    run.combinations.find_by(seq: 2).update!(save_attempted_at: Time.current, fiq_version_name: "OZ-#{run.id}-2-hm")
    run.update!(dry_run: false, status: :pending)
    screen = FakeScreen.new

    call(run, screen)

    risky = run.combinations.find_by(seq: 2)
    assert_equal "error", risky.status
    assert_match "OZ-#{run.id}-2-hm", risky.error_message
    refute_includes screen.saves.map { |save| save[:version_name] }, "OZ-#{run.id}-2-hm"
    assert_equal 6, screen.saves.size
  end

  test "repeated errors stop the run and leave the rest pending to resume" do
    screen = FakeScreen.new(open_error: FiqAutomation::ScreenError.new("FIQ did not show the page"))
    run = create_run

    call(run, screen, plan_screen: FakeScreen.new)

    run.reload
    assert run.failed?
    assert_match "5 errors in a row", run.error_message
    assert_equal 5, run.combinations.where(status: "error").count
    assert_equal 2, run.combinations.pending.count
    assert run.resumable?
  end

  test "a lost login stops the run instead of failing every combination" do
    screen = FakeScreen.new(open_error: FatValidation::AuthenticationError.new("login lost"))
    run = create_run

    call(run, screen, plan_screen: FakeScreen.new)

    run.reload
    assert run.failed?
    assert_match "login lost", run.error_message
    assert_equal 0, run.combinations.where(status: "error").count
  end

  test "a quarter FIQ does not list fails the run before anything is saved" do
    screen = FakeScreen.new
    run = create_run(quarter: "Quarter 9 2030")

    call(run, screen)

    run.reload
    assert run.failed?
    assert_match "does not list Quarter 9 2030", run.error_message
    assert_match "Quarter 3 2026", run.error_message
    assert_equal 0, run.combinations.count
    assert_empty screen.saves
  end

  test "a stored staging address is refused before the browser opens" do
    run = create_run
    run.update_column(:base_url, "https://stg-savings.inpharmd.ai")

    call(run, FakeScreen.new)

    run.reload
    assert run.failed?
    assert_match "never runs against staging or production", run.error_message
    assert_equal 0, @browser.started
  end

  test "a configured staging address is refused before the browser opens" do
    ENV["FAT_LOCAL_URL"] = "https://savings.inpharmd.ai"
    run = create_run

    call(run, FakeScreen.new)

    assert run.reload.failed?
    assert_equal 0, @browser.started
  end

  test "a run that is not pending is left alone" do
    run = create_run
    run.update!(status: :running)
    screen = FakeScreen.new

    call(run, screen)

    assert_equal 0, @browser.started
    assert_empty screen.saves
  end

  test "error messages never carry a password" do
    ENV["FAT_TEAM_147_PASSWORD"] = "s3cret-pass"
    screen = FakeScreen.new(open_error: FiqAutomation::ScreenError.new("typed s3cret-pass into the page"))
    run = create_run

    call(run, screen, plan_screen: FakeScreen.new)

    stored = run.combinations.where(status: "error").pluck(:error_message).join + run.reload.error_message.to_s
    assert_includes stored, "[filtered]"
    refute_includes stored, "s3cret-pass"
  ensure
    ENV.delete("FAT_TEAM_147_PASSWORD")
  end

  private

  def create_run(**attrs)
    FiqAutomationRun.create!({
      team_id: "147", base_url: "http://localhost:3000", groups: [ "Pegfilgrastim" ], quarter: "Quarter 3 2026",
      strategies: [ "highest_margin" ], seed: 1, max_combinations: 7, status: :pending, visible: false
    }.merge(attrs))
  end

  # `plan_screen` reads the options while planning; `screen` then does the saving.
  def call(run, screen, plan_screen: nil, dry_run: nil)
    run.update!(dry_run: dry_run) unless dry_run.nil?
    screens = [ plan_screen, screen ].compact
    factory = ->(_driver, _base_url) { screens.size > 1 ? SwitchingScreen.new(*screens) : screens.first }
    FatValidation::Selenium::AuthenticationHandler.stub(:new, ->(*) { FakeLogin.new }) do
      FiqAutomation::Runner.new(run, browser: @browser, screen_factory: factory, screenshot_dir: Dir.mktmpdir).call
    end
  end

  # Reads options from the first screen until the combinations are stored, then
  # hands over to the second.
  class SwitchingScreen
    def initialize(planner, worker)
      @planner = planner
      @worker = worker
    end

    def method_missing(name, *args, **kwargs, &block)
      target = %i[open_live quarter_options catalog].include?(name) && !@planned ? @planner : @worker
      @planned = true if name == :catalog
      kwargs.empty? ? target.public_send(name, *args, &block) : target.public_send(name, *args, **kwargs, &block)
    end

    def respond_to_missing?(*) = true
  end
end
