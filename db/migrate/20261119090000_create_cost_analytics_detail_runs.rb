# frozen_string_literal: true

class CreateCostAnalyticsDetailRuns < ActiveRecord::Migration[8.0]
  def change
    create_table :cost_analytics_detail_runs do |t|
      t.references :user, foreign_key: true
      t.string :team_id, null: false
      t.string :environment, null: false
      t.integer :status, null: false, default: 0
      t.boolean :visible, null: false, default: true
      t.string :baseline_quarter
      t.string :comparitor_quarter
      t.integer :total_groups, null: false, default: 0
      t.integer :total_tables, null: false, default: 0
      t.jsonb :details, null: false, default: []
      t.string :progress_message
      t.text :error_message
      t.datetime :started_at
      t.datetime :completed_at
      t.timestamps
    end

    add_index :cost_analytics_detail_runs, [ :user_id, :created_at ]
  end
end
