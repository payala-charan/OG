# frozen_string_literal: true

# OG's own record of the Utilization Report versions it saves in Drug Savings
# (FIQ). FIQ's database is never written from here.
class CreateFiqAutomationTables < ActiveRecord::Migration[8.0]
  def change
    create_table :fiq_automation_runs do |t|
      t.references :user, foreign_key: true
      t.string :team_id, null: false
      t.string :base_url, null: false
      t.integer :status, null: false, default: 0
      t.boolean :visible, null: false, default: true
      t.boolean :dry_run, null: false, default: false
      t.boolean :stop_requested, null: false, default: false
      t.jsonb :groups, null: false, default: []
      t.string :quarter, null: false
      t.jsonb :quarter_ids, null: false, default: {}
      t.jsonb :strategies, null: false, default: []
      t.bigint :seed, null: false
      t.integer :max_combinations, null: false, default: 300
      t.jsonb :tier_counts, null: false, default: {}
      t.jsonb :status_counts, null: false, default: {}
      t.string :progress_message
      t.text :error_message
      t.datetime :started_at
      t.datetime :finished_at
      t.timestamps
    end

    add_index :fiq_automation_runs, [ :user_id, :created_at ]
    # One run at a time: at most one row can be pending or running.
    add_index :fiq_automation_runs, "(1)", unique: true, where: "status IN (0, 1)", name: "index_fiq_automation_runs_single_in_progress"

    create_table :fiq_automation_combinations do |t|
      t.references :run, null: false, foreign_key: { to_table: :fiq_automation_runs }
      t.integer :seq, null: false
      t.string :group, null: false
      t.string :quarter, null: false
      t.string :strategy, null: false
      t.string :tier, null: false
      t.jsonb :filters, null: false, default: {}
      t.integer :filter_count, null: false, default: 0
      t.string :status, null: false, default: "pending"
      t.string :fiq_version_name
      t.string :fiq_history_id
      t.integer :row_count
      t.jsonb :totals_live
      t.jsonb :totals_saved
      t.text :flash_message
      t.text :error_message
      t.string :screenshot_path
      t.string :page_url
      t.integer :duration_ms
      t.datetime :save_attempted_at
      t.datetime :started_at
      t.datetime :finished_at
      t.timestamps
    end

    add_index :fiq_automation_combinations, [ :run_id, :seq ], unique: true
    add_index :fiq_automation_combinations, [ :run_id, :status ]
    add_index :fiq_automation_combinations, [ :run_id, :strategy ]
  end
end
