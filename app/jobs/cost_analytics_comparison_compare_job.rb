# frozen_string_literal: true

class CostAnalyticsComparisonCompareJob
  include Sidekiq::Job
  sidekiq_options queue: "default", retry: false

  def perform(run_id)
    run = CostAnalyticsComparisonRun.find_by(id: run_id)
    return if run.nil? || run.finished?

    CostAnalyticsComparison::ComparisonRunner.new(run).call
  end
end
