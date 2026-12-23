# frozen_string_literal: true

module CostAnalyticsComparison
  # Exact, cell-by-cell comparison of the displayed Cost Analytics values.
  # Groups, tables, and rows are matched by name (never by position); columns
  # are matched by their header text. Anything present on only one side is
  # reported as such.
  class Comparator
    MATCH = "MATCH"
    MISMATCH = "MISMATCH"
    STAGING_ONLY = "STAGING_ONLY"
    PRODUCTION_ONLY = "PRODUCTION_ONLY"

    Cell = Struct.new(:group, :table, :row, :column, :staging, :production, :status, :difference, keyword_init: true) do
      def match?
        status == MATCH
      end
    end

    Row = Struct.new(:group, :table, :label, :presence, :cells, keyword_init: true) do
      def match?
        presence == :both && cells.all?(&:match?)
      end
    end

    Result = Struct.new(:rows, :staging_groups, :production_groups, :staging_quarters, :production_quarters, keyword_init: true) do
      def cells
        rows.flat_map(&:cells)
      end

      def differences
        cells.reject(&:match?)
      end

      def quarters_match?
        staging_quarters == production_quarters
      end

      def counts
        all = cells
        {
          total_groups: [ staging_groups.size, production_groups.size ].max,
          total_rows: rows.size,
          matched_rows: rows.count(&:match?),
          total_cells: all.size,
          matched_cells: all.count(&:match?),
          mismatched_cells: all.count { |cell| cell.status == MISMATCH },
          staging_only_cells: all.count { |cell| cell.status == STAGING_ONLY },
          production_only_cells: all.count { |cell| cell.status == PRODUCTION_ONLY },
          staging_only_rows: rows.count { |row| row.presence == :staging },
          production_only_rows: rows.count { |row| row.presence == :production }
        }
      end
    end

    def compare(staging:, production:)
      left = flatten(staging.fetch(:groups))
      right = flatten(production.fetch(:groups))
      keys = left.keys | right.keys

      rows = keys.map do |key|
        staging_row = left[key]
        production_row = right[key]
        presence = if staging_row && production_row then :both elsif staging_row then :staging else :production end
        columns = (staging_row&.fetch(:values, {})&.keys || []) | (production_row&.fetch(:values, {})&.keys || [])
        origin = staging_row || production_row
        cells = columns.map { |column| build_cell(origin, column, staging_row, production_row) }
        Row.new(group: origin[:group], table: origin[:table], label: origin[:label], presence: presence, cells: cells)
      end

      Result.new(
        rows: rows,
        staging_groups: staging.fetch(:groups),
        production_groups: production.fetch(:groups),
        staging_quarters: staging.fetch(:quarters),
        production_quarters: production.fetch(:quarters)
      )
    end

    def self.normalize(value)
      value.to_s.gsub(/[[:space:]]+/, " ").strip
    end

    # "$1,234.50", "-$0.61", "91%", "(1,200)" -> Float; nil when not numeric.
    def self.numeric(value)
      text = normalize(value)
      return nil if text.empty? || text == "—" || text == "-"

      negative = text.start_with?("(") && text.end_with?(")")
      cleaned = text.delete("$,%()").strip
      return nil unless cleaned.match?(/\A[-+]?\d+(\.\d+)?\z/)

      number = cleaned.to_f
      negative ? -number : number
    end

    private

    # Returns { [group, table, label, occurrence] => { group:, table:, label:, values: { column => cell } } }.
    # The first column of every row is the row label; the rest are values.
    def flatten(groups)
      Array(groups).each_with_object({}) do |group, memo|
        group_name = self.class.normalize(group["name"])
        Array(group["tables"]).each do |table|
          table_name = self.class.normalize(table["metric_key"].presence || table["metric_label"].presence || table["title"])
          rows = Array(table["rows"]).map { |row| Array(row) }
          columns = column_names(table["header_rows"], rows)
          seen = Hash.new(0)

          rows.each do |cells|
            label = self.class.normalize(cells.first)
            next if label.empty?

            seen[label.downcase] += 1
            occurrence = seen[label.downcase]
            key = [ group_name.downcase, table_name.downcase, label.downcase, occurrence ]
            display = occurrence > 1 ? "#{label} (#{occurrence})" : label
            values = columns.each_with_index.drop(1).to_h do |column, index|
              [ column, self.class.normalize(cells[index]) ]
            end
            memo[key] = { group: group_name, table: table_name, label: display, values: values }
          end
        end
      end
    end

    # Header text for each column, with the header rows joined top to bottom.
    # Duplicate names get a numbered suffix so every column is still unique.
    def column_names(header_rows, rows)
      headers = Array(header_rows).map { |row| Array(row) }
      width = ([ headers.map(&:size).max.to_i ] + rows.map(&:size)).max
      counts = Hash.new(0)
      Array.new(width) do |index|
        parts = headers.map { |row| self.class.normalize(row[index]) }.reject(&:empty?).uniq
        base = parts.empty? ? "Column #{index + 1}" : parts.join(" / ")
        counts[base] += 1
        counts[base] > 1 ? "#{base} (#{counts[base]})" : base
      end
    end

    def build_cell(origin, column, staging_row, production_row)
      in_staging = staging_row&.fetch(:values, {})&.key?(column)
      in_production = production_row&.fetch(:values, {})&.key?(column)
      staging_value = in_staging ? staging_row[:values][column] : nil
      production_value = in_production ? production_row[:values][column] : nil

      status = if in_staging && in_production
        staging_value == production_value ? MATCH : MISMATCH
      elsif in_staging
        STAGING_ONLY
      else
        PRODUCTION_ONLY
      end

      Cell.new(
        group: origin[:group],
        table: origin[:table],
        row: origin[:label],
        column: column,
        staging: staging_value,
        production: production_value,
        status: status,
        difference: difference(status, staging_value, production_value)
      )
    end

    def difference(status, staging_value, production_value)
      return unless status == MISMATCH

      left = self.class.numeric(staging_value)
      right = self.class.numeric(production_value)
      return if left.nil? || right.nil?

      (right - left).round(4)
    end
  end
end
