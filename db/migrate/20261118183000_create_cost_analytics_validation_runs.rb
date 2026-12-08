# frozen_string_literal: true

class CreateCostAnalyticsValidationRuns < ActiveRecord::Migration[8.0]
  def change
    create_table :cost_analytics_validation_runs do |t|
      t.references :user, foreign_key: true
      t.string :team_id, null: false
      t.string :environment, null: false
      t.integer :status, null: false, default: 0
      t.boolean :visible, null: false, default: true
      t.jsonb :extraction_details, null: false, default: {}
      t.string :margin_file
      t.string :cost_file
      t.string :result_file
      t.integer :total_groups, null: false, default: 0
      t.integer :total_cells, null: false, default: 0
      t.integer :matched_cells, null: false, default: 0
      t.integer :rounded_cells, null: false, default: 0
      t.integer :mismatched_cells, null: false, default: 0
      t.integer :missing_cells, null: false, default: 0
      t.jsonb :summary, null: false, default: {}
      t.string :progress_message
      t.text :error_message
      t.datetime :started_at
      t.datetime :completed_at
      t.timestamps
    end

    add_index :cost_analytics_validation_runs, [ :user_id, :created_at ]
  end
end
