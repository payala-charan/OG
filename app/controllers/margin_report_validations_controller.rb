# frozen_string_literal: true

class MarginReportValidationsController < ApplicationController
  before_action :require_login
  before_action :set_run, only: [ :show, :download ]

  XLSX = "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet"

  def index
    @runs = current_user.margin_report_validation_runs.order(created_at: :desc).limit(25)
    @team_options = FatValidation::FatEnvironment.team_options
    @watched_run = current_user.margin_report_validation_runs.find_by(id: params[:run_id]) if params[:run_id].present?
    @worker_running = MarginReportValidation::Dispatcher.worker_running?
  end

  def create
    team_id = params[:team_id].to_s
    unless FatValidation::FatEnvironment::TEAMS.key?(team_id)
      redirect_to margin_report_validations_path, alert: "Choose a team." and return
    end

    MarginReportValidation::ENVIRONMENTS.each do |environment|
      FatValidation::FatEnvironment.new(environment: environment, team_id: team_id).credentials
    end

    run = current_user.margin_report_validation_runs.create!(
      team_id: team_id,
      status: :pending,
      visible: FatValidationsController.local_browser?(request.host),
      progress_message: "Queued"
    )
    MarginReportValidation::Dispatcher.start(run)
    redirect_to margin_report_validations_path(run_id: run.id), notice: start_notice(run)
  rescue FatValidation::ConfigurationError => e
    redirect_to margin_report_validations_path, alert: e.message
  rescue RedisClient::CannotConnectError
    run&.update!(status: :failed, progress_message: "Failed", error_message: "Redis is not running, so the Sidekiq jobs could not be queued.")
    redirect_to margin_report_validations_path, alert: "Redis is not running. Start Redis and `bundle exec sidekiq`, then try again."
  end

  def show
    respond_to do |format|
      format.html
      format.json { render json: @run.status_payload }
    end
  end

  def download
    path = @run.file_path(params[:kind])
    if path.nil?
      redirect_to margin_report_validation_path(@run), alert: "That workbook is not available yet." and return
    end

    send_file path, filename: path.basename.to_s, type: XLSX, disposition: "attachment"
  end

  private

  def set_run
    @run = current_user.margin_report_validation_runs.find(params[:id])
  end

  def start_notice(run)
    where = run.visible ? "Two Chrome windows open on this computer, one for staging and one for production." : "Both environments are read in the background."
    waiting = MarginReportValidation::Dispatcher.worker_running? ? "" : " No Sidekiq worker is running yet; start `bundle exec sidekiq` to begin."
    "Margin Report validation started. #{where}#{waiting}"
  end
end
