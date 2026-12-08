class CreateDailyTasks < ActiveRecord::Migration[8.0]
  def change
    create_table :daily_tasks do |t|
      t.references :user, null: false, foreign_key: { on_delete: :cascade }
      t.date :task_date, null: false
      t.string :title, null: false
      t.string :category, null: false, default: "other"
      t.string :status, null: false, default: "completed"
      t.integer :duration_minutes
      t.string :source_app
      t.string :reference_url
      t.text :notes
      t.timestamps
    end

    add_index :daily_tasks, [ :user_id, :task_date ]
    add_index :daily_tasks, :task_date
  end
end
