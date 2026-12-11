# frozen_string_literal: true

# The AI review of a finished scenario run (FiqAutomation::AiReview).
class FiqAutomationReviewJob
  include Sidekiq::Job
  sidekiq_options queue: "default", retry: false

  def perform(run_id)
    run = FiqAutomationRun.find_by(id: run_id)
    return if run.nil? || !run.scenarios?

    FiqAutomation::AiReview.new(run).call
  end
end
