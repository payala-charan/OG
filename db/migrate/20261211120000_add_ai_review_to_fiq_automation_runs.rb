# frozen_string_literal: true

# The AI review of a scenario run's failures: status, model, when, the
# findings it wrote (with names masked when sent) and any error.
class AddAiReviewToFiqAutomationRuns < ActiveRecord::Migration[8.0]
  def change
    add_column :fiq_automation_runs, :ai_review, :jsonb, null: false, default: {}
  end
end
