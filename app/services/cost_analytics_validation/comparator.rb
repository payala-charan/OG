# frozen_string_literal: true

module CostAnalyticsValidation
  # Compares each generic group's six grand totals, for both quarters, with
  # the Margin Report row of the same name in the same environment.
  class Comparator
    MATCH = "MATCH"
    ROUNDED = "ROUNDED"
    MISMATCH = "MISMATCH"
    MISSING_ON_MARGIN = "MISSING_ON_MARGIN"
    MISSING_ON_COST = "MISSING_ON_COST"

    Cell = Struct.new(:metric, :label, :quarter, :cost, :margin, :status, :difference, keyword_init: true) do
      def aligned?
        status == MATCH || status == ROUNDED
      end
    end

    Row = Struct.new(:group, :cells, :on_margin, keyword_init: true) do
      def aligned?
        on_margin && cells.all?(&:aligned?)
      end
    end

    Result = Struct.new(:rows, :margin, keyword_init: true) do
      def cells
        rows.flat_map(&:cells)
      end

      def counts
        all = cells
        {
          total_groups: rows.size,
          aligned_groups: rows.count(&:aligned?),
          total_cells: all.size,
          matched_cells: all.count { |cell| cell.status == MATCH },
          rounded_cells: all.count { |cell| cell.status == ROUNDED },
          mismatched_cells: all.count { |cell| cell.status == MISMATCH },
          missing_on_margin: all.count { |cell| cell.status == MISSING_ON_MARGIN },
          missing_on_cost: all.count { |cell| cell.status == MISSING_ON_COST },
          missing_cells: all.count { |cell| !cell.aligned? && cell.status != MISMATCH }
        }
      end

      def differences
        rows.flat_map { |row| row.cells.reject(&:aligned?).map { |cell| [ row, cell ] } }
      end
    end

    def compare(margin:, groups:)
      margin_rows = index_margin(margin)
      quarters = [ margin.baseline_quarter, margin.comparitor_quarter ]

      rows = groups.map do |group|
        margin_row = margin_rows[normalize(group.name)]
        cells = quarters.flat_map.with_index do |quarter, index|
          side = index.zero? ? "baseline" : "comparator"
          METRICS.map { |metric| build_cell(metric, quarter, side, group, margin_row, margin.headers) }
        end
        Row.new(group: group.name, cells: cells, on_margin: !margin_row.nil?)
      end

      Result.new(rows: rows, margin: margin)
    end

    private

    def index_margin(margin)
      key_index = margin.headers.index { |header| header.to_s.strip.casecmp?("MEDICATION") } || 0
      margin.rows.each_with_object({}) do |values, memo|
        label = values[key_index].to_s
        memo[normalize(label)] ||= margin.headers.zip(values).to_h
      end
    end

    def build_cell(metric, quarter, side, group, margin_row, headers)
      cost = amount(group.metrics.dig(metric[:key], side))
      header = Metrics.margin_header(headers, metric, quarter)
      margin_value = amount(margin_row && header ? margin_row[header] : nil)

      Cell.new(
        metric: metric[:key],
        label: metric[:label],
        quarter: quarter,
        cost: cost,
        margin: margin_value,
        status: status_for(cost, margin_value, margin_row, header),
        difference: Values.difference(cost, margin_value)
      )
    end

    def status_for(cost, margin_value, margin_row, header)
      return MISSING_ON_MARGIN if margin_row.nil? || header.nil?
      return MISSING_ON_COST if cost.blank?
      return MISSING_ON_MARGIN if margin_value.blank?
      return MATCH if Values.exact?(cost, margin_value)
      return ROUNDED if Values.aligns?(cost, margin_value)

      MISMATCH
    end

    def amount(value)
      text = value.to_s.strip
      return if text.empty? || text == "—" || text == "-" || text == "–"

      text
    end

    def normalize(value)
      value.to_s.gsub(/[[:space:]]+/, " ").strip.downcase
    end
  end
end
