# frozen_string_literal: true

class TransferFatTablesRun24 < ActiveRecord::Migration[8.0]
  def change
    create_table :purchase_histories do |t|
      t.string "wholesaler_purchase_type"
      t.string "wholesaler_account_attribute"
      t.date "order_date"
      t.string "invoice_number"
      t.date "invoice_date"
      t.string "month"
      t.string "ndc_product_id"
      t.string "brand_name"
      t.string "strength"
      t.float "package_size"
      t.integer "package_quantity"
      t.float "invoice_price"
      t.float "wholesaler_invoice_wac"
      t.integer "quantity_ordered"
      t.integer "wholesaler_account_cost_units"
      t.float "wholesaler_account_cost_spend"
      t.integer "total_quantity_ordered"
      t.float "last_price_paid"
      t.date "last_price_paid_date"
      t.datetime "created_at", null: false
      t.datetime "updated_at", null: false
      t.string "generic_name_group"
      t.string "cms_payment_per_unit"
      t.string "price_without_cost_dist_minus"
      t.string "extracted_strength"
      t.string "gpo_price_without_cost_dist_minus"
      t.string "health_system"
      t.string "data_month"
      t.string "quarter"
      t.integer "accounting_period_id"
      t.string "team_id"
      t.string "category"
      t.index ["brand_name"], name: "index_purchase_histories_on_brand_name"
      t.index ["generic_name_group"], name: "index_purchase_histories_on_generic_name_group"
      t.index ["invoice_date"], name: "index_purchase_histories_on_invoice_date"
      t.index ["team_id", "accounting_period_id", "data_month"], name: "idx_purchases_team_period_data_month"
      t.index ["team_id", "accounting_period_id", "wholesaler_purchase_type"], name: "idx_purchase_histories_team_period_type"
      t.index ["team_id", "accounting_period_id"], name: "idx_purchases_team_period_uncategorized", where: "(category IS NULL)"
      t.index ["team_id", "generic_name_group", "invoice_date"], name: "idx_purchases_team_group_invoice_date"
      t.index ["team_id"], name: "index_purchase_histories_on_team_id"
      t.index ["wholesaler_purchase_type"], name: "index_purchase_histories_on_wholesaler_purchase_type"
    end

    create_table :facilities do |t|
      t.bigint "purchase_history_id"
      t.string "facility_id"
      t.string "facility_name"
      t.string "facility_hin"
      t.string "facility"
      t.string "wholesaler_account_name"
      t.string "wholesaler_account_number"
      t.datetime "created_at", null: false
      t.datetime "updated_at", null: false
      t.index ["purchase_history_id"], name: "index_facilities_on_purchase_history_id"
    end

    create_table :product_details do |t|
      t.bigint "purchase_history_id"
      t.string "generic_name"
      t.string "product_description"
      t.string "package_description"
      t.string "dosage_form_description"
      t.string "product_type"
      t.string "unit_of_measure"
      t.string "original_invoice"
      t.string "additional_description"
      t.datetime "created_at", null: false
      t.datetime "updated_at", null: false
      t.index ["purchase_history_id"], name: "index_product_details_on_purchase_history_id"
    end

    create_table :purchase_metrics do |t|
      t.bigint "purchase_history_id"
      t.integer "on_contract_units"
      t.float "on_contract_spend"
      t.integer "off_contract_units"
      t.float "off_contract_spend"
      t.integer "non_contract_units"
      t.float "non_contract_spend"
      t.integer "units_discount_program"
      t.float "spend_discount_program"
      t.integer "units_special_category"
      t.float "spend_special_category"
      t.integer "off_exact_units"
      t.float "off_exact_spend"
      t.integer "off_equivalent_units"
      t.float "off_equivalent_spend"
      t.integer "unknown_quantity_ordered"
      t.integer "unknown_units"
      t.float "unknown_spend"
      t.integer "total_units_excluding_discount_and_cost"
      t.float "total_spend_excluding_discount_and_cost"
      t.integer "total_units_excluding_all_special_categories"
      t.float "total_spend_excluding_all_special_categories"
      t.integer "total_units_including_unknowns"
      t.float "total_spend_including_unknowns"
      t.integer "total_units"
      t.float "total_spend"
      t.boolean "best_margin"
      t.datetime "created_at", null: false
      t.datetime "updated_at", null: false
      t.index ["purchase_history_id"], name: "index_purchase_metrics_on_purchase_history_id"
    end

    add_foreign_key :facilities, :purchase_histories

    add_foreign_key :product_details, :purchase_histories

    add_foreign_key :purchase_metrics, :purchase_histories
  end
end
