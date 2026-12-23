# frozen_string_literal: true

class FiqAutomationsController < ApplicationController
  before_action :require_login
  before_action :set_run, only: [ :show, :stop, :resume, :review, :export, :screenshot ]

  PER_PAGE = 200
  XLSX = "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet"

  def index
    @runs = current_user.fiq_automation_runs.order(created_at: :desc).limit(25)
    @team_options = FatValidation::FatEnvironment.team_options
    @watched_run = current_user.fiq_automation_runs.find_by(id: params[:run_id]) if params[:run_id].present?
    @worker_running = FiqAutomation.worker_running?
    @in_progress = FiqAutomationRun.in_progress.first
    @group_lists = @team_options.to_h { |_label, team_id| [ team_id.to_s, FiqAutomation::GroupCatalog.for_team(team_id) ] }
  end

  # The drug groups the team has in FIQ, for the Drug groups list.
  def groups
    result = FiqAutomation::GroupCatalog.for_team(params[:team_id].to_s)
    render json: { groups: result.groups, error: result.error }
  end

  # Starts (or restarts) the AI review of a scenario run's failures.
  def review
    unless @run.scenarios? && @run.finished?
      redirect_to fiq_automation_path(@run), alert: "The AI review is for finished scenario runs." and return
    end

    @run.update_columns(ai_review: { "status" => "queued" }, updated_at: Time.current)
    begin
      FiqAutomationReviewJob.perform_async(@run.id)
      notice = FiqAutomation.worker_running? ? "AI review started. This page refreshes until it is ready." : "AI review queued. Start `bundle exec sidekiq` to run it."
    rescue RedisClient::CannotConnectError
      FiqAutomation::AiReview.new(@run).call
      notice = "AI review finished."
    end
    redirect_to fiq_automation_path(@run, anchor: "ai-review"), notice: notice
  end

  def create
    team_id = params[:team_id].to_s
    unless FatValidation::FatEnvironment::TEAMS.key?(team_id)
      redirect_to fiq_automations_path, alert: "Choose the credentials to sign in to FIQ with." and return
    end

    # Refuses anything but FIQ on this computer before a run exists.
    fiq = FiqAutomation.environment_for(team_id)
    fiq.credentials
    if FiqAutomationRun.in_progress?
      redirect_to fiq_automations_path, alert: "A run is already in progress. Wait for it to finish or stop it first." and return
    end

    run = current_user.fiq_automation_runs.build(run_attributes(team_id, fiq.base_url))
    unless run.save
      redirect_to fiq_automations_path, alert: run.errors.full_messages.to_sentence and return
    end

    FiqAutomationJob.perform_async(run.id)
    redirect_to fiq_automations_path(run_id: run.id), notice: start_notice(run)
  rescue FiqAutomation::ConfigurationError, FatValidation::ConfigurationError => e
    redirect_to fiq_automations_path, alert: e.message
  rescue ActiveRecord::RecordNotUnique
    redirect_to fiq_automations_path, alert: "A run is already in progress. Wait for it to finish or stop it first."
  rescue RedisClient::CannotConnectError
    run&.update!(status: :failed, progress_message: "Failed", error_message: "Redis is not running, so the Sidekiq job could not be queued.", finished_at: Time.current)
    redirect_to fiq_automations_path, alert: "Redis is not running. Start Redis and `bundle exec sidekiq`, then try again."
  end

  def show
    scope = @run.combinations.with_status(params[:status]).with_strategy(params[:strategy])
    respond_to do |format|
      format.html do
        @status_counts = @run.status_counts
        if @run.scenarios?
          @explainer = FiqAutomation::ScenarioExplainer.new(@run)
          @findings = @explainer.findings
          @ai_review = @run.ai_review || {}
          @ai_by_key = Array(@ai_review["findings"]).index_by { |review| review["key"] }
          @combinations = @explainer.combinations.select do |combination|
            (params[:status].blank? || combination.status == params[:status]) && (params[:strategy].blank? || combination.strategy == params[:strategy])
          end
          render :scenarios and return
        end

        @filtered_total = scope.count
        @page = [ params[:page].to_i, 1 ].max
        @combinations = scope.order(:seq).offset((@page - 1) * PER_PAGE).limit(PER_PAGE)
        @status_counts = @run.status_counts
      end
      format.json { render json: @run.status_payload }
    end
  end

  def stop
    if @run.pending?
      @run.update!(status: :stopped, stop_requested: true, finished_at: Time.current, progress_message: "Stopped before it started.")
      redirect_to fiq_automation_path(@run), notice: "Run stopped." and return
    end
    unless @run.running?
      redirect_to fiq_automation_path(@run), alert: "This run is not running." and return
    end

    @run.update!(stop_requested: true, progress_message: "Stopping after the current combination.")
    if FiqAutomation.worker_running?
      redirect_to fiq_automation_path(@run), notice: "The run stops after the current combination."
    else
      # Nothing is working on it, so nothing can finish a combination.
      @run.update!(status: :stopped, finished_at: Time.current, progress_message: "Stopped. No worker was running it.")
      redirect_to fiq_automation_path(@run), notice: "No Sidekiq worker was running this run, so it is marked stopped."
    end
  end

  def resume
    unless @run.resumable?
      redirect_to fiq_automation_path(@run), alert: "Only a stopped or failed run with pending combinations can be resumed." and return
    end
    if FiqAutomationRun.in_progress?
      redirect_to fiq_automation_path(@run), alert: "Another run is already in progress." and return
    end

    FiqAutomation.assert_local_url!(@run.base_url)
    @run.update!(status: :pending, stop_requested: false, error_message: nil, finished_at: nil, progress_message: "Queued to resume")
    FiqAutomationJob.perform_async(@run.id)
    redirect_to fiq_automations_path(run_id: @run.id), notice: "Resuming from the pending combinations. Saved ones are not saved again."
  rescue FiqAutomation::ConfigurationError => e
    redirect_to fiq_automation_path(@run), alert: e.message
  rescue ActiveRecord::RecordNotUnique
    redirect_to fiq_automation_path(@run), alert: "Another run is already in progress."
  rescue RedisClient::CannotConnectError
    @run.update!(status: :failed, progress_message: "Failed", error_message: "Redis is not running, so the Sidekiq job could not be queued.", finished_at: Time.current)
    redirect_to fiq_automation_path(@run), alert: "Redis is not running. Start Redis and `bundle exec sidekiq`, then try again."
  end

  def export
    scope = @run.combinations.with_status(params[:status]).with_strategy(params[:strategy]).order(:seq)
    export = FiqAutomation::ResultsExport.new(@run, scope)
    case params[:format]
    when "csv"
      send_data export.csv, filename: export.filename("csv"), type: "text/csv", disposition: "attachment"
    when "xlsx"
      send_data export.xlsx, filename: export.filename("xlsx"), type: XLSX, disposition: "attachment"
    else
      head :not_found
    end
  end

  def screenshot
    combination = @run.combinations.find(params[:combination_id])
    path = combination.screenshot_path.present? ? Rails.root.join(combination.screenshot_path) : nil
    root = Rails.root.join("storage", "fiq_automation")
    unless path && path.to_s.start_with?("#{root}/") && File.file?(path)
      head :not_found and return
    end

    send_file path, type: "image/png", disposition: "inline"
  end

  private

  def set_run
    @run = current_user.fiq_automation_runs.find(params[:id])
  end

  def run_attributes(team_id, base_url)
    {
      team_id: team_id,
      base_url: base_url,
      status: :pending,
      visible: FatValidationsController.local_browser?(request.host),
      dry_run: ActiveModel::Type::Boolean.new.cast(params[:dry_run]) || false,
      groups: groups_param,
      quarter: params[:quarter].to_s.squish,
      strategies: strategies_param,
      seed: params[:seed].to_s.strip.presence || 1,
      max_combinations: params[:max_combinations].to_s.strip.presence || FiqAutomation::DEFAULT_MAX_COMBINATIONS,
      progress_message: "Queued"
    }.merge(scenario_attributes)
  end

  def scenario_attributes
    mode = params[:mode].to_s.presence_in(FiqAutomation::MODES) || "combinations"
    return { mode: mode } unless mode == "scenarios"

    boolean = ActiveModel::Type::Boolean.new
    {
      mode: mode,
      full_criteria: boolean.cast(params[:full_criteria]) || false,
      cleanup_versions: boolean.cast(params.fetch(:cleanup_versions, "0")) || false,
      row_tolerance: params[:row_tolerance].to_s.strip.presence || "0.02",
      total_tolerance: params[:total_tolerance].to_s.strip.presence || "1"
    }
  end

  # Ticked groups (groups[]) plus any typed in "Other groups".
  def groups_param
    ticked = params[:groups].is_a?(Array) ? params[:groups] : params[:groups].to_s.split(/[\n,]/)
    typed = params[:other_groups].to_s.split(/[\n,]/)
    groups = (ticked + typed).map { |group| group.to_s.squish }.reject(&:blank?).uniq
    groups.presence || FiqAutomation::DEFAULT_GROUPS.dup
  end

  def strategies_param
    chosen = Array(params[:strategies]).map(&:to_s) & FiqAutomation::STRATEGIES.keys
    params.key?(:strategies) ? chosen : FiqAutomation::STRATEGIES.keys
  end

  def start_notice(run)
    what = if run.dry_run
             "Dry run started: the #{run.scenarios? ? 'scenarios' : 'combinations'} are listed and nothing is saved."
           elsif run.scenarios?
             "Running scenarios in FIQ on #{run.base_url}: export against screen and version against live."
           else
             "Saving versions in FIQ on #{run.base_url}."
           end
    where = run.visible ? " Chrome opens on this computer." : ""
    waiting = FiqAutomation.worker_running? ? "" : " No Sidekiq worker is running yet; start `bundle exec sidekiq` to begin."
    "#{what}#{where}#{waiting}"
  end
end
