# frozen_string_literal: true

require "test_helper"
require "minitest/mock"

class CostAnalyticsValidation::RunnerTest < ActiveSupport::TestCase
  class FakeBrowser
    attr_reader :quit_count

    def initialize
      @quit_count = 0
    end

    def start = :driver
    def quit = @quit_count += 1
  end

  class FakeLogin
    def login = nil
  end

  class FakeCost
    def initialize(groups) = @groups = groups

    def extract(baseline_quarter:, comparitor_quarter:)
      yield 1, 1, @groups.first.name if block_given?
      @groups
    end
  end

  setup do
    @dir = Dir.mktmpdir("cost-analytics-runner")
    @previous_dir = ENV["COST_ANALYTICS_VALIDATIONS_DIR"]
    ENV["COST_ANALYTICS_VALIDATIONS_DIR"] = @dir
    @run = CostAnalyticsValidationRun.create!(team_id: "147", environment: "staging", status: :pending, visible: false)
    @browser = FakeBrowser.new
  end

  teardown do
    ENV["COST_ANALYTICS_VALIDATIONS_DIR"] = @previous_dir
    FileUtils.rm_rf(@dir)
  end

  test "a run saves the margin report, the cost analytics totals, and the comparison" do
    run_with(groups: [ group_with("1") ])

    @run.reload
    assert @run.completed?
    assert_equal "All totals align", @run.progress_message
    assert_equal 12, @run.total_cells
    assert_equal 12, @run.matched_cells
    assert File.exist?(File.join(@dir, @run.margin_file))
    assert File.exist?(File.join(@dir, @run.cost_file))
    assert File.exist?(File.join(@dir, @run.result_file))
    assert_equal 1, @browser.quit_count
  end

  test "a page without the six grand-total tables fails the run" do
    run_with(groups: [ CostAnalyticsValidation::Group.new(name: "Filgrastim", metrics: {}, url: "https://example.test") ])

    assert @run.reload.failed?
    assert_match "six grand-total tables", @run.error_message
    assert_equal 1, @browser.quit_count
  end

  test "a browser failure is stored without a backtrace" do
    FatValidation::Selenium::AuthenticationHandler.stub(:new, ->(*) { raise FatValidation::AuthenticationError, "FAT login failed" }) do
      CostAnalyticsValidation::Runner.new(@run, browser: @browser, margin_reader: ->(*) { margin }, cost_reader: FakeCost.new([])).call
    end

    assert @run.reload.failed?
    assert_equal "AuthenticationError: FAT login failed", @run.error_message
  end

  private

  def run_with(groups:)
    FatValidation::Selenium::AuthenticationHandler.stub(:new, ->(*) { FakeLogin.new }) do
      CostAnalyticsValidation::Runner.new(@run, browser: @browser, margin_reader: ->(*) { margin }, cost_reader: FakeCost.new(groups)).call
    end
  end

  def margin
    headers = [ "MEDICATION", "TOTAL UNITS USED - Q2 2026", "DRUG SPEND - Q2 2026", "PRODUCT COST PER UNIT - Q2 2026",
                "TOTAL MARGIN - Q2 2026", "MARGIN PER UNIT (Q2 2026)", "MARGIN AS % OF DRUG COST - Q2 2026" ]
    MarginReportValidation::Table.new(
      environment: "staging", headers: headers, rows: [ [ "Filgrastim", *Array.new(6, "1") ] ],
      baseline_quarter: "Quarter 2 2026", comparitor_quarter: "Quarter 2 2026",
      url: "https://example.test/margin_report", extracted_at: Time.current
    )
  end

  def group_with(value)
    metrics = CostAnalyticsValidation::METRICS.to_h { |metric| [ metric[:key], { "baseline" => value, "comparator" => value } ] }
    CostAnalyticsValidation::Group.new(name: "Filgrastim", metrics: metrics, url: "https://example.test/cost")
  end
end
