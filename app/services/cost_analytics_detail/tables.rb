# frozen_string_literal: true

module CostAnalyticsDetail
  # Turns the raw table payload from the browser into the rows that are stored
  # and shown. Cell text is kept exactly as displayed on the screen.
  module Tables
    module_function

    def build(raw_tables)
      tables = Array(raw_tables).map do |table|
        title = table["title"].to_s.gsub(/[[:space:]]+/, " ").strip
        key = CostAnalyticsValidation::Metrics.cost_key(title)
        {
          "title" => title,
          "metric_key" => key,
          "metric_label" => CostAnalyticsDetail.metric_label(key) || title.presence || "Unnamed table",
          "header_rows" => matrix(table["header_rows"]),
          "rows" => matrix(table["rows"]),
          "grand_total_row" => grand_total_index(table["rows"])
        }
      end

      tables.each_with_index
            .sort_by { |table, index| [ CostAnalyticsDetail.metric_order(table["metric_key"]), index ] }
            .map(&:first)
    end

    def matrix(rows)
      Array(rows).map { |row| Array(row).map { |cell| cell.to_s.gsub(/[[:space:]]+/, " ").strip } }
    end

    def grand_total_index(rows)
      Array(rows).index { |row| Array(row).first.to_s.strip == CostAnalyticsDetail::GRAND_TOTAL_LABEL }
    end
  end
end
