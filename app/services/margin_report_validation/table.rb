# frozen_string_literal: true

module MarginReportValidation
  # One environment's Margin Report: unique column names plus display text per cell.
  Table = Struct.new(:environment, :headers, :rows, :baseline_quarter, :comparitor_quarter, :url, :extracted_at, keyword_init: true) do
    def quarters
      [ baseline_quarter, comparitor_quarter ]
    end

    def self.unique_headers(columns)
      counts = columns.map { |column| column[:name] }.tally
      columns.map do |column|
        name = column[:name].to_s
        group = column[:group].to_s
        counts[name] > 1 && group.present? && group != name ? "#{name} (#{group})" : name
      end
    end
  end
end
