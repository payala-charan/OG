# frozen_string_literal: true

require "test_helper"
require "minitest/mock"

class CostAnalyticsDetail::RunnerTest < ActiveSupport::TestCase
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

  class FakeTables
    def initialize(groups) = @groups = groups

    def extract(baseline_quarter:, comparitor_quarter:)
      yield 1, 1, @groups.first["name"] if block_given?
      @groups
    end
  end

  setup do
    @run = CostAnalyticsDetailRun.create!(team_id: "147", environment: "staging", status: :pending, visible: false)
    @browser = FakeBrowser.new
  end

  test "a run stores every table of every group with the quarters from the margin report" do
    run_with(groups: [ group("Filgrastim"), group("Pegfilgrastim") ])

    @run.reload
    assert @run.completed?
    assert_equal "Captured 2 generic groups", @run.progress_message
    assert_equal "Quarter 2 2026", @run.baseline_quarter
    assert_equal "Quarter 3 2026", @run.comparitor_quarter
    assert_equal 2, @run.total_groups
    assert_equal 2, @run.total_tables
    assert_equal [ "Filgrastim", "Pegfilgrastim" ], @run.details.map { |group| group["name"] }
    assert_equal [ [ "Brand A", "1", "2", "3" ], [ "Grand Total", "1", "2", "3" ] ], @run.details.first["tables"].first["rows"]
    assert_equal 1, @browser.quit_count
  end

  test "a page without any grand-total tables fails the run" do
    run_with(groups: [ { "name" => "Filgrastim", "url" => "https://example.test", "tables" => [], "error" => "No grand-total tables on this group." } ])

    assert @run.reload.failed?
    assert_match "grand-total tables", @run.error_message
    assert_equal 1, @browser.quit_count
  end

  test "a login failure is stored with its message and no backtrace" do
    FatValidation::Selenium::AuthenticationHandler.stub(:new, ->(*) { raise FatValidation::AuthenticationError, "FAT login failed" }) do
      CostAnalyticsDetail::Runner.new(@run, browser: @browser, margin_reader: ->(*) { margin }, table_reader: FakeTables.new([])).call
    end

    assert @run.reload.failed?
    assert_equal "AuthenticationError: FAT login failed", @run.error_message
  end

  private

  def run_with(groups:)
    FatValidation::Selenium::AuthenticationHandler.stub(:new, ->(*) { FakeLogin.new }) do
      CostAnalyticsDetail::Runner.new(@run, browser: @browser, margin_reader: ->(*) { margin }, table_reader: FakeTables.new(groups)).call
    end
  end

  def margin
    MarginReportValidation::Table.new(
      environment: "staging", headers: [ "MEDICATION" ], rows: [ [ "Filgrastim" ] ],
      baseline_quarter: "Quarter 2 2026", comparitor_quarter: "Quarter 3 2026",
      url: "https://example.test/margin_report", extracted_at: Time.current
    )
  end

  def group(name)
    {
      "name" => name,
      "url" => "https://example.test/cost_analytics?group=#{name}",
      "error" => nil,
      "tables" => [
        {
          "title" => "Quarterly - Total Units",
          "metric_key" => "total_units",
          "metric_label" => "Total Units Used",
          "header_rows" => [ [ "Brand", "Quarter 2 2026", "Quarter 3 2026", "Total" ] ],
          "rows" => [ [ "Brand A", "1", "2", "3" ], [ "Grand Total", "1", "2", "3" ] ],
          "grand_total_row" => 1
        }
      ]
    }
  end
end
