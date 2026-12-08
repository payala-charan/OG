# frozen_string_literal: true

class AddValidationToCostAnalyticsDetailRuns < ActiveRecord::Migration[8.0]
  def change
    change_table :cost_analytics_detail_runs, bulk: true do |t|
      t.string :validation_status
      t.string :validation_message
      t.text :validation_error
      t.jsonb :validation_results, null: false, default: {}
      t.integer :pass_count, null: false, default: 0
      t.integer :mismatch_count, null: false, default: 0
      t.integer :missing_count, null: false, default: 0
      t.datetime :validated_at
    end
  end
end
