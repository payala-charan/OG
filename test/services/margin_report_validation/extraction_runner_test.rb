# frozen_string_literal: true

require "test_helper"
require "minitest/mock"

class MarginReportValidation::ExtractionRunnerTest < ActiveSupport::TestCase
  class FakeBrowser
    def start = Object.new
    def quit = nil
  end

  class FakeDispatcher
    attr_reader :calls

    def initialize = @calls = []
    def extract(run, environment, quarters: nil) = @calls << [ :extract, environment, quarters ]
    def compare(run) = @calls << [ :compare ]
  end

  class FakeExtractor
    def initialize(table) = @table = table
    def extract(**) = @table
  end

  class FakeLogin
    def login = nil
  end

  setup do
    @dir = Dir.mktmpdir("margin-report-runner")
    @previous_dir = ENV["MARGIN_REPORT_VALIDATIONS_DIR"]
    @previous_password = ENV["FAT_TEAM_147_PASSWORD"]
    ENV["MARGIN_REPORT_VALIDATIONS_DIR"] = @dir
    ENV["FAT_TEAM_147_PASSWORD"] = "runner-test-password"
    @run = MarginReportValidationRun.create!(team_id: "147", status: :pending, visible: false)
    @dispatcher = FakeDispatcher.new
  end

  teardown do
    ENV["MARGIN_REPORT_VALIDATIONS_DIR"] = @previous_dir
    ENV["FAT_TEAM_147_PASSWORD"] = @previous_password
    FileUtils.rm_rf(@dir)
  end

  def run_side(environment, quarters)
    table = MarginReportValidation::Table.new(
      environment: environment, headers: [ "MEDICATION", "A" ], rows: [ [ "Filgrastim", "1" ] ],
      baseline_quarter: quarters[0], comparitor_quarter: quarters[1], url: "https://example.test", extracted_at: Time.current
    )
    FatValidation::Selenium::AuthenticationHandler.stub(:new, ->(*) { FakeLogin.new }) do
      MarginReportValidation::Selenium::ReportExtractor.stub(:new, ->(*) { FakeExtractor.new(table) }) do
        MarginReportValidation::ExtractionRunner.new(@run.reload, environment, browser: FakeBrowser.new, dispatcher: @dispatcher).call
      end
    end
  end

  test "the second environment to finish queues the comparison once" do
    run_side("staging", [ "Quarter 2 2026", "Quarter 3 2026" ])
    assert_empty @dispatcher.calls
    assert_equal "completed", @run.reload.staging_status
    assert File.exist?(File.join(@dir, @run.staging_file))

    run_side("production", [ "Quarter 2 2026", "Quarter 3 2026" ])
    assert_equal [ [ :compare ] ], @dispatcher.calls
    assert_equal "completed", @run.reload.production_status
  end

  test "production is re-read once with staging's quarters when they differ" do
    run_side("production", [ "Quarter 1 2026", "Quarter 2 2026" ])
    run_side("staging", [ "Quarter 2 2026", "Quarter 3 2026" ])

    assert_equal [ [ :extract, "production", [ "Quarter 2 2026", "Quarter 3 2026" ] ] ], @dispatcher.calls
    assert @run.reload.quarters_realigned
    assert_equal "pending", @run.production_status

    run_side("production", [ "Quarter 1 2026", "Quarter 2 2026" ])
    assert_equal [ :compare ], @dispatcher.calls.last
  end

  test "a failure marks the run failed and the other side does not start" do
    failing = Object.new
    failing.define_singleton_method(:start) { raise FatValidation::BrowserError, "no chrome" }
    failing.define_singleton_method(:quit) { nil }
    MarginReportValidation::ExtractionRunner.new(@run, "staging", browser: failing, dispatcher: @dispatcher).call

    assert @run.reload.failed?
    assert_match "Staging", @run.error_message

    run_side("production", [ "Quarter 2 2026", "Quarter 3 2026" ])
    assert_equal "pending", @run.reload.production_status
    assert_empty @dispatcher.calls
  end
end
