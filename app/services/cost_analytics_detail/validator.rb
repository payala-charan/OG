# frozen_string_literal: true

module CostAnalyticsDetail
  # Compares one extracted Cost Analytics pull with the database figures.
  # The pull is one environment. Staging and production are validated by
  # opening each pull. Both use the FAT tables loaded in OG.
  class Validator
    GRAND_TOTAL = "GRAND TOTAL"

    def initialize(run, source: nil)
      @run = run
      @source = source
    end

    def call
      payload = build_payload
      counts = count(payload)
      @run.update!(
        validation_status: "completed",
        validation_message: summary(counts),
        validation_error: nil,
        validation_results: payload,
        pass_count: counts[:pass],
        mismatch_count: counts[:mismatch],
        missing_count: counts[:missing],
        validated_at: Time.current
      )
    rescue StandardError => error
      @run.update!(
        validation_status: "failed",
        validation_message: "Failed",
        validation_error: safe_message(error)
      )
      nil
    end

    private

    def build_payload
      quarters = quarter_list
      source = @source || DatabaseSource.new(team_id: @run.team_id, period_ids: quarters.map { |quarter| quarter[:id] })
      {
        "quarters" => quarters.map { |quarter| quarter[:label] },
        "groups" => Array(@run.details).map { |group| build_group(group, quarters, source) }
      }
    end

    def quarter_list
      [ @run.baseline_quarter, @run.comparitor_quarter ].map do |label|
        name = label.to_s.strip
        raise Error, "The pull has no quarter to validate." if name.blank?

        { label: name, id: UtilizationAnalytics::Periods.accounting_period_id(name) }
      end
    end

    def build_group(group, quarters, source)
      tables = Array(group["tables"])
      brands = brand_names(tables)
      cache = {}
      brand_rows = brands.map do |name|
        calculations = quarters.map do |quarter|
          cache[[ norm(name), quarter[:id] ]] ||= source.measure(group: group["name"], brand: name, period_id: quarter[:id])
        end
        row_for(name, false, quarters, calculations, tables)
      end
      totals = quarters.map { |quarter| Formulas.total(brands.map { |name| cache[[ norm(name), quarter[:id] ]] }) }
      {
        "name" => group["name"].to_s,
        "url" => group["url"].to_s,
        "error" => group["error"],
        "rows" => brand_rows + [ row_for("Grand Total", true, quarters, totals, tables) ]
      }
    end

    def brand_names(tables)
      seen = {}
      tables.each do |table|
        Array(table["rows"]).each do |row|
          name = Array(row).first.to_s
          key = norm(name)
          next if key.blank? || key == GRAND_TOTAL || seen[key]

          seen[key] = name.strip
        end
      end
      seen.values
    end

    def row_for(name, grand_total, quarters, calculations, tables)
      {
        "name" => name,
        "grand_total" => grand_total,
        "quarters" => quarters.zip(calculations).map do |quarter, calculation|
          {
            "label" => quarter[:label],
            "metrics" => Formulas::DISPLAY_ORDER.map do |key|
              compare(key, extracted_value(tables, key, name, quarter[:label]), calculation.metrics[key])
            end
          }
        end
      }
    end

    def extracted_value(tables, metric_key, brand, quarter_label)
      table = tables.find { |item| item["metric_key"] == metric_key }
      return [ nil, "This table was not extracted." ] if table.nil?

      headers = column_headers(table, quarter_label)
      index = headers.index { |header| quarter_match?(header, quarter_label) }
      return [ nil, "The #{quarter_label} column was not on this table." ] if index.nil?

      row = Array(table["rows"]).find { |cells| norm(Array(cells).first) == norm(brand) }
      return [ nil, "This brand row was not on this table." ] if row.nil?

      [ Array(row)[index].to_s, nil ]
    end

    def column_headers(table, quarter_label)
      rows = Array(table["header_rows"])
      matched = rows.find { |row| Array(row).any? { |cell| quarter_match?(cell, quarter_label) } }
      Array(matched || rows.last)
    end

    def quarter_match?(header, quarter_label)
      CostAnalyticsValidation.quarter_token(header) == CostAnalyticsValidation.quarter_token(quarter_label)
    end

    def compare(key, extracted_pair, calculated)
      extracted, extracted_error = extracted_pair
      database_error = calculated[:error]
      database = calculated[:value]
      base = {
        "key" => key,
        "label" => Formulas::LABELS.fetch(key),
        "extracted" => extracted.to_s,
        "database" => format_value(key, database),
        "message" => nil
      }
      if database_error.present?
        return base.merge("status" => "missing", "database" => nil, "message" => database_error)
      end
      if extracted_error.present?
        return base.merge("status" => "missing", "message" => extracted_error)
      end
      if blank_extracted?(extracted)
        return base.merge("status" => "missing", "message" => "Extracted value is blank.")
      end

      shown = CostAnalyticsValidation::Values.decimal(extracted)
      if shown.nil?
        return base.merge("status" => "missing", "message" => "Extracted value is not a number.")
      end

      difference = (shown - database).round(Formulas::SCALE, Formulas::MODE)
      if difference.zero?
        base.merge("status" => "pass")
      else
        base.merge("status" => "mismatch", "message" => "Difference #{format_value(key, difference)}")
      end
    end

    def blank_extracted?(value)
      text = value.to_s.strip
      text.blank? || text == "—" || text == "-" || text == "–"
    end

    def format_value(key, value)
      return if value.nil?

      sign = value.negative? ? "-" : ""
      number = delimited(value.abs)
      body = case key
             when "margin_percent" then "#{number}%"
             when "total_units" then number
             else "$#{number}"
             end
      "#{sign}#{body}"
    end

    def delimited(value)
      whole, fraction = format("%.2f", value.abs).split(".")
      grouped = whole.reverse.gsub(/(\d{3})(?=\d)/, "\\1,").reverse
      "#{grouped}.#{fraction}"
    end

    def count(payload)
      counts = { pass: 0, mismatch: 0, missing: 0 }
      Array(payload["groups"]).each do |group|
        Array(group["rows"]).each do |row|
          Array(row["quarters"]).each do |quarter|
            Array(quarter["metrics"]).each do |metric|
              counts[metric["status"].to_sym] += 1 if counts.key?(metric["status"].to_sym)
            end
          end
        end
      end
      counts
    end

    def summary(counts)
      "#{counts[:pass]} pass, #{counts[:mismatch]} mismatch, #{counts[:missing]} missing"
    end

    def norm(value)
      value.to_s.gsub(/[[:space:]]+/, " ").strip.upcase
    end

    def safe_message(error)
      text = "#{error.class.name.demodulize}: #{error.message}"
      FatValidation::FatEnvironment.secret_values.each { |secret| text = text.gsub(secret, "[filtered]") }
      text.truncate(500)
    end
  end
end
