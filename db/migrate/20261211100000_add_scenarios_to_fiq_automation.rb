# frozen_string_literal: true

# Scenario runs: a short list of feature scenarios (criteria, filters, bulk %,
# row edits) where each one is checked export against screen, and saved
# version against live screen, row by row.
class AddScenariosToFiqAutomation < ActiveRecord::Migration[8.0]
  def change
    change_table :fiq_automation_runs, bulk: true do |t|
      t.string :mode, null: false, default: "combinations"
      t.boolean :cleanup_versions, null: false, default: false
      t.boolean :full_criteria, null: false, default: false
      t.decimal :row_tolerance, precision: 10, scale: 4, null: false, default: "0.02"
      t.decimal :total_tolerance, precision: 10, scale: 4, null: false, default: "1.0"
    end

    change_table :fiq_automation_combinations, bulk: true do |t|
      t.jsonb :scenario, null: false, default: {}
      t.jsonb :checks, null: false, default: {}
      t.jsonb :diffs, null: false, default: []
      t.string :artifacts_path
    end
  end
end
