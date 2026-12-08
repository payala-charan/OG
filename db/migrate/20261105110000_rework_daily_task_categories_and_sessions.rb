class ReworkDailyTaskCategoriesAndSessions < ActiveRecord::Migration[8.0]
  OLD_TO_NEW = {
    "production_testing"      => "production",
    "deployment"              => "production",
    "data_validation"         => "sheet_validation",
    "biosimilar_sheet_update" => "sheet_updation",
    "pricing_catalog_upload"  => "sheet_updation",
    "support"                 => "other",
    "meeting"                 => "other"
  }.freeze

  def up
    add_column :daily_tasks, :work_session, :string, null: false, default: "full_day"
    remove_column :daily_tasks, :duration_minutes

    OLD_TO_NEW.each do |old, new|
      execute "UPDATE daily_tasks SET category = #{quote(new)} WHERE category = #{quote(old)}"
    end
  end

  def down
    add_column :daily_tasks, :duration_minutes, :integer
    remove_column :daily_tasks, :work_session
  end

  private

  def quote(value) = connection.quote(value)
end
