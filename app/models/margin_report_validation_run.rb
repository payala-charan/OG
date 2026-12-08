# frozen_string_literal: true

class MarginReportValidationRun < ApplicationRecord
  ENVIRONMENTS = MarginReportValidation::ENVIRONMENTS
  SIDE_STATUSES = %w[pending running completed failed].freeze
  FILE_KINDS = %w[staging production result].freeze

  belongs_to :user, optional: true

  enum :status, { pending: 0, running: 1, completed: 2, failed: 3 }

  validates :team_id, inclusion: { in: FatValidation::FatEnvironment::TEAMS.keys }
  validates :staging_status, :production_status, inclusion: { in: SIDE_STATUSES }

  def side_status(environment)
    public_send("#{environment}_status")
  end

  def details_for(environment)
    extraction_details.fetch(environment.to_s, {})
  end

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

    path = MarginReportValidation.storage_dir.join(File.basename(name))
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
      total_rows: total_rows,
      total_cells: total_cells,
      matched_cells: matched_cells,
      mismatched_cells: mismatched_cells,
      staging_only_rows: staging_only_rows,
      production_only_rows: production_only_rows,
      files: FILE_KINDS.index_with { |kind| file_path(kind).present? },
      started_at: started_at,
      completed_at: completed_at
    }
  end
end
