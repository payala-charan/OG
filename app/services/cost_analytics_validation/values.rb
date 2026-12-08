# frozen_string_literal: true

require "bigdecimal"

module CostAnalyticsValidation
  # Parses the text both screens show ("-$40,559", "66,480.00", "-59.92%")
  # and decides whether the Cost Analytics figure is the Margin Report figure.
  module Values
    TOLERANCE = BigDecimal("0.005")

    module_function

    def decimal(value)
      text = value.to_s.gsub(/[[:space:]]+/, " ").strip
      return if text.empty? || text == "—" || text == "-" || text == "–"

      negative = text.start_with?("(") && text.end_with?(")")
      cleaned = text.delete("$,%() ").strip
      return unless cleaned.match?(/\A[-+]?\d+(\.\d+)?\z/)

      number = BigDecimal(cleaned)
      negative && !number.negative? ? -number : number
    end

    def scale(value)
      cleaned = value.to_s.delete("$,%() ,")
      return unless cleaned.match?(/\A[-+]?\d+(\.\d+)?\z/)

      cleaned.include?(".") ? cleaned.split(".", 2).last.length : 0
    end

    def exact?(cost_display, margin_display)
      cost = decimal(cost_display)
      margin = decimal(margin_display)
      return false if cost.nil? || margin.nil?

      (cost - margin).abs <= TOLERANCE
    end

    def aligns?(cost_display, margin_display)
      cost = decimal(cost_display)
      margin = decimal(margin_display)
      places = scale(margin_display)
      return false if cost.nil? || margin.nil? || places.nil?

      [ BigDecimal::ROUND_HALF_UP, BigDecimal::ROUND_HALF_EVEN ].any? do |mode|
        cost.round(places, mode) == margin.round(places, mode)
      end
    end

    def difference(cost_display, margin_display)
      cost = decimal(cost_display)
      margin = decimal(margin_display)
      return if cost.nil? || margin.nil?

      (cost - margin).round(4).to_f
    end
  end
end
