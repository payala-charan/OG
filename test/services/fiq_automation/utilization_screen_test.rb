# frozen_string_literal: true

require "test_helper"
require "capybara"
require "support/fiq_stub_app"

# The page actions run in a real (headless) Chrome against FiqStubApp, a stand-in
# with FIQ's selectors and its soft navigation. No live FIQ data is touched.
class FiqAutomation::UtilizationScreenTest < ActiveSupport::TestCase
  Screen = FiqAutomation::Selenium::UtilizationScreen

  setup do
    @app = FiqStubApp.new
    @server = Capybara::Server.new(@app).boot
    @browser = FatValidation::Selenium::SeleniumRunner.new(visible: false)
    begin
      @driver = @browser.start
    rescue FatValidation::BrowserError => e
      skip "Chrome is not available: #{e.message}"
    end
    @screen = Screen.new(@driver, base_url: "http://#{@server.host}:#{@server.port}", wait_seconds: 20)
  end

  teardown do
    @driver&.quit
  end

  test "the quarter id comes from the Select period panel and the catalog from the checkboxes" do
    @screen.open_live(group: "Pegfilgrastim")

    assert_equal [ { "name" => "Quarter 2 2026", "id" => "11", "active" => false }, { "name" => "Quarter 3 2026", "id" => "12", "active" => true } ], @screen.quarter_options
    assert_equal [ "North Hospital", "South Hospital" ], @screen.catalog["hospitals"]
    assert_equal [ "Aetna", "Cigna", "Humana" ], @screen.catalog["payors"]
    assert_equal [ "Alpha;pegfilgrastim;package_size-1", "Beta;pegfilgrastim;package_size-2" ], @screen.catalog["products"]
  end

  test "choosing a strategy then filters leaves the URL, boxes and Save form on the intended values" do
    open_with_strategy("highest_margin")
    filters = filters(hospitals: [ "South Hospital" ], payors: [ "Aetna" ])
    @screen.apply_filters(filters, tier: "two_filters")

    state = @screen.state
    assert_equal [ "South Hospital" ], state.dig("url", "hospitals")
    assert_equal [ "South Hospital" ], state.dig("checked", "hospitals")
    assert_equal [ "South Hospital" ], state.dig("save_form", "hospitals")
    assert_equal [ "Aetna" ], state.dig("url", "payors")
    assert_equal "highest_margin", state.dig("strategy", "url")
    assert_equal "highest_margin", state.dig("strategy", "form")
    assert_equal "highest_margin", state.dig("strategy", "save_form")
    assert_equal 1, @screen.totals["visible_rows"]
  end

  test "applying filters waits for the in-place swap, so totals are of the filtered table" do
    open_with_strategy("low_cost")
    @screen.apply_filters(filters(hospitals: [ "North Hospital" ]), tier: "one_value")

    totals = @screen.totals
    assert_equal 2, totals["visible_rows"]
    assert_equal 2, totals["records_total"]
    assert_equal "14.0", totals["total_units"]
    assert_equal "140.0", totals["total_purchase_cost"]
    assert_equal "34.0", totals["total_margin"]
    assert_equal "14.0", totals["blended_conversion_cost_diff"]
    assert_equal "-34.0", totals["blended_conversion_margin_diff"]
  end

  test "Select All ticks every value of the filter" do
    open_with_strategy("percent_margin")
    @screen.apply_filters(filters(payors: [ "Aetna", "Cigna", "Humana" ]), tier: "select_all")

    assert_equal [ "Aetna", "Cigna", "Humana" ], @screen.state.dig("url", "payors")
    assert_equal 4, @screen.totals["records_total"]
  end

  test "a filter that matches nothing has no rows and no totals, not zeros" do
    open_with_strategy("highest_margin")
    @screen.apply_filters(filters(hospitals: [ "North Hospital" ], departments: [ "Oncology" ], payors: [ "Humana" ]), tier: "three_filters")

    totals = @screen.totals
    assert_equal 0, totals["visible_rows"]
    assert_equal 0, totals["records_total"]
    assert_nil totals["blended_conversion_cost_diff"]
    assert_nil totals["blended_conversion_margin_diff"]
  end

  test "saving a version returns the history id and flash, and the saved version reopens with the same filters" do
    open_with_strategy("highest_margin")
    filters = filters(hospitals: [ "North Hospital" ])
    @screen.apply_filters(filters, tier: "one_value")

    saved = @screen.save_version(name: "OZ Automation", version_name: "OZ-1-2-hm")

    assert_equal "OZ-1-2-hm", saved["version_name"]
    assert_equal "101", saved["history_id"]
    assert_equal "Saved Version Successfully", saved["flash"]
    assert_equal [ { group: "Pegfilgrastim", version_name: "OZ-1-2-hm", name: "OZ Automation", strategy: "highest_margin" } ],
                 @app.versions.map { |version| version.slice(:group, :version_name, :name, :strategy) }
    assert_equal [ "North Hospital" ], @app.versions.first[:params]["filtered_sites"]

    @screen.open_saved(group: "Pegfilgrastim", quarter_id: "12", strategy: "highest_margin", filters: filters,
                       version_name: "OZ-1-2-hm", history_id: "101")
    state = @screen.state
    assert_equal "OZ-1-2-hm", state["version_name"]
    assert_equal [ "North Hospital" ], state.dig("url", "hospitals")
    assert_equal "14.0", @screen.totals["total_units"]
  end

  test "a name that already exists is refused with the flash and no history id" do
    2.times do |index|
      open_with_strategy("highest_margin")
      @result = @screen.save_version(name: "OZ Automation", version_name: "OZ-1-1-hm")
      @first ||= @result if index.zero?
    end

    assert_equal "101", @first["history_id"]
    assert_nil @result["history_id"]
    assert_match(/already exists/, @result["flash"])
    assert_equal 1, @app.versions.size
  end

  test "a missing option is reported instead of being skipped" do
    open_with_strategy("highest_margin")

    error = assert_raises(FiqAutomation::ScreenError) do
      @screen.apply_filters(filters(hospitals: [ "Gone Hospital" ]), tier: "one_value")
    end
    assert_match "no longer lists hospitals", error.message
  end

  test "capture_rows reads every page, not only the one on screen" do
    open_with_strategy("highest_margin")

    captured = @screen.capture_rows
    assert_equal 2, captured["pages"]
    assert_equal 4, captured["records_total"]
    assert_empty captured["page_errors"]
    assert_equal %w[1 2 3 4], captured["rows"].map { |row| row["id"] }
    assert_equal [ "Aetna", "Alpha", "Biosim", "10.0", "100", "$10.00", "-$25.00" ],
                 captured["rows"].first.values_at("payer", "brand", "product", "units", "percent", "cost_diff", "margin_diff")
    assert_equal "$236", captured.dig("totals", "total_purchase_cost")
  end

  test "the export downloaded through the page's form matches the screen it came from" do
    open_with_strategy("low_cost")
    @screen.apply_filters(filters(payors: [ "Aetna" ]), tier: "one_value")

    screen = @screen.capture_rows
    grouped = FiqAutomation::ExportReader.read(@screen.download_export("grouped"))
    individual = FiqAutomation::ExportReader.read(@screen.download_export("individual"))
    check = FiqAutomation::ScenarioChecks.new.export_vs_screen("live_export", screen: screen, grouped: grouped, individual: individual)

    assert_equal 2, grouped.rows.size, "the export carries the screen's filter"
    assert check.passed, check.diffs.inspect
    assert_equal 2, check.compared
  end

  test "an export that differs from the screen beyond the tolerance is reported row by row" do
    @app.export_cost_offset = 0.05
    open_with_strategy("highest_margin")

    screen = @screen.capture_rows
    grouped = FiqAutomation::ExportReader.read(@screen.download_export("grouped"))
    check = FiqAutomation::ScenarioChecks.new.export_vs_screen("live_export", screen: screen, grouped: grouped)

    refute check.passed
    assert_equal %w[cost_diff], check.diffs.map { |diff| diff["field"] }.uniq
    assert_equal 4, check.diffs.size
  end

  test "a bulk percentage goes through the Conversion % form and every row shows it" do
    open_with_strategy("highest_margin")

    @screen.apply_bulk_percentage(75)
    assert_equal [ "75" ], @screen.capture_rows["rows"].map { |row| row["percent"] }.uniq

    @screen.apply_bulk_percentage(100)
    assert_equal [ "100" ], @screen.capture_rows["rows"].map { |row| row["percent"] }.uniq
  end

  test "a row edit looks past the first page when no row there has a preferred product" do
    @app.no_product_ids = [ 1, 2, 3 ]
    open_with_strategy("highest_margin")
    # The stand-in has no row-edit endpoint; this test is about finding the row.
    @screen.define_singleton_method(:wait_edit_settled) { |_id| nil }

    edit = @screen.edit_row(percent: 40)

    assert_equal "4", edit["id"]
    assert_includes @screen.current_url, "page=2"
  end

  test "a row edit with nothing to edit on any page is a skip, not an error" do
    @app.no_product_ids = [ 1, 2, 3, 4 ]
    open_with_strategy("highest_margin")

    assert_raises(FiqAutomation::NothingToEdit) { @screen.edit_row(percent: 40) }
  end

  test "delete_version posts the history id" do
    open_with_strategy("highest_margin")

    @screen.delete_version("101")
    assert_equal [ "101" ], @app.deleted_versions
  end

  private

  def open_with_strategy(strategy)
    @screen.open_live(group: "Pegfilgrastim", quarter_id: "12")
    @screen.choose_strategy(strategy)
  end

  def filters(**values)
    FiqAutomation::FILTER_KEYS.index_with { |key| values.fetch(key.to_sym, []) }
  end
end
