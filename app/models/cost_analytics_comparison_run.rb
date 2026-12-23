# frozen_string_literal: true

class CostAnalyticsComparisonRun < ApplicationRecord
  ENVIRONMENTS = CostAnalyticsComparison::ENVIRONMENTS
  SIDE_STATUSES = %w[pending running completed failed].freeze

  belongs_to :user, optional: true

  enum :status, { pending: 0, running: 1, completed: 2, failed: 3 }

  validates :team_id, inclusion: { in: FatValidation::FatEnvironment::TEAMS.keys }
  validates :staging_status, :production_status, inclusion: { in: SIDE_STATUSES }

  def side_status(environment)
    public_send("#{environment}_status")
  end

  # Groups, quarters, and timestamps for one environment, as stored by the pull.
  def details_for(environment)
    details.fetch(environment.to_s, {})
  end

  def side_quarters(environment)
    details_for(environment).values_at("baseline_quarter", "comparitor_quarter")
  end

  def groups_for(environment)
    Array(details_for(environment)["groups"])
  end

  def finished?
    completed? || failed?
  end

  def differences
    Array(summary["differences"])
  end

  def aligned_percent
    return 0 if total_cells.zero?

    (matched_cells * 100.0 / total_cells).round(1)
  end

  def file_path
    return if result_file.blank?

    path = CostAnalyticsComparison.storage_dir.join(File.basename(result_file))
    path if path.file?
  end

  def status_payload
    {
      id: id,
      status: status,
      progress_message: progress_message,
      error_message: error_message,
      team_id: team_id,
      staging_status: staging_status,
      production_status: production_status,
      total_groups: total_groups,
      total_cells: total_cells,
      matched_cells: matched_cells,
      mismatched_cells: mismatched_cells,
      staging_only_cells: staging_only_cells,
      production_only_cells: production_only_cells,
      has_file: file_path.present?,
      started_at: started_at,
      completed_at: completed_at
    }
  end
end
