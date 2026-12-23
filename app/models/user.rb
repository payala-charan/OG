class User < ApplicationRecord
  has_secure_password
  enum :role, { member: "member", admin: "admin" }, default: :member, validate: true
  has_many :daily_tasks, dependent: :destroy
  has_many :validation_records, dependent: :destroy
  has_many :tally_validation_records, dependent: :destroy
  has_many :insurance_preference_validation_runs, dependent: :destroy
  has_many :fat_validation_runs, dependent: :destroy
  has_many :margin_report_validation_runs, dependent: :destroy
  has_many :cost_analytics_validation_runs, dependent: :destroy
  has_many :cost_analytics_detail_runs, dependent: :destroy
  has_many :cost_analytics_comparison_runs, dependent: :destroy
  has_many :fiq_automation_runs, dependent: :nullify
  validates :email, presence: true, uniqueness: true
  validates :password, presence: true, length: { minimum: 6 }, if: :password
  has_one :github_account, dependent: :destroy
  has_one :gmail_connection, dependent: :destroy
  has_many :gmail_extractions, dependent: :destroy
end
