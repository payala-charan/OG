# frozen_string_literal: true

class CostAnalyticsDetailValidationJob
  include Sidekiq::Job
  sidekiq_options queue: "default", retry: false

  def perform(run_id)
    run = CostAnalyticsDetailRun.find_by(id: run_id)
    return if run.nil? || !run.completed? || run.validation_status == "running"

    run.update!(validation_status: "running", validation_message: "Reading the database", validation_error: nil)
    CostAnalyticsDetail::Validator.new(run).call
  end
end
