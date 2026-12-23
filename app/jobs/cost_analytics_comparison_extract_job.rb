# frozen_string_literal: true

# Run with Sidekiq: `bundle exec sidekiq` and Redis (REDIS_URL, default redis://localhost:6379/0)
class CostAnalyticsComparisonExtractJob
  include Sidekiq::Job
  sidekiq_options queue: "default", retry: false

  def perform(run_id, environment, quarters = nil)
    run = CostAnalyticsComparisonRun.find_by(id: run_id)
    return if run.nil? || run.finished?

    CostAnalyticsComparison::ExtractionRunner.new(run, environment, quarters: quarters).call
  end
end
