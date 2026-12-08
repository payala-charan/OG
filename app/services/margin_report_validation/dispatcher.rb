# frozen_string_literal: true

require "sidekiq/api"

module MarginReportValidation
  # Single place that hands work to Sidekiq, so runners and tests share it.
  module Dispatcher
    module_function

    def start(run)
      ENVIRONMENTS.each { |environment| extract(run, environment) }
    end

    def extract(run, environment, quarters: nil)
      MarginReportExtractJob.perform_async(run.id, environment, quarters&.compact.presence)
    end

    def compare(run)
      MarginReportCompareJob.perform_async(run.id)
    end

    def worker_running?
      Sidekiq::ProcessSet.new.size.positive?
    rescue StandardError
      false
    end
  end
end
