# frozen_string_literal: true

class CreateCostAnalyticsComparisonRuns < ActiveRecord::Migration[8.0]
  def change
    create_table :cost_analytics_comparison_runs do |t|
      t.references :user, foreign_key: true
      t.string :team_id, null: false
      t.integer :status, null: false, default: 0
      t.boolean :visible, null: false, default: true
      t.string :staging_status, null: false, default: "pending"
      t.string :production_status, null: false, default: "pending"
      t.boolean :quarters_realigned, null: false, default: false
      t.jsonb :details, null: false, default: {}
      t.jsonb :summary, null: false, default: {}
      t.integer :total_groups, null: false, default: 0
      t.integer :total_rows, null: false, default: 0
      t.integer :total_cells, null: false, default: 0
      t.integer :matched_cells, null: false, default: 0
      t.integer :mismatched_cells, null: false, default: 0
      t.integer :staging_only_cells, null: false, default: 0
      t.integer :production_only_cells, null: false, default: 0
      t.string :result_file
      t.string :progress_message
      t.text :error_message
      t.datetime :started_at
      t.datetime :completed_at
      t.timestamps
    end
  end
end
