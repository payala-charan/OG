class DailyTasksController < ApplicationController
  MAX_ROWS = 500
  MAX_RANGE_DAYS = 366
  DEFAULT_RANGE_DAYS = 30

  before_action :set_task, only: [ :edit, :update, :destroy ]

  # Task logs: the user's own entries, or (admins only) every user's entries.
  def index
    load_logs(team_requested: params[:view] == "team")
    render partial: "logs", layout: false if params[:partial] == "logs"
  end

  # Log-a-task page: the input form only.
  def new
    @task = current_user.daily_tasks.build(task_date: Date.current, status: "completed", work_session: "full_day")
    authorize @task
    load_today
  end

  def create
    @task = current_user.daily_tasks.build(task_params)
    authorize @task

    if @task.save
      redirect_to new_daily_task_path, notice: "Task logged for #{@task.task_date.strftime('%b %-d')}."
    else
      flash.now[:alert] = @task.errors.full_messages.to_sentence
      load_today
      render :new, status: :unprocessable_entity
    end
  end

  def edit
    authorize @task
  end

  def update
    authorize @task
    if @task.update(task_params)
      redirect_to logs_path_for(@task), notice: "Task updated."
    else
      flash.now[:alert] = @task.errors.full_messages.to_sentence
      render :edit, status: :unprocessable_entity
    end
  end

  def destroy
    authorize @task
    @task.destroy!
    redirect_back fallback_location: daily_tasks_path, notice: "Task deleted."
  end

  private

  # Only the owner's own rows are reachable for writes; anyone else gets a 404,
  # which also avoids revealing whether another user's task ID exists.
  def set_task
    @task = current_user.daily_tasks.find(params[:id])
  end

  def task_params
    params.require(:daily_task).permit(:task_date, :title, :category, :status, :work_session,
                                       :source_app, :reference_url, :notes)
  end

  def load_today
    @today_tasks = current_user.daily_tasks.on(Date.current).order(created_at: :desc)
  end

  def load_logs(team_requested:)
    @team_view = team_requested && policy(DailyTask).team_view?
    @date_from, @date_to = date_range

    scope = (@team_view ? policy_scope(DailyTask) : current_user.daily_tasks)
              .includes(:user)
              .where(task_date: @date_from..@date_to)

    if @team_view
      @users = User.order(:email).select(:id, :email, :role)
      @selected_user_id = params[:user_id].presence&.to_i
      scope = scope.where(user_id: @selected_user_id) if @selected_user_id
      @team_today = team_today_summary
    end

    @selected_category = params[:category] if DailyTask::CATEGORIES.key?(params[:category])
    @selected_status = params[:status] if DailyTask::STATUSES.key?(params[:status])
    @selected_session = params[:work_session] if DailyTask::WORK_SESSIONS.key?(params[:work_session])
    scope = scope.where(category: @selected_category) if @selected_category
    scope = scope.where(status: @selected_status) if @selected_status
    scope = scope.where(work_session: @selected_session) if @selected_session

    @total_count = scope.count
    @status_counts = scope.group(:status).count
    @tasks = scope.recent_first.limit(MAX_ROWS).to_a
    @tasks_by_date = @tasks.group_by(&:task_date)
  end

  # After an edit, land on the logs with a range that includes the edited task.
  def logs_path_for(task)
    from = [ task.task_date, Date.current - (DEFAULT_RANGE_DAYS - 1) ].min
    daily_tasks_path(from: from, to: Date.current, anchor: "task-#{task.id}")
  end

  def date_range
    to = parse_date(params[:to]) || Date.current
    from = parse_date(params[:from]) || (to - (DEFAULT_RANGE_DAYS - 1))
    from, to = to, from if from > to
    from = to - MAX_RANGE_DAYS if (to - from) > MAX_RANGE_DAYS
    [ from, to ]
  end

  def parse_date(value)
    Date.iso8601(value.to_s) if value.present?
  rescue Date::Error
    nil
  end

  def team_today_summary
    counts = DailyTask.on(Date.current).group(:user_id).count
    last_at = DailyTask.on(Date.current).group(:user_id).maximum(:created_at)
    @users.map do |u|
      { user: u, count: counts.fetch(u.id, 0), last_at: last_at[u.id] }
    end.sort_by { |row| [ -row[:count], row[:user].email ] }
  end
end
