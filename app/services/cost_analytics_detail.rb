# frozen_string_literal: true

# Reads every row of the six Cost Analytics grand-total tables for every
# generic group in one FAT environment and keeps the values as displayed.
# Nothing is compared; the values are shown in OG for review.
module CostAnalyticsDetail
  class Error < StandardError; end
  class MissingReportError < Error; end
  class EmptyReportError < Error; end

  GRAND_TOTAL_LABEL = "Grand Total"

  # Keeps the tables in the order of CostAnalyticsValidation::METRICS.
  # Tables whose title does not match a metric are kept after them.
  def self.metric_order(key)
    index = CostAnalyticsValidation::METRICS.index { |metric| metric[:key] == key }
    index || CostAnalyticsValidation::METRICS.size
  end

  def self.metric_label(key)
    CostAnalyticsValidation::METRICS.find { |metric| metric[:key] == key }&.fetch(:label)
  end
end
