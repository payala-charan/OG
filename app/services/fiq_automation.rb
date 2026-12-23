# frozen_string_literal: true

# Saves Utilization Report versions inside Drug Savings (FIQ) by driving its own
# "Save Version" button through Selenium. OG never writes to FIQ's database; it
# only records which combinations were saved and what each one showed.
#
# This job creates data in FIQ, so it only runs against FIQ on this computer
# (http://localhost:3000). Staging and production are refused.
module FiqAutomation
  class Error < StandardError; end
  class ConfigurationError < Error; end
  class RunInProgressError < Error; end
  class ScreenError < Error; end
  # The scenario needs something the screen does not have (no row with a
  # preferred product to edit), so it is skipped, not counted as an error.
  class NothingToEdit < ScreenError; end

  # FIQ strategy => short code used in generated version names.
  STRATEGIES = {
    "highest_margin" => "hm",
    "percent_margin" => "pm",
    "low_cost" => "lc"
  }.freeze

  STRATEGY_LABELS = {
    "highest_margin" => "Highest margin $",
    "percent_margin" => "Highest % margin",
    "low_cost" => "Lowest cost"
  }.freeze

  # Keys of the filters JSON, in the order the screen lists them.
  FILTER_KEYS = %w[hospitals departments payors products].freeze

  DEFAULT_GROUPS = [ "Pegfilgrastim" ].freeze
  DEFAULT_MAX_COMBINATIONS = 300
  MAX_COMBINATIONS_LIMIT = 5000
  SAVE_NAME = "OZ Automation"

  # "combinations": many filter sets, version totals against live totals.
  # "scenarios": a short pairwise list of feature scenarios, each checked
  # export against screen and version against live, row by row.
  MODES = %w[combinations scenarios].freeze

  # Percentages the scenarios apply. They differ from each other and from 100
  # so a row that kept the wrong percentage is visible.
  GLOBAL_BULK_PERCENT = 75
  FILTERED_BULK_PERCENT = 60
  SECOND_BULK_PERCENT = 80
  LIVE_BULK_BEFORE_VERSION = 55
  # A live row edit, with no bulk %, before the version is opened by its address.
  LIVE_ROW_EDIT_BEFORE_VERSION = 65
  ROW_EDIT_PERCENT = 40
  VERSION_EDIT_PERCENT = 30
  # Another tab's live work under an open, out-of-date tab (FIQ #3699 item 5).
  OTHER_TAB_BULK_PERCENT = 50
  OTHER_TAB_EDIT_PERCENT = 90
  # The other tab's second row edit, and the edit the out-of-date tab then tries.
  OTHER_TAB_SECOND_EDIT_PERCENT = 80
  STALE_TAB_EDIT_PERCENT = 70

  ALLOWED_HOSTS = %w[localhost 127.0.0.1].freeze
  ALLOWED_PORT = 3000
  ENVIRONMENT = "local"

  # The only place that decides whether a base URL may be used. The controller,
  # the run model and the runner all call it, so a bad value cannot slip through
  # one door.
  def self.assert_local_url!(url)
    uri = URI.parse(url.to_s.strip)
    local = uri.is_a?(URI::HTTP) && !uri.is_a?(URI::HTTPS) &&
            ALLOWED_HOSTS.include?(uri.host.to_s.downcase) && uri.port == ALLOWED_PORT &&
            uri.path.to_s.in?([ "", "/" ]) && uri.query.nil? && uri.userinfo.nil?
    return url.to_s.strip.chomp("/") if local

    raise ConfigurationError,
          "Refusing to start: FIQ must be http://localhost:#{ALLOWED_PORT} or http://127.0.0.1:#{ALLOWED_PORT}. " \
          "This job creates versions, so it never runs against staging or production."
  rescue URI::InvalidURIError
    raise ConfigurationError, "Refusing to start: the FIQ base URL is not a valid URL."
  end

  # FIQ on this computer, signed in as the chosen team's user. The password comes
  # from the environment (FAT_TEAM_<id>_PASSWORD) and is never stored.
  def self.environment_for(team_id)
    fat = FatValidation::FatEnvironment.new(environment: ENVIRONMENT, team_id: team_id)
    assert_local_url!(fat.base_url)
    fat
  end

  def self.version_name(run_id:, seq:, strategy:)
    "OZ-#{run_id}-#{seq}-#{STRATEGIES.fetch(strategy)}"
  end

  def self.worker_running?
    CostAnalyticsValidation.worker_running?
  end

  # "1,234.50", "$1,234", "-$12", "($12.00)" => BigDecimal. Anything else is nil,
  # never zero, so a missing total can not pass as a real one.
  def self.parse_money(text)
    value = text.to_s.tr("−–", "--").strip
    return nil if value.blank?

    negative = value.start_with?("(") && value.end_with?(")")
    cleaned = value.gsub(/[,$()\s]/, "")
    negative ||= cleaned.start_with?("-")
    cleaned = cleaned.delete("-")
    return nil unless cleaned.match?(/\A\d+(\.\d+)?\z/)

    amount = BigDecimal(cleaned)
    negative ? -amount : amount
  end

  def self.runner_for(run)
    run.mode == "scenarios" ? ScenarioRunner : Runner
  end

  # "45%", "45.5", 45 => BigDecimal; "$1,234.50" too. Blank or "—" is nil.
  def self.parse_number(value)
    return nil if value.nil?
    return BigDecimal(value.to_s) if value.is_a?(Numeric)

    text = value.to_s.strip.delete("%")
    return nil if text.blank? || text == "—"

    parse_money(text)
  end

  # Decimals are stored in JSON as plain strings, never as floats.
  def self.decimal_string(value)
    value&.to_s("F")
  end
end
