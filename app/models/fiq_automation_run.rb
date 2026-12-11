# frozen_string_literal: true

class FiqAutomationRun < ApplicationRecord
  belongs_to :user, optional: true
  has_many :combinations, class_name: "FiqAutomationCombination", foreign_key: :run_id,
                          inverse_of: :run, dependent: :destroy

  enum :status, { pending: 0, running: 1, completed: 2, failed: 3, stopped: 4 }

  scope :in_progress, -> { where(status: [ statuses[:pending], statuses[:running] ]) }

  validates :team_id, inclusion: { in: FatValidation::FatEnvironment::TEAMS.keys }
  validates :quarter, presence: true
  validates :seed, numericality: { only_integer: true }
  validates :max_combinations, numericality: { only_integer: true, greater_than: 0, less_than_or_equal_to: FiqAutomation::MAX_COMBINATIONS_LIMIT }
  validates :mode, inclusion: { in: FiqAutomation::MODES }
  validates :row_tolerance, :total_tolerance, numericality: { greater_than_or_equal_to: 0 }
  validate :groups_are_present
  validate :strategies_are_known
  validate :base_url_is_local

  def self.in_progress?
    in_progress.exists?
  end

  def finished?
    completed? || failed? || stopped?
  end

  def in_progress?
    pending? || running?
  end

  def resumable?
    (failed? || stopped?) && !dry_run && combinations.pending.exists?
  end

  def scenarios?
    mode == "scenarios"
  end

  # The tiers this run's list is built from, in the order they run.
  def tier_names
    scenarios? ? FiqAutomation::ScenarioGenerator::TIERS : FiqAutomation::CombinationGenerator::TIERS
  end

  def refresh_status_counts!
    counts = combinations.group(:status).count
    update_columns(status_counts: counts, updated_at: Time.current)
    counts
  end

  def total_combinations
    status_counts.values.sum
  end

  def status_payload
    {
      id: id,
      status: status,
      dry_run: dry_run,
      stop_requested: stop_requested,
      progress_message: progress_message,
      error_message: error_message,
      mode: mode,
      status_counts: status_counts,
      total: total_combinations,
      started_at: started_at,
      finished_at: finished_at
    }
  end

  private

  def groups_are_present
    list = Array(groups)
    errors.add(:groups, "need at least one drug group") if list.empty? || list.any?(&:blank?)
  end

  def strategies_are_known
    list = Array(strategies)
    errors.add(:strategies, "need at least one conversion criterion") if list.empty?
    unknown = list - FiqAutomation::STRATEGIES.keys
    errors.add(:strategies, "contain unknown values: #{unknown.join(', ')}") if unknown.any?
  end

  def base_url_is_local
    FiqAutomation.assert_local_url!(base_url)
  rescue FiqAutomation::ConfigurationError => e
    errors.add(:base_url, e.message)
  end
end
