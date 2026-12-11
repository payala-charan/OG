# frozen_string_literal: true

# Run with Sidekiq: `bundle exec sidekiq` and Redis (REDIS_URL, default redis://localhost:6379/0)
class FiqAutomationJob
  include Sidekiq::Job
  sidekiq_options queue: "default", retry: false

  def perform(run_id)
    run = FiqAutomationRun.find_by(id: run_id)
    return if run.nil? || run.finished?

    FiqAutomation.runner_for(run).new(run).call
  end
end
