# frozen_string_literal: true

class CostAnalyticsDetailsController < ApplicationController
  before_action :require_login
  before_action :set_run, only: [ :show, :validate ]

  def index
    @runs = current_user.cost_analytics_detail_runs.order(created_at: :desc).limit(25)
    @team_options = FatValidation::FatEnvironment.team_options
    @watched_run = current_user.cost_analytics_detail_runs.find_by(id: params[:run_id]) if params[:run_id].present?
    @worker_running = CostAnalyticsValidation.worker_running?
  end

  def create
    team_id = params[:team_id].to_s
    environment = params[:environment].to_s
    unless FatValidation::FatEnvironment::TEAMS.key?(team_id)
      redirect_to cost_analytics_details_path, alert: "Choose a team." and return
    end
    unless CostAnalyticsValidation::ENVIRONMENTS.include?(environment)
      redirect_to cost_analytics_details_path, alert: "Choose Staging or Production." and return
    end

    FatValidation::FatEnvironment.new(environment: environment, team_id: team_id).credentials

    run = current_user.cost_analytics_detail_runs.create!(
      team_id: team_id,
      environment: environment,
      status: :pending,
      visible: FatValidationsController.local_browser?(request.host),
      progress_message: "Queued"
    )
    CostAnalyticsDetailJob.perform_async(run.id)
    redirect_to cost_analytics_details_path(run_id: run.id), notice: start_notice(run)
  rescue FatValidation::ConfigurationError => e
    redirect_to cost_analytics_details_path, alert: e.message
  rescue RedisClient::CannotConnectError
    run&.update!(status: :failed, progress_message: "Failed", error_message: "Redis is not running, so the Sidekiq job could not be queued.")
    redirect_to cost_analytics_details_path, alert: "Redis is not running. Start Redis and `bundle exec sidekiq`, then try again."
  end

  def show
    respond_to do |format|
      format.html
      format.json { render json: @run.status_payload }
    end
  end

  def validate
    unless @run.completed?
      redirect_to cost_analytics_detail_path(@run), alert: "The pull has to finish before validation." and return
    end
    if @run.validation_in_progress?
      redirect_to cost_analytics_detail_path(@run), alert: "Validation is already running." and return
    end

    @run.update!(validation_status: "pending", validation_message: "Queued", validation_error: nil)
    CostAnalyticsDetailValidationJob.perform_async(@run.id)
    waiting = CostAnalyticsValidation.worker_running? ? "" : " No Sidekiq worker is running yet; start `bundle exec sidekiq` to begin."
    redirect_to cost_analytics_detail_path(@run), notice: "Database validation queued for #{@run.environment}.#{waiting}"
  rescue RedisClient::CannotConnectError
    @run.update!(validation_status: "failed", validation_message: "Failed", validation_error: "Redis is not running, so the Sidekiq job could not be queued.")
    redirect_to cost_analytics_detail_path(@run), alert: "Redis is not running. Start Redis and `bundle exec sidekiq`, then try again."
  end

  private

  def set_run
    @run = current_user.cost_analytics_detail_runs.find(params[:id])
  end

  def start_notice(run)
    where = run.visible ? "Chrome opens on this computer and walks every generic group." : "The environment is read in the background."
    waiting = CostAnalyticsValidation.worker_running? ? "" : " No Sidekiq worker is running yet; start `bundle exec sidekiq` to begin."
    "Cost Analytics detail pull started for #{run.environment}. #{where}#{waiting}"
  end
end
