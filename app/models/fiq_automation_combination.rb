# frozen_string_literal: true

class FiqAutomationCombination < ApplicationRecord
  STATUSES = %w[pending saved passed skipped_empty not_applicable filter_mismatch totals_mismatch export_mismatch version_mismatch
                expectation_failed duplicate_name error].freeze

  # What each status means to a person reading the results page.
  STATUS_LABELS = {
    "pending" => "Pending",
    "saved" => "Saved",
    "skipped_empty" => "Skipped (no rows)",
    "not_applicable" => "Skipped (nothing to edit)",
    "filter_mismatch" => "Filter mismatch",
    "totals_mismatch" => "Totals mismatch",
    "passed" => "Passed",
    "export_mismatch" => "Export mismatch",
    "version_mismatch" => "Version mismatch",
    "expectation_failed" => "Expectation failed",
    "duplicate_name" => "Duplicate name",
    "error" => "Error"
  }.freeze

  # A version exists in FIQ for these, so the team may need to clean it up.
  CREATED_STATUSES = %w[saved passed totals_mismatch export_mismatch version_mismatch expectation_failed].freeze

  # Scenario results that are a finding about FIQ, not about the run.
  FAILED_SCENARIO_STATUSES = %w[export_mismatch version_mismatch expectation_failed filter_mismatch totals_mismatch].freeze

  # Totals compared between the live screen and the saved version.
  COMPARED_TOTALS = %w[total_units blended_conversion_cost_diff blended_conversion_margin_diff total_purchase_cost total_margin].freeze

  belongs_to :run, class_name: "FiqAutomationRun", inverse_of: :combinations

  validates :seq, :group, :quarter, :tier, presence: true
  validates :strategy, inclusion: { in: FiqAutomation::STRATEGIES.keys }
  validates :status, inclusion: { in: STATUSES }

  scope :pending, -> { where(status: "pending") }
  scope :created_versions, -> { where(status: CREATED_STATUSES) }

  def self.with_status(status)
    status.present? ? where(status: status) : all
  end

  def self.with_strategy(strategy)
    strategy.present? ? where(strategy: strategy) : all
  end

  def pending?
    status == "pending"
  end

  def scenario_name
    (scenario || {})["name"]
  end

  def failed_checks
    (checks || {}).select { |_name, result| result.is_a?(Hash) && result["passed"] == false }.keys
  end

  def filter_values(key)
    Array((filters || {})[key.to_s])
  end

  def filters_summary
    FiqAutomation::FILTER_KEYS.filter_map do |key|
      values = filter_values(key)
      "#{key}: #{values.join(' | ')}" if values.any?
    end.join("; ").presence || "none"
  end

  # Both sets of totals, side by side, for the "totals compared" column.
  def totals_comparison
    COMPARED_TOTALS.index_with do |key|
      { live: totals_live&.dig(key), saved: totals_saved&.dig(key) }
    end
  end

  # True when every compared total is the same, or missing on both sides.
  def self.totals_equal?(live, saved)
    return false if live.nil? || saved.nil?

    COMPARED_TOTALS.all? do |key|
      a = live[key]
      b = saved[key]
      (a.nil? && b.nil?) || (!a.nil? && !b.nil? && BigDecimal(a.to_s) == BigDecimal(b.to_s))
    end
  end
end
