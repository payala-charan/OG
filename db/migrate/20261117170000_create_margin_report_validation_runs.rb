# frozen_string_literal: true

class CreateMarginReportValidationRuns < ActiveRecord::Migration[8.0]
  def change
    create_table :margin_report_validation_runs do |t|
      t.references :user, foreign_key: true
      t.string :team_id, null: false
      t.integer :status, null: false, default: 0
      t.string :staging_status, null: false, default: "pending"
      t.string :production_status, null: false, default: "pending"
      t.boolean :visible, null: false, default: true
      t.boolean :quarters_realigned, null: false, default: false
      t.jsonb :extraction_details, null: false, default: {}
      t.string :staging_file
      t.string :production_file
      t.string :result_file
      t.integer :total_rows, null: false, default: 0
      t.integer :total_cells, null: false, default: 0
      t.integer :matched_cells, null: false, default: 0
      t.integer :mismatched_cells, null: false, default: 0
      t.integer :staging_only_rows, null: false, default: 0
      t.integer :production_only_rows, null: false, default: 0
      t.jsonb :summary, null: false, default: {}
      t.string :progress_message
      t.text :error_message
      t.datetime :started_at
      t.datetime :completed_at
      t.timestamps
    end

    add_index :margin_report_validation_runs, [ :user_id, :created_at ]
  end
end
