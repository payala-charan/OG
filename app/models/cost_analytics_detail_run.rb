# frozen_string_literal: true

class CostAnalyticsDetailRun < ApplicationRecord
  belongs_to :user, optional: true

  enum :status, { pending: 0, running: 1, completed: 2, failed: 3 }

  validates :team_id, inclusion: { in: FatValidation::FatEnvironment::TEAMS.keys }
  validates :environment, inclusion: { in: CostAnalyticsValidation::ENVIRONMENTS }

  def finished?
    completed? || failed?
  end

  def validation_in_progress?
    validation_status.in?(%w[pending running])
  end

  def validation_completed?
    validation_status == "completed"
  end

  def status_payload
    {
      id: id,
      status: status,
      progress_message: progress_message,
      error_message: error_message,
      team_id: team_id,
      environment: environment,
      baseline_quarter: baseline_quarter,
      comparitor_quarter: comparitor_quarter,
      total_groups: total_groups,
      total_tables: total_tables,
      validation_status: validation_status,
      validation_message: validation_message,
      validation_error: validation_error,
      pass_count: pass_count,
      mismatch_count: mismatch_count,
      missing_count: missing_count,
      started_at: started_at,
      completed_at: completed_at,
      validated_at: validated_at
    }
  end
end
