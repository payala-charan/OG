# frozen_string_literal: true

require "test_helper"
require "minitest/mock"
require "caxlsx"

class FiqAutomation::ScenarioRunnerTest < ActiveSupport::TestCase
  class FakeBrowser
    attr_reader :started

    def initialize = @started = 0
    def start = (@started += 1) && :driver
    def quit = nil
  end

  class FakeLogin
    def login = nil
  end

  # A small FIQ: three lines, live bulk %, row edits, saved versions and the
  # export. `faults` breaks one behavior so each check can be seen failing:
  #   :export_cost   the export's cost difference is $0.50 off on every row
  #   :version_units a saved version shows one more unit on every row
  #   :ignore_edits  row edits are accepted but never stored
  #   :fail_capture  reading the saved version raises
  #   :nothing_to_edit no row has a preferred product to edit
  #   :keep_live_after_discard Discard before a saved version keeps the live bulk % and row edits
  #   :saves_from_stale_tab Save Version from a tab another tab changed saves that tab's work
  #   :edits_from_stale_tab a row edit from a tab another tab changed is accepted
  #   :discards_on_address a version opened by its address discards the live bulk % without asking
  #   :opens_on_live_strategy a saved version opens on the live screen's button, not its own
  #   :lists_every_quarter View Saved lists the versions of every quarter
  #   :no_quarter_heading View Saved has no quarter heading
  class FakeFiq
    LINES = [
      { id: "1", hospital: "North Hospital", department: "Oncology", plan: "Aetna", brand: "Alpha", units: 10, cost: 5 },
      { id: "2", hospital: "North Hospital", department: "Oncology", plan: "Aetna", brand: "Alpha", units: 4, cost: 2 },
      { id: "3", hospital: "South Hospital", department: "Pharmacy", plan: "Cigna", brand: "Beta", units: 6, cost: -3 }
    ].freeze
    PRODUCTS = { "Alpha" => "Alpha;pegfilgrastim;package_size-1", "Beta" => "Beta;pegfilgrastim;package_size-2" }.freeze
    FIELD = { "hospitals" => :hospital, "departments" => :department, "payors" => :plan }.freeze

    attr_reader :saves, :deleted, :edits_made

    def initialize(faults: [])
      @faults = faults
      @bulk = 100
      @edits = {}
      @versions = {}
      @saves = []
      @deleted = []
      @edits_made = 0
      @mode = :live
      @filters = blank
    end

    def open_live(group:, quarter_id: nil, strategy: nil)
      @group = group
      @quarter_id = quarter_id
      @strategy = strategy if strategy
      @filters = blank
      @mode = :live
      @shown_live = live_work
    end

    # The live work as FIQ stores it, and what this tab last loaded or changed.
    def live_work = [ @bulk, @edits.to_a.sort ].hash

    # A second tab: changes there do not update this tab's page.
    def in_new_tab
      shown = @shown_live
      yield
    ensure
      @shown_live = shown
    end

    QUARTERS = { "12" => "Quarter 3 2026", "11" => "Quarter 2 2026" }.freeze

    def quarter_options
      QUARTERS.map { |id, name| { "name" => name, "id" => id, "active" => id == (@quarter_id || "12").to_s } }
    end

    # View Saved for the quarter on screen. A teammate's version saved on the
    # other quarter is always there, so listing every quarter shows.
    def saved_versions_list
      quarter = (@quarter_id || "12").to_s
      all = @versions.map { |id, version| [ id, version[:name], version[:quarter] ] } + [ [ "800", "Teammate Q2", "11" ] ]
      shown = @faults.include?(:lists_every_quarter) ? all : all.select { |_id, _name, q| q == quarter }
      { "heading" => (@faults.include?(:no_quarter_heading) ? nil : "#{QUARTERS[quarter]} versions"),
        "versions" => shown.map { |id, name, q| { "name" => "#{name} - OZ Automation", "history_id" => id, "quarter" => q } } }
    end

    def catalog
      { "hospitals" => LINES.map { |l| l[:hospital] }.uniq, "departments" => LINES.map { |l| l[:department] }.uniq,
        "payors" => LINES.map { |l| l[:plan] }.uniq, "products" => PRODUCTS.values }
    end

    def choose_strategy(strategy) = @strategy = strategy
    def ensure_strategy(strategy) = @strategy = strategy
    def apply_filters(filters, tier:) = @filters = filters

    def state
      {
        "url" => @filters, "checked" => @filters, "save_form" => @filters,
        "strategy" => { "url" => @strategy, "form" => @strategy, "save_form" => @strategy },
        "group" => @group, "quarter" => @quarter_id, "version_name" => nil, "has_save_button" => true
      }
    end

    def apply_bulk_percentage(percent)
      return unless @mode == :live

      @bulk = percent
      @shown_live = live_work
    end

    def reset_row_edits
      @edits = {}
      @shown_live = live_work if @mode == :live
    end

    def edit_row(percent: nil, product: :none, row_id: nil)
      raise FiqAutomation::NothingToEdit, "No row has a preferred product to edit, on any page." if @faults.include?(:nothing_to_edit)

      target = row_id || visible.first[:id]
      chosen = product == :other ? "Other" : nil
      @edits_made += 1
      unless @faults.include?(:ignore_edits)
        store = @mode == :live ? @edits : @version[:edits]
        store[target] = (store[target] || {}).merge({ "percent" => percent, "product" => chosen }.compact)
        @shown_live = live_work if @mode == :live
      end
      { "id" => target, "product" => chosen, "percent" => percent }.compact
    end

    def edit_row_expecting_reload(row_id:, percent:)
      if @shown_live != live_work && !@faults.include?(:edits_from_stale_tab)
        @shown_live = live_work
        return { "reloaded" => true,
                 "flash" => "Your live work changed in another tab or window, so this change was not made. This page now shows the latest bulk percentage and row edits." }
      end

      edit_row(percent: percent, row_id: row_id)
      { "reloaded" => false, "flash" => nil }
    end

    def save_version(name:, version_name:)
      if @mode == :live && @shown_live != live_work && !@faults.include?(:saves_from_stale_tab)
        @shown_live = live_work # FIQ sends the tab back to the live screen
        return { "url" => "x", "history_id" => nil, "version_name" => nil,
                 "flash" => "Your live work changed in another tab or window. Reload this page to see the latest bulk percentage and row edits, then Save Version." }
      end

      id = (900 + @saves.size + 1).to_s
      @saves << version_name
      @versions[id] = { name: version_name, rows: shown_rows, edits: {}, strategy: @strategy, quarter: (@quarter_id || "12").to_s }
      { "url" => "http://localhost:3000/utilization_reports?history_id=#{id}", "flash" => "Saved Version Successfully", "history_id" => id, "version_name" => version_name }
    end

    def open_saved(version_name:, history_id:, **)
      @mode = :saved
      @version = @versions.fetch(history_id)
      "http://localhost:3000/utilization_reports?version_name=#{version_name}"
    end

    def open_saved_by_address(history_id:, strategy: nil, **)
      if (@bulk != 100 || @edits.any?) && !@faults.include?(:discards_on_address)
        parts = []
        parts << "a #{@bulk}% bulk percentage" if @bulk != 100
        parts << "#{@edits.size} row edit#{'s' if @edits.size > 1}" if @edits.any?
        return { "page" => "pending",
                 "text" => "You have unsaved work on the live screen Pegfilgrastim: #{parts.join(' and ')} that is not saved." }
      end

      @bulk = 100
      @edits = {}
      @mode = :saved
      @version = @versions.fetch(history_id)
      @strategy = strategy || (@faults.include?(:opens_on_live_strategy) ? @strategy : @version[:strategy])
      { "page" => "version", "text" => "" }
    end

    def open_saved_from_list(version_name, discard: true)
      prompted = @bulk != 100 || @edits.any?
      if discard && !@faults.include?(:keep_live_after_discard)
        @bulk = 100
        @edits = {}
      end
      @mode = :saved
      @version = @versions.values.find { |version| version[:name] == version_name }
      prompted
    end

    def resave_version
      { "url" => "x", "flash" => "Saved Version Successfully", "history_id" => nil, "version_name" => nil }
    end

    def delete_version(id) = @deleted << id.to_s

    def capture_rows
      raise FiqAutomation::ScreenError, "The saved version did not load." if @mode == :saved && @faults.include?(:fail_capture)

      rows = @mode == :live ? shown_rows : version_rows
      { "rows" => rows, "totals" => totals(rows), "records_total" => rows.size, "pages" => 1, "page_errors" => [], "url" => "http://localhost:3000/x" }
    end

    def download_export(mode)
      rows = capture_rows["rows"]
      package = Axlsx::Package.new
      package.workbook.add_worksheet(name: "UTILIZATION REPORT") do |sheet|
        sheet.add_row [ "HOSPITAL_NAME", "ADMINISTRATION_DEPARTMENT", "BENEFIT PLAN NAME", "BRAND NAME", "PRIMARY PAYOR NAME", "TOTAL UNITS",
                        "TOTAL PRODUCT COST", "TOTAL MARGIN", "CONVERSION PRODUCT", "CONVERSION PERCENTAGE",
                        "BLENDED CONVERSION COST DIFFERENCE", "BLENDED CONVERSION MARGIN DIFFERENCE" ]
        rows.each do |row|
          line = LINES.find { |l| l[:id] == row["id"] }
          cost = FiqAutomation.parse_money(row["cost_diff"]) + (@faults.include?(:export_cost) ? BigDecimal("0.5") : 0)
          sheet.add_row [ line[:hospital], line[:department], line[:plan], line[:brand], row["payer"], row["units"].to_f,
                          "$1.00", "$1.00", row["product"], row["percent"].to_i, money(cost), row["margin_diff"] ]
        end
        sheet.add_row [ "TOTAL", "", "", "", "", rows.sum { |r| r["units"].to_f }, "$#{rows.size}", "$#{rows.size}", "", "",
                        money(rows.sum { |r| FiqAutomation.parse_money(r["cost_diff"]) } + (@faults.include?(:export_cost) ? BigDecimal("0.5") * rows.size : 0)),
                        money(rows.sum { |r| FiqAutomation.parse_money(r["margin_diff"]) }) ]
      end
      package.to_stream.read
    end

    def current_url = "http://localhost:3000/utilization_reports"
    def screenshot_png = nil

    private

    def blank = FiqAutomation::FILTER_KEYS.index_with { [] }

    def visible
      LINES.select do |line|
        FIELD.all? { |key, field| @filters[key].blank? || @filters[key].include?(line[field]) } &&
          (@filters["products"].blank? || @filters["products"].include?(PRODUCTS[line[:brand]]))
      end
    end

    def shown_rows
      visible.map { |line| row(line, @edits[line[:id]] || {}, @bulk) }
    end

    def version_rows
      @version[:rows].map do |saved|
        line = LINES.find { |l| l[:id] == saved["id"] }
        edit = @version[:edits][saved["id"]]
        shown = edit ? row(line, edit, saved["percent"].to_i) : saved.dup
        @faults.include?(:version_units) ? shown.merge("units" => format("%.1f", shown["units"].to_f + 1)) : shown
      end
    end

    def row(line, edit, bulk)
      percent = edit["percent"] || bulk
      { "id" => line[:id], "grouped" => false, "payer" => line[:plan], "brand" => line[:brand], "product" => edit["product"] || "Biosim",
        "units" => format("%.1f", line[:units]), "percent" => percent.to_s,
        "cost_diff" => money(BigDecimal(line[:cost].to_s) * percent / 100), "margin_diff" => money(-line[:cost].abs) }
    end

    def totals(rows)
      sum = ->(key) { rows.sum { |r| FiqAutomation.parse_money(r[key]) } }
      { "total_units" => rows.sum { |r| r["units"].to_f }.round.to_s, "total_purchase_cost" => "$#{rows.size}", "total_margin" => "$#{rows.size}",
        "blended_conversion_cost_diff" => money(sum.call("cost_diff").round), "blended_conversion_margin_diff" => money(sum.call("margin_diff").round) }
    end

    def money(value)
      value = BigDecimal(value.to_s)
      format("%s$%.2f", value.negative? ? "-" : "", value.abs)
    end
  end

  setup do
    @previous_url = ENV["FAT_LOCAL_URL"]
    ENV["FAT_LOCAL_URL"] = "http://localhost:3000"
  end

  teardown do
    ENV["FAT_LOCAL_URL"] = @previous_url
  end

  test "on a FIQ that behaves, every scenario passes every check and its version is deleted" do
    fiq = FakeFiq.new
    run = create_run

    call(run, fiq)

    run.reload
    assert run.completed?, run.error_message
    combinations = run.combinations.order(:seq)
    assert_equal 21 + FiqAutomation::ScenarioGenerator::FOCUSED.size, combinations.size
    failures = combinations.reject { |c| c.status == "passed" }.map { |c| [ c.scenario_name, c.status, c.error_message, c.diffs.first(3) ] }
    assert_equal({ "passed" => 21 + FiqAutomation::ScenarioGenerator::FOCUSED.size }, run.status_counts, failures.inspect)
    assert_equal({ "hospitals" => "North Hospital", "departments" => "Oncology", "payors" => "Aetna", "products" => "Alpha;pegfilgrastim;package_size-1" },
                 run.tier_counts.dig("Pegfilgrastim", "anchor"), "filters use the most common line")

    first = combinations.first
    assert_equal %w[live_export expectations version_export version_vs_live version_deleted].sort, first.checks.keys.sort
    assert first.checks.values_at("live_export", "version_vs_live").all? { |result| result["passed"] }
    assert_equal fiq.saves.size, fiq.deleted.size
    assert_equal 21 + FiqAutomation::ScenarioGenerator::FOCUSED.size, fiq.saves.size
    assert fiq.edits_made.positive?
  end

  test "an export that differs from the screen fails the scenarios as export mismatch, with the rows" do
    run = create_run

    call(run, FakeFiq.new(faults: [ :export_cost ]))

    combination = run.reload.combinations.order(:seq).first
    assert_equal "export_mismatch", combination.status
    assert_includes combination.failed_checks, "live_export"
    diff = combination.diffs.find { |d| d["field"] == "cost_diff" }
    assert diff, combination.diffs.inspect
    assert_match "screen", diff["expected"]
    assert combination.artifacts_path.present?
    assert_equal [ "export_mismatch" ], run.status_counts.keys
  end

  test "a version that shows other values than the live screen is a version mismatch" do
    run = create_run

    call(run, FakeFiq.new(faults: [ :version_units ]))

    statuses = run.reload.combinations.pluck(:status).uniq
    assert_includes statuses, "version_mismatch"
    combination = run.combinations.find_by(status: "version_mismatch")
    assert combination.diffs.any? { |d| d["check"].start_with?("version_vs_live") && d["field"] == "units" }
  end

  test "row edits that do not stick fail only the scenarios that edit" do
    run = create_run

    call(run, FakeFiq.new(faults: [ :ignore_edits ]))

    run.reload.combinations.each do |combination|
      edits = combination.scenario["edit"].in?(%w[percent product]) || combination.scenario.key?("version_edit_percent") ||
              combination.scenario.key?("other_tab_edit_percent") || combination.scenario.key?("live_row_edit_percent")
      if edits && combination.scenario["focus"] != "reset_row_edits"
        assert_equal "expectation_failed", combination.status, combination.scenario_name
      else
        assert_equal "passed", combination.status, "#{combination.scenario_name}: #{combination.diffs.first(2).inspect}"
      end
    end
  end

  test "live work kept after Discard before a saved version fails only the open-version scenario" do
    run = create_run

    call(run, FakeFiq.new(faults: [ :keep_live_after_discard ]))

    run.reload.combinations.each do |combination|
      if combination.scenario["focus"] == "open_version_over_live_bulk"
        assert_equal "expectation_failed", combination.status, combination.scenario_name
        assert combination.diffs.any? { |diff| diff.to_s.include?("live bulk discarded") }, combination.diffs.first(2).inspect
      else
        assert_equal "passed", combination.status, "#{combination.scenario_name}: #{combination.diffs.first(2).inspect}"
      end
    end
  end

  test "a Save Version from an out-of-date tab that saves fails only the stale-tab scenario and its version is deleted" do
    run = create_run
    fiq = FakeFiq.new(faults: [ :saves_from_stale_tab ])

    call(run, fiq)

    run.reload.combinations.each do |combination|
      if combination.scenario["focus"] == "save_from_stale_tab"
        assert_equal "expectation_failed", combination.status, combination.scenario_name
        assert combination.diffs.any? { |diff| diff["field"] == "version" }, combination.diffs.first(2).inspect
      else
        assert_equal "passed", combination.status, "#{combination.scenario_name}: #{combination.diffs.first(2).inspect}"
      end
    end
    assert fiq.saves.any? { |name| name.end_with?("-stale") }, "the out-of-date tab saved a version"
    assert_equal fiq.saves.size, fiq.deleted.uniq.size, "every version the run saved is deleted, the stale one included"
  end

  test "a row edit accepted from an out-of-date tab fails only the stale-tab scenario" do
    run = create_run

    call(run, FakeFiq.new(faults: [ :edits_from_stale_tab ]))

    run.reload.combinations.each do |combination|
      if combination.scenario["focus"] == "save_from_stale_tab"
        assert_equal "expectation_failed", combination.status, combination.scenario_name
        assert combination.diffs.any? { |diff| diff["field"] == "reload" }, combination.diffs.first(2).inspect
      else
        assert_equal "passed", combination.status, "#{combination.scenario_name}: #{combination.diffs.first(2).inspect}"
      end
    end
  end

  test "a version that discards the live bulk % when opened by its address fails only the open-version scenario" do
    run = create_run

    call(run, FakeFiq.new(faults: [ :discards_on_address ]))

    run.reload.combinations.each do |combination|
      if combination.scenario["focus"] == "open_version_over_live_bulk"
        assert_equal "expectation_failed", combination.status, combination.scenario_name
        assert combination.diffs.any? { |diff| diff["field"] == "page" }, combination.diffs.first(2).inspect
      else
        assert_equal "passed", combination.status, "#{combination.scenario_name}: #{combination.diffs.first(2).inspect}"
      end
    end
  end

  test "View Saved listing every quarter fails only the saved-list scenario" do
    assert_only_saved_list_fails(:lists_every_quarter, "quarter")
  end

  test "View Saved without a quarter heading fails only the saved-list scenario" do
    assert_only_saved_list_fails(:no_quarter_heading, "heading")
  end

  test "the saved-list scenario checks the run's quarter and the other quarter, and saves only on the run's quarter" do
    run = create_run(cleanup_versions: false)
    fiq = FakeFiq.new

    call(run, fiq)

    combination = run.reload.combinations.find { |c| c.scenario["focus"] == "saved_list_by_quarter" }
    assert_equal "passed", combination.status, combination.diffs.first(2).inspect
    assert_equal "Quarter 2 2026", combination.checks["other_quarter"]
    assert combination.checks.key?("expectations: View Saved on Quarter 3 2026"), combination.checks.keys.inspect
    assert combination.checks.key?("expectations: View Saved on Quarter 2 2026"), combination.checks.keys.inspect
  end

  test "a version that opens on the live screen's strategy fails only the version strategy switch scenario" do
    run = create_run

    call(run, FakeFiq.new(faults: [ :opens_on_live_strategy ]))

    run.reload.combinations.each do |combination|
      if combination.scenario["focus"] == "version_strategy_switch"
        assert_equal "expectation_failed", combination.status, combination.scenario_name
        assert combination.diffs.any? { |diff| diff["field"] == "strategy" }, combination.diffs.first(2).inspect
      else
        assert_equal "passed", combination.status, "#{combination.scenario_name}: #{combination.diffs.first(2).inspect}"
      end
    end
  end

  test "a group with no row to edit skips the edit scenarios instead of stopping the run" do
    run = create_run
    call(run, FakeFiq.new(faults: [ :nothing_to_edit ]))

    run.reload
    statuses = run.combinations.pluck(:status).tally
    assert_predicate run, :completed?
    assert statuses["not_applicable"].to_i >= 5, statuses.inspect
    assert_equal 0, statuses["error"].to_i
    assert_equal 0, statuses["pending"].to_i
    assert_match "Skipped: No row has a preferred product", run.combinations.find_by(status: "not_applicable").error_message
  end

  test "a scenario that stops after saving is an error, keeps the version name and still deletes the version" do
    fiq = FakeFiq.new(faults: [ :fail_capture ])
    run = create_run

    call(run, fiq)

    combination = run.reload.combinations.order(:seq).first
    assert_equal "error", combination.status
    assert_match "did not load", combination.error_message
    assert combination.fiq_history_id.present?
    assert_includes fiq.deleted, combination.fiq_history_id
  end

  test "versions are kept when the run does not ask to delete them" do
    fiq = FakeFiq.new
    run = create_run(cleanup_versions: false)

    call(run, fiq)

    assert_empty fiq.deleted
    assert_equal "passed", run.reload.combinations.first.status
  end

  test "a dry run lists the scenarios from the most common line and saves nothing" do
    fiq = FakeFiq.new
    run = create_run(dry_run: true)

    call(run, fiq)

    run.reload
    assert run.completed?
    assert_equal({ "pending" => 21 + FiqAutomation::ScenarioGenerator::FOCUSED.size }, run.status_counts)
    assert_empty fiq.saves
    assert_equal %w[focused pairwise], run.tier_counts.dig("Pegfilgrastim", "tiers").keys.sort
  end

  test "the report says whether a run has findings" do
    run = create_run
    call(run, FakeFiq.new(faults: [ :export_cost ]))

    report = FiqAutomation::ScenarioReport.new(run.reload)
    assert report.findings?
    json = report.as_json
    assert_equal 21 + FiqAutomation::ScenarioGenerator::FOCUSED.size, json["scenarios"].size
    assert_equal "export_mismatch", json["scenarios"].first["status"]
    out = StringIO.new
    report.print(out)
    assert_match "Export mismatch", out.string
  end

  private

  def assert_only_saved_list_fails(fault, field)
    run = create_run

    call(run, FakeFiq.new(faults: [ fault ]))

    run.reload.combinations.each do |combination|
      if combination.scenario["focus"] == "saved_list_by_quarter"
        assert_equal "expectation_failed", combination.status, combination.scenario_name
        assert combination.diffs.any? { |diff| diff["field"] == field }, combination.diffs.first(2).inspect
      else
        assert_equal "passed", combination.status, "#{combination.scenario_name}: #{combination.diffs.first(2).inspect}"
      end
    end
  end

  def create_run(**attrs)
    FiqAutomationRun.create!({
      team_id: "147", base_url: "http://localhost:3000", groups: [ "Pegfilgrastim" ], quarter: "Quarter 3 2026",
      strategies: FiqAutomation::STRATEGIES.keys, seed: 1, max_combinations: 300, status: :pending, visible: false,
      mode: "scenarios", cleanup_versions: true
    }.merge(attrs))
  end

  def call(run, fiq)
    FatValidation::Selenium::AuthenticationHandler.stub(:new, ->(*) { FakeLogin.new }) do
      FiqAutomation::ScenarioRunner.new(run, browser: FakeBrowser.new, screen_factory: ->(*) { fiq }, screenshot_dir: Dir.mktmpdir).call
    end
  end
end
