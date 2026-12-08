# frozen_string_literal: true

module CostAnalyticsValidation
  # Turns the six on-screen grand-total tables into the metric hash the
  # comparison reads, and finds the matching Margin Report column.
  module Metrics
    EXCLUDED_MARGIN = /projected|difference|impact|blended|version/i

    module_function

    def cost_key(title)
      name = title.to_s.gsub(/[[:space:]]+/, " ").strip
      name = name.sub(/\Aquarterly\s*-\s*/i, "").sub(/\s+export\b.*\z/i, "").strip
      METRICS.find { |metric| name.match?(metric[:cost]) }&.fetch(:key)
    end

    def from_tables(tables, baseline:, comparator:)
      Array(tables).each_with_object({}) do |table, metrics|
        key = cost_key(table["title"] || table[:title])
        next unless key

        headers = Array(table["headers"] || table[:headers])
        cells = Array(table["cells"] || table[:cells])
        metrics[key] = {
          "baseline" => value_at(headers, cells, baseline),
          "comparator" => value_at(headers, cells, comparator)
        }
      end
    end

    def complete?(metrics)
      METRICS.all? do |metric|
        values = metrics[metric[:key]] || {}
        values["baseline"].present? && values["comparator"].present?
      end
    end

    def margin_header(headers, metric, quarter)
      token = CostAnalyticsValidation.quarter_token(quarter)
      return if token.blank?

      headers.find do |header|
        name = header.to_s.downcase.gsub(/[[:space:]]+/, " ").strip
        next false if name.match?(EXCLUDED_MARGIN)
        next false unless name.include?(token)

        name.match?(metric[:margin])
      end
    end

    def value_at(headers, cells, quarter)
      wanted = quarter.to_s.gsub(/[[:space:]]+/, " ").strip
      token = CostAnalyticsValidation.quarter_token(wanted)
      index = headers.index do |header|
        text = header.to_s.gsub(/[[:space:]]+/, " ").strip
        text.casecmp?(wanted) || CostAnalyticsValidation.quarter_token(text) == token
      end
      return if index.nil?

      cells[index].to_s.strip.presence
    end
  end
end
