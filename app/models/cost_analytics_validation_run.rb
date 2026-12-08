# frozen_string_literal: true

class CostAnalyticsValidationRun < ApplicationRecord
  FILE_KINDS = %w[margin cost result].freeze

  belongs_to :user, optional: true

  enum :status, { pending: 0, running: 1, completed: 2, failed: 3 }

  validates :team_id, inclusion: { in: FatValidation::FatEnvironment::TEAMS.keys }
  validates :environment, inclusion: { in: CostAnalyticsValidation::ENVIRONMENTS }

  def finished?
    completed? || failed?
  end

  def file_name(kind)
    raise ArgumentError, "Unknown file kind" unless FILE_KINDS.include?(kind.to_s)

    public_send("#{kind}_file")
  end

  def file_path(kind)
    name = file_name(kind)
    return if name.blank?

    path = CostAnalyticsValidation.storage_dir.join(File.basename(name))
    path if path.file?
  end

  def aligned_cells
    matched_cells + rounded_cells
  end

  def status_payload
    {
      id: id,
      status: status,
      progress_message: progress_message,
      error_message: error_message,
      team_id: team_id,
      environment: environment,
      total_groups: total_groups,
      total_cells: total_cells,
      matched_cells: matched_cells,
      rounded_cells: rounded_cells,
      mismatched_cells: mismatched_cells,
      missing_cells: missing_cells,
      files: FILE_KINDS.index_with { |kind| file_path(kind).present? },
      started_at: started_at,
      completed_at: completed_at
    }
  end
end
