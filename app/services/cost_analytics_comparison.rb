# frozen_string_literal: true

require "sidekiq/api"

# Pulls the Cost Analytics detail (every grand-total row of every generic
# group) from staging and production at the same time, then compares every
# displayed cell. Both environments are opened read-only; the only form
# submitted is login.
module CostAnalyticsComparison
  class Error < StandardError; end

  ENVIRONMENTS = %w[staging production].freeze

  def self.storage_dir
    Rails.root.join(ENV.fetch("COST_ANALYTICS_COMPARISONS_DIR", "app/validations/Cost Analytics Comparison"))
  end

  # Queues one extraction per environment so they run at the same time.
  def self.start(run)
    ENVIRONMENTS.each { |environment| extract(run, environment) }
  end

  def self.extract(run, environment, quarters: nil)
    CostAnalyticsComparisonExtractJob.perform_async(run.id, environment, quarters&.compact.presence)
  end

  def self.compare(run)
    CostAnalyticsComparisonCompareJob.perform_async(run.id)
  end

  def self.worker_running?
    Sidekiq::ProcessSet.new.size.positive?
  rescue StandardError
    false
  end
end
