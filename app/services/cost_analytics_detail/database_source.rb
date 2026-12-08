# frozen_string_literal: true

module CostAnalyticsDetail
  # Loads one team's quarters from the FAT tables copied into OG and returns
  # the six Cost Analytics figures for a generic group and brand.
  #
  # Utilization rows are Outpatient with no category. Purchase rows are every
  # wholesaler type, including zero invoice price and zero quantity ordered.
  # Quantity is quantity_ordered. Package size is resolved by PackageSizes.
  class DatabaseSource
    GROUP_SQL = "UPPER(BTRIM(generic_name_group))"
    BRAND_SQL = "UPPER(BTRIM(extracted_brand_name))"

    def initialize(team_id:, period_ids:)
      @team_id = team_id.to_s
      @period_ids = Array(period_ids).map(&:to_i).uniq
      @utilization = load_utilization
      @purchases = load_purchases
      @packages = PackageSizes.new(load_prices)
    end

    def measure(group:, brand:, period_id:)
      util = @utilization[[ norm(group), norm(brand), period_id.to_i ]]
      lines = @purchases[[ norm(group), norm(brand), period_id.to_i ]] || []
      units_error, units = utilization_amount(util, :units, :units_missing, "cms_total_units")
      reimb_error, reimbursement = utilization_amount(util, :reimbursement, :reimbursement_missing, "actual_reimbursement")
      purchase_error, invoice_total, billing_total = self.class.purchase_totals(lines, @packages)

      Formulas.brand(
        units: units,
        units_error: units_error,
        reimbursement: reimbursement,
        reimbursement_error: reimb_error,
        invoice_total: invoice_total,
        billing_total: billing_total,
        purchase_error: purchase_error
      )
    end

    def self.purchase_totals(lines, packages)
      if lines.empty?
        return [ "No purchase lines were found.", nil, nil ]
      end

      invoice = Formulas::ZERO
      billing = Formulas::ZERO
      lines.each do |line|
        ndc = line[:ndc].to_s.strip
        return [ "A purchase line has no NDC.", nil, nil ] if ndc.blank?
        return [ "Invoice price is nil for NDC #{ndc}.", nil, nil ] if line[:price].nil?
        return [ "Quantity ordered is nil for NDC #{ndc}.", nil, nil ] if line[:quantity].nil?

        package_size = packages.size_for(ndc)
        case package_size
        when :missing
          return [ "No billing unit per package size was found for NDC #{ndc}.", nil, nil ]
        when :multiple
          return [ "Multiple billing unit per package sizes were found for NDC #{ndc}.", nil, nil ]
        end

        quantity = Formulas.decimal(line[:quantity])
        invoice += Formulas.decimal(line[:price]) * quantity
        billing += Formulas.decimal(package_size) * quantity
      end
      [ nil, invoice, billing ]
    end

    private

    def load_utilization
      rows = UtilizationAnalytics::Tables.utilization_reports
        .where(team_id: @team_id, accounting_period_id: @period_ids, category: nil)
        .where("LOWER(BTRIM(charge_class)) = ?", "outpatient")
        .group(Arel.sql(GROUP_SQL), Arel.sql(BRAND_SQL), :accounting_period_id)
        .pluck(
          Arel.sql(GROUP_SQL),
          Arel.sql(BRAND_SQL),
          :accounting_period_id,
          Arel.sql("SUM(cms_total_units)"),
          Arel.sql("SUM(actual_reimbursement)"),
          Arel.sql("COUNT(*)"),
          Arel.sql("COUNT(cms_total_units)"),
          Arel.sql("COUNT(actual_reimbursement)")
        )
      rows.each_with_object({}) do |(group, brand, period_id, units, reimbursement, count, units_count, reimb_count), indexed|
        next if group.blank? || brand.blank?

        indexed[[ norm(group), norm(brand), period_id.to_i ]] = {
          units: units,
          reimbursement: reimbursement,
          count: count.to_i,
          units_missing: count.to_i - units_count.to_i,
          reimbursement_missing: count.to_i - reimb_count.to_i
        }
      end
    end

    def load_purchases
      rows = UtilizationAnalytics::Tables.purchase_histories
        .where(team_id: @team_id, accounting_period_id: @period_ids)
        .pluck(:generic_name_group, :brand_name, :accounting_period_id, :invoice_price, :quantity_ordered, :ndc_product_id)
      rows.each_with_object(Hash.new { |hash, key| hash[key] = [] }) do |(group, brand, period_id, price, quantity, ndc), indexed|
        next if group.blank? || brand.blank?

        indexed[[ norm(group), norm(brand), period_id.to_i ]] << { price: price, quantity: quantity, ndc: ndc }
      end
    end

    def load_prices
      UtilizationAnalytics::Tables.new_biosimilar_prices
        .where(team_id: @team_id)
        .pluck(:ndc_code, :alternate_ndc_code, :other_ndc_codes, :billing_unit_per_package_size)
    end

    def utilization_amount(row, value_key, missing_key, column)
      if row.nil?
        return [ "No utilization rows were found.", nil ]
      end
      missing = row[missing_key].to_i
      if missing.positive?
        return [ "#{column} is nil on #{missing} utilization #{'row'.pluralize(missing)}.", nil ]
      end

      [ nil, row[value_key] ]
    end

    def norm(value)
      value.to_s.gsub(/[[:space:]]+/, " ").strip.upcase
    end
  end
end
