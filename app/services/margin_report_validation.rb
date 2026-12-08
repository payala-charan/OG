# frozen_string_literal: true

# Compares the FAT Margin Report screen between staging and production for one
# team. Both environments are opened read-only; the only form submitted is login.
module MarginReportValidation
  class Error < StandardError; end
  class MissingReportError < Error; end
  class EmptyReportError < Error; end

  ENVIRONMENTS = %w[staging production].freeze
  KEY_COLUMN = "MEDICATION"

  def self.storage_dir
    Rails.root.join(ENV.fetch("MARGIN_REPORT_VALIDATIONS_DIR", "app/validations/Margin Reports"))
  end
end
