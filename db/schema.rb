# This file is auto-generated from the current state of the database. Instead
# of editing this file, please use the migrations feature of Active Record to
# incrementally modify your database, and then regenerate this schema definition.
#
# This file is the source Rails uses to define your schema when running `bin/rails
# db:schema:load`. When creating a new database, `bin/rails db:schema:load` tends to
# be faster and is potentially less error prone than running all of your
# migrations from scratch. Old migrations may fail to apply correctly if those
# migrations use external dependencies or application code.
#
# It's strongly recommended that you check this file into your version control system.

ActiveRecord::Schema[8.0].define(version: 2026_12_11_120000) do
  # These are extensions that must be enabled in order to support this database
  enable_extension "pg_catalog.plpgsql"
  enable_extension "pg_trgm"

  create_table "active_admin_comments", force: :cascade do |t|
    t.string "namespace"
    t.text "body"
    t.string "resource_type"
    t.bigint "resource_id"
    t.string "author_type"
    t.bigint "author_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["author_type", "author_id"], name: "index_active_admin_comments_on_author"
    t.index ["namespace"], name: "index_active_admin_comments_on_namespace"
    t.index ["resource_type", "resource_id"], name: "index_active_admin_comments_on_resource"
  end

  create_table "active_storage_attachments", force: :cascade do |t|
    t.string "name", null: false
    t.string "record_type", null: false
    t.bigint "record_id", null: false
    t.bigint "blob_id", null: false
    t.datetime "created_at", null: false
    t.index ["blob_id"], name: "index_active_storage_attachments_on_blob_id"
    t.index ["record_type", "record_id", "name", "blob_id"], name: "index_active_storage_attachments_uniqueness", unique: true
  end

  create_table "active_storage_blobs", force: :cascade do |t|
    t.string "key", null: false
    t.string "filename", null: false
    t.string "content_type"
    t.text "metadata"
    t.string "service_name", null: false
    t.bigint "byte_size", null: false
    t.string "checksum"
    t.datetime "created_at", null: false
    t.index ["key"], name: "index_active_storage_blobs_on_key", unique: true
  end

  create_table "active_storage_variant_records", force: :cascade do |t|
    t.bigint "blob_id", null: false
    t.string "variation_digest", null: false
    t.index ["blob_id", "variation_digest"], name: "index_active_storage_variant_records_uniqueness", unique: true
  end

  create_table "admin_users", force: :cascade do |t|
    t.string "email", default: "", null: false
    t.string "encrypted_password", default: "", null: false
    t.string "reset_password_token"
    t.datetime "reset_password_sent_at"
    t.datetime "remember_created_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["email"], name: "index_admin_users_on_email", unique: true
    t.index ["reset_password_token"], name: "index_admin_users_on_reset_password_token", unique: true
  end

  create_table "alert_emails", force: :cascade do |t|
    t.string "email"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
  end

  create_table "auto_ranking_records", force: :cascade do |t|
    t.json "data"
    t.integer "user_id"
    t.string "user_email"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "file"
  end

  create_table "auto_validate_records", force: :cascade do |t|
    t.json "data"
    t.integer "user_id"
    t.string "user_email"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "file"
  end

  create_table "automation_batch_items", force: :cascade do |t|
    t.bigint "automation_batch_id", null: false
    t.string "generic_name_group"
    t.string "team_id"
    t.string "quarter"
    t.string "status"
    t.text "error_message"
    t.integer "user_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["automation_batch_id"], name: "index_automation_batch_items_on_automation_batch_id"
  end

  create_table "automation_batches", force: :cascade do |t|
    t.bigint "automation_schedule_id", null: false
    t.string "status"
    t.integer "total_jobs"
    t.integer "completed_jobs"
    t.integer "failed_jobs"
    t.integer "user_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "batch_type", default: "utilization"
    t.index ["automation_schedule_id"], name: "index_automation_batches_on_automation_schedule_id"
  end

  create_table "automation_schedules", force: :cascade do |t|
    t.string "frequency"
    t.string "time_of_day"
    t.datetime "next_run_at"
    t.boolean "active"
    t.integer "user_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "schedule_type", default: "utilization"
  end

  create_table "brand_insurance_mappings", force: :cascade do |t|
    t.json "mappings", default: {}
    t.integer "user_id"
    t.string "user_email"
    t.string "file_name"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
  end

  create_table "cost_analytics_validation_runs", force: :cascade do |t|
    t.bigint "user_id"
    t.string "team_id", null: false
    t.string "environment", null: false
    t.integer "status", default: 0, null: false
    t.boolean "visible", default: true, null: false
    t.jsonb "extraction_details", default: {}, null: false
    t.string "margin_file"
    t.string "cost_file"
    t.string "result_file"
    t.integer "total_groups", default: 0, null: false
    t.integer "total_cells", default: 0, null: false
    t.integer "matched_cells", default: 0, null: false
    t.integer "rounded_cells", default: 0, null: false
    t.integer "mismatched_cells", default: 0, null: false
    t.integer "missing_cells", default: 0, null: false
    t.jsonb "summary", default: {}, null: false
    t.string "progress_message"
    t.text "error_message"
    t.datetime "started_at"
    t.datetime "completed_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["user_id", "created_at"], name: "index_cost_analytics_validation_runs_on_user_id_and_created_at"
    t.index ["user_id"], name: "index_cost_analytics_validation_runs_on_user_id"
  end

  create_table "cost_analytics_detail_runs", force: :cascade do |t|
    t.bigint "user_id"
    t.string "team_id", null: false
    t.string "environment", null: false
    t.integer "status", default: 0, null: false
    t.boolean "visible", default: true, null: false
    t.string "baseline_quarter"
    t.string "comparitor_quarter"
    t.integer "total_groups", default: 0, null: false
    t.integer "total_tables", default: 0, null: false
    t.jsonb "details", default: [], null: false
    t.string "progress_message"
    t.text "error_message"
    t.datetime "started_at"
    t.datetime "completed_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "validation_status"
    t.string "validation_message"
    t.text "validation_error"
    t.jsonb "validation_results", default: {}, null: false
    t.integer "pass_count", default: 0, null: false
    t.integer "mismatch_count", default: 0, null: false
    t.integer "missing_count", default: 0, null: false
    t.datetime "validated_at"
    t.index ["user_id", "created_at"], name: "index_cost_analytics_detail_runs_on_user_id_and_created_at"
    t.index ["user_id"], name: "index_cost_analytics_detail_runs_on_user_id"
  end

  create_table "daily_tasks", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.date "task_date", null: false
    t.string "title", null: false
    t.string "category", default: "other", null: false
    t.string "status", default: "completed", null: false
    t.string "source_app"
    t.string "reference_url"
    t.text "notes"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "work_session", default: "full_day", null: false
    t.index ["task_date"], name: "index_daily_tasks_on_task_date"
    t.index ["user_id", "task_date"], name: "index_daily_tasks_on_user_id_and_task_date"
    t.index ["user_id"], name: "index_daily_tasks_on_user_id"
  end

  create_table "database_transfer_runs", force: :cascade do |t|
    t.bigint "user_id"
    t.integer "status", default: 0, null: false
    t.boolean "rehearsal", default: false, null: false
    t.string "source_database", null: false
    t.string "target_database", null: false
    t.jsonb "selected_tables", default: [], null: false
    t.jsonb "planned_tables", default: [], null: false
    t.string "plan_fingerprint", null: false
    t.string "progress_message"
    t.text "error_message"
    t.jsonb "summary", default: {}, null: false
    t.datetime "started_at"
    t.datetime "finished_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["status"], name: "index_database_transfer_runs_on_status"
    t.index ["user_id"], name: "index_database_transfer_runs_on_user_id"
  end

  create_table "excel_records", force: :cascade do |t|
    t.jsonb "data"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "file_name"
    t.index ["file_name"], name: "index_excel_records_on_file_name"
  end

  # database_transfer:table:facilities
  create_table "facilities", force: :cascade do |t|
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

  # /database_transfer:table:facilities
  create_table "fat_validation_results", force: :cascade do |t|
    t.bigint "fat_validation_run_id", null: false
    t.string "generic_group"
    t.string "column_name", null: false
    t.decimal "expected_value", precision: 16, scale: 2
    t.decimal "actual_value", precision: 16, scale: 2
    t.decimal "difference", precision: 16, scale: 2
    t.string "status", null: false
    t.jsonb "details", default: {}, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["fat_validation_run_id", "generic_group"], name: "index_fat_validation_results_on_run_and_group"
    t.index ["fat_validation_run_id", "status"], name: "index_fat_validation_results_on_run_and_status"
    t.index ["fat_validation_run_id"], name: "index_fat_validation_results_on_fat_validation_run_id"
  end

  create_table "fat_validation_runs", force: :cascade do |t|
    t.bigint "user_id"
    t.string "team_id", null: false
    t.string "environment", null: false
    t.string "report_type", null: false
    t.string "data_source", null: false
    t.integer "accounting_period_id"
    t.integer "status", default: 0, null: false
    t.integer "total_records", default: 0, null: false
    t.integer "passed_records", default: 0, null: false
    t.integer "failed_records", default: 0, null: false
    t.text "error_message"
    t.string "progress_message"
    t.datetime "started_at"
    t.datetime "completed_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["team_id", "environment", "report_type", "status", "completed_at"], name: "index_fat_validation_runs_on_latest"
    t.index ["user_id"], name: "index_fat_validation_runs_on_user_id"
  end

  create_table "fiq_automation_combinations", force: :cascade do |t|
    t.bigint "run_id", null: false
    t.integer "seq", null: false
    t.string "group", null: false
    t.string "quarter", null: false
    t.string "strategy", null: false
    t.string "tier", null: false
    t.jsonb "filters", default: {}, null: false
    t.integer "filter_count", default: 0, null: false
    t.string "status", default: "pending", null: false
    t.string "fiq_version_name"
    t.string "fiq_history_id"
    t.integer "row_count"
    t.jsonb "totals_live"
    t.jsonb "totals_saved"
    t.text "flash_message"
    t.text "error_message"
    t.string "screenshot_path"
    t.string "page_url"
    t.integer "duration_ms"
    t.datetime "save_attempted_at"
    t.datetime "started_at"
    t.datetime "finished_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.jsonb "scenario", default: {}, null: false
    t.jsonb "checks", default: {}, null: false
    t.jsonb "diffs", default: [], null: false
    t.string "artifacts_path"
    t.index ["run_id", "seq"], name: "index_fiq_automation_combinations_on_run_id_and_seq", unique: true
    t.index ["run_id", "status"], name: "index_fiq_automation_combinations_on_run_id_and_status"
    t.index ["run_id", "strategy"], name: "index_fiq_automation_combinations_on_run_id_and_strategy"
    t.index ["run_id"], name: "index_fiq_automation_combinations_on_run_id"
  end

  create_table "fiq_automation_runs", force: :cascade do |t|
    t.bigint "user_id"
    t.string "team_id", null: false
    t.string "base_url", null: false
    t.integer "status", default: 0, null: false
    t.boolean "visible", default: true, null: false
    t.boolean "dry_run", default: false, null: false
    t.boolean "stop_requested", default: false, null: false
    t.jsonb "groups", default: [], null: false
    t.string "quarter", null: false
    t.jsonb "quarter_ids", default: {}, null: false
    t.jsonb "strategies", default: [], null: false
    t.bigint "seed", null: false
    t.integer "max_combinations", default: 300, null: false
    t.jsonb "tier_counts", default: {}, null: false
    t.jsonb "status_counts", default: {}, null: false
    t.string "progress_message"
    t.text "error_message"
    t.datetime "started_at"
    t.datetime "finished_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "mode", default: "combinations", null: false
    t.boolean "cleanup_versions", default: false, null: false
    t.boolean "full_criteria", default: false, null: false
    t.decimal "row_tolerance", precision: 10, scale: 4, default: "0.02", null: false
    t.decimal "total_tolerance", precision: 10, scale: 4, default: "1.0", null: false
    t.jsonb "ai_review", default: {}, null: false
    t.index "(1)", name: "index_fiq_automation_runs_single_in_progress", unique: true, where: "(status = ANY (ARRAY[0, 1]))"
    t.index ["user_id", "created_at"], name: "index_fiq_automation_runs_on_user_id_and_created_at"
    t.index ["user_id"], name: "index_fiq_automation_runs_on_user_id"
  end

  create_table "github_accounts", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.string "username"
    t.string "access_token"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["user_id"], name: "index_github_accounts_on_user_id"
  end

  create_table "github_contributions", force: :cascade do |t|
    t.string "author"
    t.datetime "date"
    t.integer "commits"
    t.bigint "github_repository_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["github_repository_id"], name: "index_github_contributions_on_github_repository_id"
  end

  create_table "github_pull_requests", force: :cascade do |t|
    t.string "repository"
    t.integer "pr_number"
    t.string "title"
    t.string "author"
    t.string "state"
    t.boolean "merged"
    t.string "merged_by"
    t.datetime "opened_at"
    t.datetime "closed_at"
    t.bigint "github_repository_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["github_repository_id"], name: "index_github_pull_requests_on_github_repository_id"
  end

  create_table "github_repositories", force: :cascade do |t|
    t.string "name"
    t.string "owner"
    t.bigint "github_account_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["github_account_id"], name: "index_github_repositories_on_github_account_id"
  end

  create_table "gmail_connections", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.text "access_token"
    t.text "refresh_token"
    t.string "google_email", default: "", null: false
    t.datetime "token_expires_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["user_id"], name: "index_gmail_connections_on_user_id", unique: true
  end

  create_table "gmail_extracted_emails", force: :cascade do |t|
    t.bigint "gmail_extraction_id", null: false
    t.string "gmail_message_id", null: false
    t.string "subject", default: "", null: false
    t.text "body_text"
    t.datetime "sent_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["gmail_extraction_id", "gmail_message_id"], name: "index_gmail_extracted_emails_on_extraction_and_gmail_id", unique: true
    t.index ["gmail_extraction_id"], name: "index_gmail_extracted_emails_on_gmail_extraction_id"
  end

  create_table "gmail_extractions", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.bigint "gmail_connection_id", null: false
    t.string "recipient_email", null: false
    t.date "start_on", null: false
    t.date "end_on", null: false
    t.string "status", default: "pending", null: false
    t.text "error_message"
    t.integer "total_fetched", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["gmail_connection_id"], name: "index_gmail_extractions_on_gmail_connection_id"
    t.index ["user_id"], name: "index_gmail_extractions_on_user_id"
  end

  create_table "insurance_factors", force: :cascade do |t|
    t.string "primary_payor_name"
    t.string "benefit_plan_name"
    t.string "category"
    t.float "rate_percent"
    t.float "insurance_factor"
    t.string "team_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
  end

  create_table "insurance_preference_model_results", force: :cascade do |t|
    t.bigint "insurance_preference_validation_row_id", null: false
    t.string "model_name"
    t.boolean "agrees_with_code"
    t.string "model_validation_status"
    t.text "model_missing_insurances"
    t.text "model_notes"
    t.jsonb "raw_response", default: {}
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["insurance_preference_validation_row_id"], name: "idx_ip_model_results_on_row_id"
  end

  create_table "insurance_preference_validation_rows", force: :cascade do |t|
    t.bigint "insurance_preference_validation_run_id", null: false
    t.string "source_sheet_name"
    t.integer "source_row_number"
    t.string "generic_name"
    t.string "generic_name_group"
    t.boolean "generic_name_group_inferred", default: false
    t.string "hcpcs_code"
    t.string "status_flag"
    t.string "master_tab"
    t.string "matched_brand_column"
    t.float "match_confidence"
    t.string "match_method"
    t.string "source_column_used"
    t.integer "required_count"
    t.integer "actual_count"
    t.string "validation_status"
    t.text "missing_insurances"
    t.text "spelling_mismatches"
    t.text "extra_insurances"
    t.jsonb "claude_insurances_json", default: []
    t.text "notes"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["insurance_preference_validation_run_id"], name: "idx_ip_validation_rows_on_run_id"
    t.index ["source_sheet_name"], name: "idx_ip_validation_rows_on_sheet"
    t.index ["validation_status"], name: "idx_ip_validation_rows_on_status"
  end

  create_table "insurance_preference_validation_runs", force: :cascade do |t|
    t.bigint "user_id"
    t.integer "status", default: 0, null: false
    t.boolean "model_validation_enabled", default: false, null: false
    t.string "claude_column_name", default: "Claude Insurances"
    t.string "master_file_name"
    t.string "biosimilar_file_name"
    t.text "error_message"
    t.string "progress_message"
    t.jsonb "warnings", default: []
    t.jsonb "summary", default: {}
    t.datetime "finished_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["user_id"], name: "index_insurance_preference_validation_runs_on_user_id"
  end

  create_table "insurances", force: :cascade do |t|
    t.string "name"
    t.bigint "payor_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["name"], name: "index_insurances_on_name_trgm", opclass: :gin_trgm_ops, using: :gin
    t.index ["payor_id"], name: "index_insurances_on_payor_id"
  end

  create_table "invoice_conversions", force: :cascade do |t|
    t.integer "utilization_report_id"
    t.string "conversion_product"
    t.integer "conversion_percentage"
    t.float "conversion_product_cost_per_unit"
    t.float "conversion_product_total_cost"
    t.float "conversion_product_total_insurance_payment"
    t.float "conversion_product_total_margin"
    t.float "conversion_product_percent_margin"
    t.float "blended_conversion_cost_per_unit"
    t.float "blended_conversion_total_margin"
    t.float "blended_conversion_percent_margin"
    t.float "blended_conversion_cost_difference"
    t.float "blended_conversion_margin_difference"
    t.float "blended_conversion_percent_margin_difference"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "user_id"
    t.string "team_id"
    t.string "converted_to"
    t.string "status", default: "individual", null: false
    t.string "conversion_type"
    t.string "percentage_basis", default: "", null: false
    t.index ["status"], name: "index_invoice_conversions_on_status"
    t.index ["team_id"], name: "index_invoice_conversions_on_team_id"
    t.index ["user_id", "team_id", "conversion_type"], name: "index_invoice_conversions_user_team_percentage", where: "((conversion_type)::text = 'percentage'::text)"
    t.index ["user_id"], name: "index_invoice_conversions_on_user_id"
    t.index ["utilization_report_id", "status", "conversion_type"], name: "index_invoice_conversions_system_status_type", unique: true, where: "((user_id IS NULL) AND (conversion_type IS NOT NULL))"
    t.index ["utilization_report_id", "status"], name: "index_invoice_conversions_legacy_system_status", unique: true, where: "((user_id IS NULL) AND (conversion_type IS NULL))"
    t.index ["utilization_report_id", "user_id", "status", "conversion_type", "percentage_basis"], name: "index_invoice_conversions_user_status_type", unique: true, where: "((user_id IS NOT NULL) AND (conversion_type IS NOT NULL))"
    t.index ["utilization_report_id", "user_id", "status"], name: "index_invoice_conversions_legacy_user_status", unique: true, where: "((user_id IS NOT NULL) AND (conversion_type IS NULL))"
  end

  # database_transfer:table:invoice_conversions
  create_table "invoice_conversions", force: :cascade do |t|
    t.integer "utilization_report_id"
    t.string "conversion_product"
    t.integer "conversion_percentage"
    t.float "conversion_product_cost_per_unit"
    t.float "conversion_product_total_cost"
    t.float "conversion_product_total_insurance_payment"
    t.float "conversion_product_total_margin"
    t.float "conversion_product_percent_margin"
    t.float "blended_conversion_cost_per_unit"
    t.float "blended_conversion_total_margin"
    t.float "blended_conversion_percent_margin"
    t.float "blended_conversion_cost_difference"
    t.float "blended_conversion_margin_difference"
    t.float "blended_conversion_percent_margin_difference"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "user_id"
    t.string "team_id"
    t.string "converted_to"
    t.string "status", default: "individual", null: false
    t.string "conversion_type"
    t.string "percentage_basis", default: "", null: false
    t.index ["status"], name: "index_invoice_conversions_on_status"
    t.index ["team_id"], name: "index_invoice_conversions_on_team_id"
    t.index ["user_id", "team_id", "conversion_type"], name: "index_invoice_conversions_user_team_percentage", where: "((conversion_type)::text = 'percentage'::text)"
    t.index ["user_id"], name: "index_invoice_conversions_on_user_id"
    t.index ["utilization_report_id", "status", "conversion_type"], name: "index_invoice_conversions_system_status_type", unique: true, where: "((user_id IS NULL) AND (conversion_type IS NOT NULL))"
    t.index ["utilization_report_id", "status"], name: "index_invoice_conversions_legacy_system_status", unique: true, where: "((user_id IS NULL) AND (conversion_type IS NULL))"
    t.index ["utilization_report_id", "user_id", "status", "conversion_type", "percentage_basis"], name: "index_invoice_conversions_user_status_type", unique: true, where: "((user_id IS NOT NULL) AND (conversion_type IS NOT NULL))"
    t.index ["utilization_report_id", "user_id", "status"], name: "index_invoice_conversions_legacy_user_status", unique: true, where: "((user_id IS NOT NULL) AND (conversion_type IS NULL))"
    t.index ["utilization_report_id"], name: "idx_invoice_conversions_utilization_report"
  end

  # /database_transfer:table:invoice_conversions
  create_table "kettering_insurances", force: :cascade do |t|
    t.string "generic_name_group"
    t.string "brand_name"
    t.string "primary_payor_name"
    t.string "benefit_plan_name"
    t.string "hcpcs_code"
    t.string "pay_rate"
    t.decimal "price", precision: 15, scale: 4
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
  end

  create_table "margin_report_validation_runs", force: :cascade do |t|
    t.bigint "user_id"
    t.string "team_id", null: false
    t.integer "status", default: 0, null: false
    t.string "staging_status", default: "pending", null: false
    t.string "production_status", default: "pending", null: false
    t.boolean "visible", default: true, null: false
    t.boolean "quarters_realigned", default: false, null: false
    t.jsonb "extraction_details", default: {}, null: false
    t.string "staging_file"
    t.string "production_file"
    t.string "result_file"
    t.integer "total_rows", default: 0, null: false
    t.integer "total_cells", default: 0, null: false
    t.integer "matched_cells", default: 0, null: false
    t.integer "mismatched_cells", default: 0, null: false
    t.integer "staging_only_rows", default: 0, null: false
    t.integer "production_only_rows", default: 0, null: false
    t.jsonb "summary", default: {}, null: false
    t.string "progress_message"
    t.text "error_message"
    t.datetime "started_at"
    t.datetime "completed_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["user_id", "created_at"], name: "index_margin_report_validation_runs_on_user_id_and_created_at"
    t.index ["user_id"], name: "index_margin_report_validation_runs_on_user_id"
  end

  create_table "name_matches", force: :cascade do |t|
    t.string "name"
    t.integer "corresponding_value"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["name"], name: "index_name_matches_on_name_trgm", opclass: :gin_trgm_ops, using: :gin
  end

  create_table "ndc_codes", force: :cascade do |t|
    t.bigint "utilization_report_id", null: false
    t.string "ndc_code", null: false
    t.string "strength"
    t.string "package_size"
    t.string "package_description"
    t.string "brand_name"
    t.string "generic_name"
    t.string "package_unit"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["ndc_code"], name: "index_ndc_codes_on_ndc_code"
    t.index ["utilization_report_id"], name: "index_ndc_codes_on_utilization_report_id"
  end

  # database_transfer:table:ndc_codes
  create_table "ndc_codes", force: :cascade do |t|
    t.bigint "utilization_report_id", null: false
    t.string "ndc_code", null: false
    t.string "strength"
    t.string "package_size"
    t.string "package_description"
    t.string "brand_name"
    t.string "generic_name"
    t.string "package_unit"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["ndc_code"], name: "index_ndc_codes_on_ndc_code"
    t.index ["utilization_report_id"], name: "index_ndc_codes_on_utilization_report_id"
  end

  # /database_transfer:table:ndc_codes
  create_table "ndc_results", force: :cascade do |t|
    t.string "ndc_code"
    t.float "result_value"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "file_name"
    t.index ["file_name"], name: "index_ndc_results_on_file_name"
  end

  create_table "new_biosimilar_prices", force: :cascade do |t|
    t.string "generic_name"
    t.string "hcpcs_code"
    t.string "billing_unit"
    t.float "cms_reimbursement_per_billing_unit"
    t.integer "billing_unit_per_package_size"
    t.float "gpo_cost"
    t.float "cost_three_forty_b"
    t.string "extracted_brand_name"
    t.float "cms_reimbursement_per_package"
    t.float "cms_margin_gpo_cost"
    t.float "cms_margin_three_forty_b_cost"
    t.string "generic_name_group"
    t.string "extracted_strength"
    t.boolean "best_margin"
    t.string "insurances"
    t.boolean "utilization_best_margin"
    t.string "reimbursement"
    t.string "ndc_code"
    t.string "status"
    t.string "alternate_ndc_code"
    t.string "other_ndc_codes"
    t.integer "reimbursement_id"
    t.integer "accounting_period_id"
    t.float "cost_per_unit_three_forty_b"
    t.float "cms_percent_margin"
    t.float "gpo_percent_margin"
    t.float "blended_cost_three_forty_b"
    t.float "blended_gpo_cost"
    t.float "blended_cms_margin_three_forty_b_cost"
    t.float "blended_cms_percent_margin"
    t.float "blended_cms_margin_gpo_cost"
    t.float "blended_gpo_percent_margin"
    t.string "ranked_by"
    t.string "match"
    t.string "team_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.jsonb "insurances_payments", default: {}
    t.float "payrate_reimbursement_per_billing_unit"
    t.float "payrate_reimbursement_per_package"
    t.string "category"
    t.float "cms_margin_per_unit_three_forty_b_cost"
    t.float "cost_per_unit_gpo"
    t.float "cms_margin_per_unit_gpo"
    t.string "extracted_insurances", default: [], array: true
  end

  create_table "ogs", force: :cascade do |t|
    t.string "generic_name"
    t.string "brand"
    t.string "strength"
    t.string "ndc_code"
    t.float "reimbursement_per_billing_unit"
    t.integer "billing_unit_per_package_size"
    t.float "cms_reimbursement_per_package"
    t.float "cost_three_forty_b"
    t.float "cms_margin_three_forty_b_cost"
    t.float "gpo_cost"
    t.integer "accounting_period_id"
    t.integer "reimbursement_id"
    t.string "generic_name_group"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.float "cms_percent_margin"
    t.integer "match"
    t.float "blended_cost_340B"
    t.float "blended_cms_margin_340B"
    t.float "blended_cms_340B_percent_margin"
    t.float "blended_cost_gpo"
    t.float "blended_cms_margin_gpo"
    t.float "blended_gpo_percent_margin"
    t.index ["brand"], name: "index_ogs_on_brand_trgm", opclass: :gin_trgm_ops, using: :gin
    t.index ["generic_name"], name: "index_ogs_on_generic_name_trgm", opclass: :gin_trgm_ops, using: :gin
    t.index ["generic_name_group"], name: "index_ogs_on_generic_name_group_trgm", opclass: :gin_trgm_ops, using: :gin
    t.index ["ndc_code"], name: "index_ogs_on_ndc_code_trgm", opclass: :gin_trgm_ops, using: :gin
    t.index ["strength"], name: "index_ogs_on_strength_trgm", opclass: :gin_trgm_ops, using: :gin
  end

  create_table "payment_factors", force: :cascade do |t|
    t.string "payor"
    t.float "factor"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["payor"], name: "index_payment_factors_on_payor_trgm", opclass: :gin_trgm_ops, using: :gin
  end

  create_table "payor_preferences", force: :cascade do |t|
    t.integer "accounting_period_id"
    t.string "generic_name_group"
    t.string "payor"
    t.text "insurances"
    t.integer "strength"
    t.string "conversion_type"
    t.string "conversion_target_col"
    t.string "factor"
    t.json "values"
    t.string "result"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "team_id"
    t.index ["conversion_target_col"], name: "index_payor_preferences_on_conversion_target_col_trgm", opclass: :gin_trgm_ops, using: :gin
    t.index ["conversion_type"], name: "index_payor_preferences_on_conversion_type_trgm", opclass: :gin_trgm_ops, using: :gin
    t.index ["factor"], name: "index_payor_preferences_on_factor_trgm", opclass: :gin_trgm_ops, using: :gin
    t.index ["generic_name_group"], name: "index_payor_preferences_on_generic_name_group_trgm", opclass: :gin_trgm_ops, using: :gin
    t.index ["insurances"], name: "index_payor_preferences_on_insurances_trgm", opclass: :gin_trgm_ops, using: :gin
    t.index ["payor"], name: "index_payor_preferences_on_payor_trgm", opclass: :gin_trgm_ops, using: :gin
    t.index ["result"], name: "index_payor_preferences_on_result_trgm", opclass: :gin_trgm_ops, using: :gin
    t.index ["team_id"], name: "index_payor_preferences_on_team_id"
  end

  create_table "payors", force: :cascade do |t|
    t.string "name"
    t.string "generic_name"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "team_id"
    t.integer "accounting_period_id"
    t.index ["generic_name"], name: "index_payors_on_generic_name_trgm", opclass: :gin_trgm_ops, using: :gin
    t.index ["name"], name: "index_payors_on_name_trgm", opclass: :gin_trgm_ops, using: :gin
    t.index ["team_id"], name: "index_payors_on_team_id"
  end

  create_table "primary_payors", force: :cascade do |t|
    t.bigint "utilization_report_id", null: false
    t.string "primary_payor_name", null: false
    t.string "benefit_plan_name"
    t.float "insurance_factor"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["benefit_plan_name"], name: "index_primary_payors_on_benefit_plan_name"
    t.index ["primary_payor_name"], name: "index_primary_payors_on_primary_payor_name"
    t.index ["utilization_report_id"], name: "index_primary_payors_on_utilization_report_id"
  end

  # database_transfer:table:primary_payors
  create_table "primary_payors", force: :cascade do |t|
    t.bigint "utilization_report_id", null: false
    t.string "primary_payor_name", null: false
    t.string "benefit_plan_name"
    t.float "insurance_factor"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index "lower(TRIM(BOTH FROM benefit_plan_name)) gin_trgm_ops", name: "idx_primary_payors_plan_trgm", using: :gin
    t.index ["benefit_plan_name"], name: "index_primary_payors_on_benefit_plan_name"
    t.index ["primary_payor_name"], name: "index_primary_payors_on_primary_payor_name"
    t.index ["utilization_report_id"], name: "index_primary_payors_on_utilization_report_id"
  end

  # /database_transfer:table:primary_payors
  # database_transfer:table:product_details
  create_table "product_details", force: :cascade do |t|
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

  # /database_transfer:table:product_details
  create_table "product_preference_records", force: :cascade do |t|
    t.jsonb "data", default: {}
    t.integer "user_id"
    t.string "user_email"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["data"], name: "index_product_preference_records_on_data", using: :gin
    t.index ["user_id"], name: "index_product_preference_records_on_user_id"
  end

  create_table "product_rankings", force: :cascade do |t|
    t.string "generic_name_group"
    t.string "team_id"
    t.integer "accounting_period_id"
    t.string "payor"
    t.json "insurances"
    t.json "results"
    t.json "rankings"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
  end

  # database_transfer:table:purchase_histories
  create_table "purchase_histories", force: :cascade do |t|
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

  # /database_transfer:table:purchase_histories
  # database_transfer:table:purchase_metrics
  create_table "purchase_metrics", force: :cascade do |t|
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

  # /database_transfer:table:purchase_metrics
  create_table "ranking_records", force: :cascade do |t|
    t.json "data"
    t.integer "user_id"
    t.string "user_email"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["user_id"], name: "index_ranking_records_on_user_id"
  end

  create_table "samples", force: :cascade do |t|
    t.string "name"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["name"], name: "index_samples_on_name_trgm", opclass: :gin_trgm_ops, using: :gin
  end

  create_table "schema_data", force: :cascade do |t|
    t.text "content"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
  end

  create_table "screen_analyses", force: :cascade do |t|
    t.string "title", null: false
    t.text "summary", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "team_id"
  end

  create_table "students", force: :cascade do |t|
    t.string "name"
    t.string "branch"
    t.integer "rollno"
    t.float "cgpa"
    t.string "college"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["branch"], name: "index_students_on_branch_trgm", opclass: :gin_trgm_ops, using: :gin
    t.index ["college"], name: "index_students_on_college_trgm", opclass: :gin_trgm_ops, using: :gin
    t.index ["name"], name: "index_students_on_name_trgm", opclass: :gin_trgm_ops, using: :gin
  end

  create_table "tally_validation_records", force: :cascade do |t|
    t.json "data"
    t.integer "user_id"
    t.string "user_email"
    t.string "individual_file_name"
    t.string "grouped_file_name"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
  end

  create_table "test_invoice_conversions", id: :serial, force: :cascade do |t|
    t.integer "utilization_report_id", null: false
    t.string "conversion_product"
    t.integer "conversion_percentage"
    t.float "conversion_product_cost_per_unit"
    t.float "conversion_product_total_cost"
    t.float "conversion_product_total_insurance_payment"
    t.float "conversion_product_total_margin"
    t.float "conversion_product_percent_margin"
    t.float "blended_conversion_cost_per_unit"
    t.float "blended_conversion_total_margin"
    t.float "blended_conversion_percent_margin"
    t.float "blended_conversion_cost_difference"
    t.float "blended_conversion_margin_difference"
    t.float "blended_conversion_percent_margin_difference"
    t.datetime "created_at", precision: nil, default: -> { "now()" }, null: false
    t.datetime "updated_at", precision: nil, default: -> { "now()" }, null: false
    t.string "source_brand_name"
    t.string "source_generic_name"

    t.unique_constraint ["utilization_report_id"], name: "test_invoice_conversions_utilization_report_id_key"
  end

  create_table "uploaded_files", force: :cascade do |t|
    t.string "file_name"
    t.string "quarter"
    t.string "category"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["category"], name: "index_uploaded_files_on_category_trgm", opclass: :gin_trgm_ops, using: :gin
    t.index ["file_name"], name: "index_uploaded_files_on_file_name_trgm", opclass: :gin_trgm_ops, using: :gin
    t.index ["quarter"], name: "index_uploaded_files_on_quarter_trgm", opclass: :gin_trgm_ops, using: :gin
  end

  create_table "users", force: :cascade do |t|
    t.string "email"
    t.string "password_digest"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "role", default: "member", null: false
    t.index ["email"], name: "index_users_on_email_trgm", opclass: :gin_trgm_ops, using: :gin
    t.index ["password_digest"], name: "index_users_on_password_digest_trgm", opclass: :gin_trgm_ops, using: :gin
    t.index ["role"], name: "index_users_on_role"
  end

  create_table "utilization_orders", force: :cascade do |t|
    t.bigint "utilization_report_id", null: false
    t.datetime "order_date_time", precision: nil
    t.string "order_status"
    t.string "order_id"
    t.string "order_name"
    t.text "order_description"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["order_id"], name: "index_utilization_orders_on_order_id"
    t.index ["utilization_report_id"], name: "index_utilization_orders_on_utilization_report_id"
  end

  # database_transfer:table:utilization_orders
  create_table "utilization_orders", force: :cascade do |t|
    t.bigint "utilization_report_id", null: false
    t.datetime "order_date_time", precision: nil
    t.string "order_status"
    t.string "order_id"
    t.string "order_name"
    t.text "order_description"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["order_id"], name: "index_utilization_orders_on_order_id"
    t.index ["utilization_report_id"], name: "index_utilization_orders_on_utilization_report_id"
  end

  # /database_transfer:table:utilization_orders
  create_table "utilization_reports", force: :cascade do |t|
    t.string "ordering_mode"
    t.string "medication_id"
    t.integer "order_line"
    t.string "administered_quantity"
    t.string "administered_qty_unit"
    t.string "hcpcs_code"
    t.string "financial_class"
    t.string "administration_department"
    t.string "hospital_name"
    t.string "generic_name_group"
    t.string "cms_payment_per_unit"
    t.string "price_without_cost_dist_minus"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "har"
    t.string "csn"
    t.string "mrn"
    t.integer "patient_age"
    t.string "description"
    t.string "display_name"
    t.datetime "administration_instant"
    t.string "principal_dx"
    t.string "diagnosis_two"
    t.string "diagnosis_three"
    t.string "diagnosis_four"
    t.string "prescribing_provider_nm"
    t.string "order_department"
    t.string "dispense_department"
    t.string "hospital_group"
    t.string "extracted_brand_name"
    t.string "health_system"
    t.string "mar_action"
    t.string "qty_unit_name"
    t.string "pack_desc"
    t.string "charge_type"
    t.string "charge_class"
    t.string "primary_dx"
    t.string "quantity"
    t.float "cms_asp"
    t.float "insurance_payment_per_dose"
    t.float "total_margin"
    t.float "percent_margin"
    t.string "data_month"
    t.string "reimbursement"
    t.string "quarter"
    t.float "charge"
    t.string "admin_amount"
    t.string "admin_unit"
    t.float "total_units"
    t.float "actual_reimbursement"
    t.float "units"
    t.string "category"
    t.integer "accounting_period_id"
    t.bigint "reimbursement_id"
    t.string "team_id"
    t.float "cost_per_unit_three_forty_b"
    t.float "cms_total_units"
    t.string "converted_to"
    t.float "actual_price"
    t.float "reimbursement_per_package"
    t.string "insurance_class"
    t.index ["extracted_brand_name"], name: "index_utilization_reports_on_extracted_brand_name"
    t.index ["generic_name_group"], name: "index_utilization_reports_on_generic_name_group"
    t.index ["hospital_name", "generic_name_group"], name: "idx_inv_on_hosp_gen_grp"
    t.index ["hospital_name"], name: "index_utilization_reports_on_hospital_name"
    t.index ["reimbursement_id"], name: "index_utilization_reports_on_reimbursement_id"
    t.index ["team_id", "accounting_period_id", "category", "generic_name_group"], name: "idx_util_reports_team_period_category_group"
    t.index ["team_id", "generic_name_group", "category"], name: "idx_util_reports_team_group_category"
    t.index ["team_id", "hospital_name"], name: "idx_util_reports_team_hospital_uncategorized", where: "(category IS NULL)"
    t.index ["team_id"], name: "index_utilization_reports_on_team_id"
  end

  # database_transfer:table:utilization_reports
  create_table "utilization_reports", force: :cascade do |t|
    t.string "ordering_mode"
    t.string "medication_id"
    t.integer "order_line"
    t.string "administered_quantity"
    t.string "administered_qty_unit"
    t.string "hcpcs_code"
    t.string "financial_class"
    t.string "administration_department"
    t.string "hospital_name"
    t.string "generic_name_group"
    t.string "cms_payment_per_unit"
    t.string "price_without_cost_dist_minus"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "har"
    t.string "csn"
    t.string "mrn"
    t.integer "patient_age"
    t.string "description"
    t.string "display_name"
    t.datetime "administration_instant"
    t.string "principal_dx"
    t.string "diagnosis_two"
    t.string "diagnosis_three"
    t.string "diagnosis_four"
    t.string "prescribing_provider_nm"
    t.string "order_department"
    t.string "dispense_department"
    t.string "hospital_group"
    t.string "extracted_brand_name"
    t.string "health_system"
    t.string "mar_action"
    t.string "qty_unit_name"
    t.string "pack_desc"
    t.string "charge_type"
    t.string "charge_class"
    t.string "primary_dx"
    t.string "quantity"
    t.float "cms_asp"
    t.float "insurance_payment_per_dose"
    t.float "total_margin"
    t.float "percent_margin"
    t.string "data_month"
    t.string "reimbursement"
    t.string "quarter"
    t.float "charge"
    t.string "admin_amount"
    t.string "admin_unit"
    t.float "total_units"
    t.float "actual_reimbursement"
    t.float "units"
    t.string "category"
    t.integer "accounting_period_id"
    t.bigint "reimbursement_id"
    t.string "team_id"
    t.float "cost_per_unit_three_forty_b"
    t.float "cms_total_units"
    t.string "converted_to"
    t.float "actual_price"
    t.float "reimbursement_per_package"
    t.string "insurance_class"
    t.index "team_id, accounting_period_id, lower(TRIM(BOTH FROM administration_department))", name: "idx_util_reports_team_period_dept_norm", where: "(category IS NULL)"
    t.index "team_id, accounting_period_id, lower(TRIM(BOTH FROM generic_name_group))", name: "idx_util_reports_team_period_group_norm", where: "(category IS NULL)"
    t.index "team_id, accounting_period_id, lower(TRIM(BOTH FROM hospital_name))", name: "idx_util_reports_team_period_hospital_norm", where: "(category IS NULL)"
    t.index "team_id, lower((category)::text)", name: "idx_util_reports_team_lower_category"
    t.index ["extracted_brand_name"], name: "index_utilization_reports_on_extracted_brand_name"
    t.index ["generic_name_group"], name: "index_utilization_reports_on_generic_name_group"
    t.index ["hospital_name", "generic_name_group"], name: "idx_inv_on_hosp_gen_grp"
    t.index ["hospital_name"], name: "index_utilization_reports_on_hospital_name"
    t.index ["reimbursement_id"], name: "index_utilization_reports_on_reimbursement_id"
    t.index ["team_id", "accounting_period_id", "administration_instant"], name: "idx_util_reports_team_period_instant_uncat", order: { administration_instant: :desc }, where: "(category IS NULL)"
    t.index ["team_id", "accounting_period_id", "category", "generic_name_group"], name: "idx_util_reports_team_period_category_group"
    t.index ["team_id", "accounting_period_id", "charge_class"], name: "idx_util_reports_missing_ins_payment", where: "((category IS NULL) AND ((insurance_payment_per_dose IS NULL) OR (insurance_payment_per_dose = (0)::double precision)))"
    t.index ["team_id", "accounting_period_id", "charge_class"], name: "idx_util_reports_team_period_class_uncat", where: "(category IS NULL)"
    t.index ["team_id", "accounting_period_id", "data_month"], name: "idx_util_reports_team_period_month_uncat", where: "(category IS NULL)"
    t.index ["team_id", "accounting_period_id", "prescribing_provider_nm"], name: "idx_util_reports_team_period_prescriber_uncat", where: "(category IS NULL)"
    t.index ["team_id", "accounting_period_id"], name: "idx_util_reports_missing_cms_units", where: "((category IS NULL) AND ((cms_total_units IS NULL) OR (cms_total_units = (0)::double precision)))"
    t.index ["team_id", "accounting_period_id"], name: "idx_util_reports_missing_total_units", where: "((category IS NULL) AND ((total_units IS NULL) OR (total_units = (0)::double precision)))"
    t.index ["team_id", "generic_name_group", "administration_instant"], name: "idx_util_reports_team_group_instant_uncat", where: "(category IS NULL)"
    t.index ["team_id", "generic_name_group", "category"], name: "idx_util_reports_team_group_category"
    t.index ["team_id", "hospital_name"], name: "idx_util_reports_team_hospital_uncategorized", where: "(category IS NULL)"
    t.index ["team_id"], name: "index_utilization_reports_on_team_id"
  end

  # /database_transfer:table:utilization_reports
  create_table "validation_records", force: :cascade do |t|
    t.json "data"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "user_id"
    t.string "user_email"
  end

  create_table "voice_query_logs", force: :cascade do |t|
    t.text "query"
    t.text "response"
    t.string "result"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
  end

  add_foreign_key "active_storage_attachments", "active_storage_blobs", column: "blob_id"
  add_foreign_key "active_storage_variant_records", "active_storage_blobs", column: "blob_id"
  add_foreign_key "automation_batch_items", "automation_batches"
  add_foreign_key "automation_batches", "automation_schedules"
  add_foreign_key "cost_analytics_detail_runs", "users"
  add_foreign_key "cost_analytics_validation_runs", "users"
  add_foreign_key "daily_tasks", "users", on_delete: :cascade
  # database_transfer:foreign_key:facilities
  add_foreign_key "facilities", "purchase_histories"
  # /database_transfer:foreign_key:facilities
  add_foreign_key "fat_validation_results", "fat_validation_runs"
  add_foreign_key "fat_validation_runs", "users"
  add_foreign_key "fiq_automation_combinations", "fiq_automation_runs", column: "run_id"
  add_foreign_key "fiq_automation_runs", "users"
  add_foreign_key "github_accounts", "users"
  add_foreign_key "github_contributions", "github_repositories"
  add_foreign_key "github_pull_requests", "github_repositories"
  add_foreign_key "github_repositories", "github_accounts"
  add_foreign_key "gmail_connections", "users"
  add_foreign_key "gmail_extracted_emails", "gmail_extractions"
  add_foreign_key "gmail_extractions", "gmail_connections"
  add_foreign_key "gmail_extractions", "users"
  add_foreign_key "insurance_preference_model_results", "insurance_preference_validation_rows"
  add_foreign_key "insurance_preference_validation_rows", "insurance_preference_validation_runs"
  add_foreign_key "insurance_preference_validation_runs", "users"
  add_foreign_key "insurances", "payors"
  add_foreign_key "margin_report_validation_runs", "users"
  # database_transfer:foreign_key:ndc_codes
  add_foreign_key "ndc_codes", "utilization_reports"
  # /database_transfer:foreign_key:ndc_codes
  # database_transfer:foreign_key:primary_payors
  add_foreign_key "primary_payors", "utilization_reports"
  # /database_transfer:foreign_key:primary_payors
  # database_transfer:foreign_key:utilization_orders
  # database_transfer:foreign_key:product_details
  add_foreign_key "product_details", "purchase_histories"
  # /database_transfer:foreign_key:product_details
  # database_transfer:foreign_key:purchase_metrics
  add_foreign_key "purchase_metrics", "purchase_histories"
  # /database_transfer:foreign_key:purchase_metrics
  add_foreign_key "utilization_orders", "utilization_reports"
  # /database_transfer:foreign_key:utilization_orders
end
