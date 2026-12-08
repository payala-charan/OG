# frozen_string_literal: true

module MarginReportValidation
  # Cell-by-cell comparison of two Margin Report tables. Rows are matched by
  # medication name (never by position) and columns by header, so a reordered
  # or extra row/column is reported as such instead of shifting every cell.
  class Comparator
    MATCH = "MATCH"
    MISMATCH = "MISMATCH"
    STAGING_ONLY = "STAGING_ONLY"
    PRODUCTION_ONLY = "PRODUCTION_ONLY"

    Cell = Struct.new(:column, :staging, :production, :status, :difference, keyword_init: true) do
      def match?
        status == MATCH
      end
    end

    Row = Struct.new(:label, :presence, :cells, keyword_init: true) do
      def match?
        presence == :both && cells.all?(&:match?)
      end
    end

    Column = Struct.new(:name, :presence, keyword_init: true)

    Result = Struct.new(:columns, :rows, :staging, :production, keyword_init: true) do
      def cells
        rows.flat_map(&:cells)
      end

      def counts
        all = cells
        {
          total_rows: rows.size,
          matched_rows: rows.count(&:match?),
          total_cells: all.size,
          matched_cells: all.count(&:match?),
          mismatched_cells: all.count { |cell| cell.status == MISMATCH },
          staging_only_cells: all.count { |cell| cell.status == STAGING_ONLY },
          production_only_cells: all.count { |cell| cell.status == PRODUCTION_ONLY },
          staging_only_rows: rows.count { |row| row.presence == :staging },
          production_only_rows: rows.count { |row| row.presence == :production },
          staging_only_columns: columns.count { |column| column.presence == :staging },
          production_only_columns: columns.count { |column| column.presence == :production }
        }
      end

      def differences
        rows.flat_map { |row| row.cells.reject(&:match?).map { |cell| [ row, cell ] } }
      end

      def quarters_match?
        staging.quarters == production.quarters
      end
    end

    def compare(staging:, production:)
      columns = merge_columns(staging.headers, production.headers)
      staging_rows = keyed_rows(staging)
      production_rows = keyed_rows(production)
      keys = staging_rows.keys | production_rows.keys

      rows = keys.map do |key|
        left = staging_rows[key]
        right = production_rows[key]
        presence = if left && right then :both elsif left then :staging else :production end
        label = (left || right)[:label]
        cells = columns.map { |column| build_cell(column, left, right) }
        Row.new(label: label, presence: presence, cells: cells)
      end

      Result.new(columns: columns, rows: rows, staging: staging, production: production)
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

    def merge_columns(staging_headers, production_headers)
      (staging_headers | production_headers).map do |name|
        presence = if staging_headers.include?(name) && production_headers.include?(name)
          :both
        elsif staging_headers.include?(name)
          :staging
        else
          :production
        end
        Column.new(name: name, presence: presence)
      end
    end

    def keyed_rows(table)
      key_index = table.headers.index { |header| self.class.normalize(header).casecmp?(KEY_COLUMN) } || 0
      seen = Hash.new(0)
      table.rows.each_with_object({}) do |values, memo|
        label = self.class.normalize(values[key_index])
        base = label.downcase
        seen[base] += 1
        key = seen[base] > 1 ? "#{base}##{seen[base]}" : base
        display = seen[base] > 1 ? "#{label} (#{seen[base]})" : label
        memo[key] = { label: display, values: table.headers.zip(values).to_h }
      end
    end

    def build_cell(column, left, right)
      staging_value = left && left[:values].key?(column.name) ? left[:values][column.name] : nil
      production_value = right && right[:values].key?(column.name) ? right[:values][column.name] : nil

      status = if staging_value.nil? && production_value.nil?
        column.presence == :production ? PRODUCTION_ONLY : STAGING_ONLY
      elsif production_value.nil?
        STAGING_ONLY
      elsif staging_value.nil?
        PRODUCTION_ONLY
      elsif self.class.normalize(staging_value) == self.class.normalize(production_value)
        MATCH
      else
        MISMATCH
      end

      Cell.new(
        column: column.name,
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
