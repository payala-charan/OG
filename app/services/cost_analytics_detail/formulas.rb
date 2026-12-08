# frozen_string_literal: true

module CostAnalyticsDetail
  # The six Cost Analytics figures for one brand and one quarter.
  #
  # Total units and reimbursement come from UtilizationReport. Product cost
  # per unit is invoice quantity divided by billing quantity, rounded to cents
  # before it is used again. Total product cost, margin, margin per unit, and
  # margin percent are calculated from those rounded figures. A missing input
  # stays an error. It is never replaced with zero.
  module Formulas
    SCALE = 2
    MODE = BigDecimal::ROUND_HALF_UP
    ZERO = BigDecimal("0")

    DISPLAY_ORDER = %w[
      total_units
      product_cost_per_unit
      drug_spend
      total_margin
      margin_per_unit
      margin_percent
    ].freeze

    LABELS = {
      "total_units" => "Quarterly Total Units",
      "product_cost_per_unit" => "Quarterly Product Cost Per Unit",
      "drug_spend" => "Quarterly Total Product Cost",
      "total_margin" => "Quarterly Total Margin",
      "margin_per_unit" => "Quarterly Margin Per Unit",
      "margin_percent" => "Quarterly Margin % of Cost"
    }.freeze

    Calculation = Struct.new(
      :units, :units_error,
      :reimbursement, :reimbursement_error,
      :invoice_total, :billing_total, :purchase_error,
      :product_cost, :product_error,
      :margin, :margin_error,
      :metrics,
      keyword_init: true
    )

    module_function

    def brand(units:, units_error:, reimbursement:, reimbursement_error:, invoice_total:, billing_total:, purchase_error:)
      units_value = round_amount(units)
      units_problem = units_error || (units.nil? ? "Total units are missing." : nil)
      reimb_value = round_amount(reimbursement)
      reimb_problem = reimbursement_error || (reimbursement.nil? ? "Actual reimbursement is missing." : nil)

      cpu_problem = purchase_error
      cpu = nil
      if cpu_problem.nil?
        cpu, cpu_problem = ratio(invoice_total, billing_total, zero_message: "Total billing quantity is zero.")
      end

      product, product_problem = multiply(cpu, units_value, cpu_problem, units_problem)
      margin, margin_problem = subtract(reimb_value, product, reimb_problem, product_problem)
      per_unit, per_unit_problem = divide(margin, units_value, margin_problem, units_problem, zero_message: "Total units are zero.")
      percent, percent_problem = percent_of(margin, product, margin_problem, product_problem)

      Calculation.new(
        units: units_problem ? nil : units_value,
        units_error: units_problem,
        reimbursement: reimb_problem ? nil : reimb_value,
        reimbursement_error: reimb_problem,
        invoice_total: purchase_error ? nil : invoice_total,
        billing_total: purchase_error ? nil : billing_total,
        purchase_error: purchase_error,
        product_cost: product,
        product_error: product_problem,
        margin: margin,
        margin_error: margin_problem,
        metrics: {
          "total_units" => metric(units_value, units_problem),
          "product_cost_per_unit" => metric(cpu, cpu_problem),
          "drug_spend" => metric(product, product_problem),
          "total_margin" => metric(margin, margin_problem),
          "margin_per_unit" => metric(per_unit, per_unit_problem),
          "margin_percent" => metric(percent, percent_problem)
        }
      )
    end

    # Units, total product cost, and total margin are sums of the brand
    # figures. The three rates are recalculated from those summed totals.
    # A sum of cost-per-unit or margin-percent rows is not the grand total
    # the screen shows. Any brand error blocks that total instead of
    # dropping the brand or treating it as zero.
    def total(calculations)
      calculations = Array(calculations)
      if calculations.empty?
        return failed_total("No brand rows to total.")
      end

      units, units_problem = sum_field(calculations, :units, :units_error)
      reimb, reimb_problem = sum_field(calculations, :reimbursement, :reimbursement_error)
      invoice, invoice_problem = sum_field(calculations, :invoice_total, :purchase_error)
      billing, billing_problem = sum_field(calculations, :billing_total, :purchase_error)
      product, product_problem = sum_field(calculations, :product_cost, :product_error)
      margin, margin_problem = sum_field(calculations, :margin, :margin_error)

      cpu_problem = invoice_problem || billing_problem
      cpu = nil
      if cpu_problem.nil?
        cpu, cpu_problem = ratio(invoice, billing, zero_message: "Total billing quantity is zero.")
      end

      per_unit, per_unit_problem = divide(margin, units, margin_problem, units_problem, zero_message: "Total units are zero.")
      percent, percent_problem = percent_of(margin, product, margin_problem, product_problem)

      Calculation.new(
        units: units, units_error: units_problem,
        reimbursement: reimb, reimbursement_error: reimb_problem,
        invoice_total: invoice, billing_total: billing, purchase_error: cpu_problem && (invoice_problem || billing_problem),
        product_cost: product, product_error: product_problem,
        margin: margin, margin_error: margin_problem,
        metrics: {
          "total_units" => metric(units, units_problem),
          "product_cost_per_unit" => metric(cpu, cpu_problem),
          "drug_spend" => metric(product, product_problem),
          "total_margin" => metric(margin, margin_problem),
          "margin_per_unit" => metric(per_unit, per_unit_problem),
          "margin_percent" => metric(percent, percent_problem)
        }
      )
    end

    def decimal(value)
      return if value.nil?

      text = value.is_a?(Float) ? format("%.8f", value) : value.to_s
      BigDecimal(text)
    end

    def round_amount(value)
      decimal(value)&.round(SCALE, MODE)
    end

    def metric(value, error)
      { value: error ? nil : value, error: error }
    end

    def ratio(numerator, denominator, zero_message:)
      left = decimal(numerator)
      right = decimal(denominator)
      if left.nil? || right.nil?
        return [ nil, "Purchase totals are missing." ]
      end
      return [ nil, zero_message ] if right.zero?

      [ (left / right).round(SCALE, MODE), nil ]
    end

    def multiply(left, right, left_error, right_error)
      return [ nil, left_error || right_error ] if left_error || right_error

      left = decimal(left)
      right = decimal(right)
      return [ nil, "Product cost inputs are missing." ] if left.nil? || right.nil?

      [ (left * right).round(SCALE, MODE), nil ]
    end

    def subtract(left, right, left_error, right_error)
      return [ nil, left_error || right_error ] if left_error || right_error

      left = decimal(left)
      right = decimal(right)
      return [ nil, "Margin inputs are missing." ] if left.nil? || right.nil?

      [ (left - right).round(SCALE, MODE), nil ]
    end

    def divide(numerator, denominator, numerator_error, denominator_error, zero_message:)
      return [ nil, numerator_error || denominator_error ] if numerator_error || denominator_error

      numerator = decimal(numerator)
      denominator = decimal(denominator)
      return [ nil, "Division inputs are missing." ] if numerator.nil? || denominator.nil?
      return [ nil, zero_message ] if denominator.zero?

      [ (numerator / denominator).round(SCALE, MODE), nil ]
    end

    def percent_of(margin, product, margin_error, product_error)
      return [ nil, margin_error || product_error ] if margin_error || product_error

      margin = decimal(margin)
      product = decimal(product)
      return [ nil, "Total product cost is zero." ] if margin.nil? || product.nil? || product.zero?

      [ (margin / product * 100).round(SCALE, MODE), nil ]
    end

    def sum_field(calculations, value_name, error_name)
      values = []
      calculations.each do |calculation|
        error = calculation.public_send(error_name)
        return [ nil, error ] if error.present?

        value = calculation.public_send(value_name)
        return [ nil, "A brand value is missing." ] if value.nil?

        values << value
      end
      [ values.sum(ZERO), nil ]
    end

    def failed_total(message)
      metrics = DISPLAY_ORDER.to_h { |key| [ key, metric(nil, message) ] }
      Calculation.new(metrics: metrics, units_error: message, reimbursement_error: message, purchase_error: message, product_error: message, margin_error: message)
    end
  end
end
