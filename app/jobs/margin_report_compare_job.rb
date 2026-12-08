# frozen_string_literal: true

class MarginReportCompareJob
  include Sidekiq::Job
  sidekiq_options queue: "default", retry: false

  def perform(run_id)
    run = MarginReportValidationRun.find_by(id: run_id)
    return if run.nil? || run.finished?

    MarginReportValidation::ComparisonRunner.new(run).call
  end
end
