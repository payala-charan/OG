class DailyTask < ApplicationRecord
  CATEGORIES = {
    "production"       => "Production",
    "staging"          => "Staging",
    "local"            => "Local",
    "sheet_validation" => "Sheet Validation",
    "sheet_updation"   => "Sheet Updation",
    "other"            => "Other"
  }.freeze

  WORK_SESSIONS = {
    "morning"   => "Morning",
    "afternoon" => "Afternoon",
    "full_day"  => "Full Day"
  }.freeze

  STATUSES = {
    "completed"   => "Completed",
    "in_progress" => "In progress",
    "blocked"     => "Blocked"
  }.freeze

  belongs_to :user

  validates :task_date, presence: true
  validates :title, presence: true, length: { maximum: 200 }
  validates :category, inclusion: { in: CATEGORIES.keys }
  validates :status, inclusion: { in: STATUSES.keys }
  validates :work_session, inclusion: { in: WORK_SESSIONS.keys, message: "must be Morning, Afternoon or Full Day" }
  validates :source_app, length: { maximum: 100 }
  validates :notes, length: { maximum: 5000 }
  validates :reference_url, length: { maximum: 2000 },
                            format: { with: %r{\Ahttps?://\S+\z}i, message: "must start with http:// or https://" },
                            allow_blank: true
  validate :task_date_not_in_future

  scope :on, ->(date) { where(task_date: date) }
  scope :recent_first, -> { order(task_date: :desc, created_at: :desc) }

  def category_label = CATEGORIES.fetch(category, category.to_s.humanize)
  def status_label   = STATUSES.fetch(status, status.to_s.humanize)
  def work_session_label = WORK_SESSIONS.fetch(work_session, work_session.to_s.humanize)

  private

  def task_date_not_in_future
    errors.add(:task_date, "can't be in the future") if task_date.present? && task_date > Date.current
  end
end
