require "test_helper"

class DailyTasksControllerTest < ActionDispatch::IntegrationTest
  setup do
    @alice = User.create!(email: "alice-dt@example.com", password: "secret123")
    @bob   = User.create!(email: "bob-dt@example.com", password: "secret123")
    @admin = User.create!(email: "admin-dt@example.com", password: "secret123", role: :admin)
    @bob_task = @bob.daily_tasks.create!(task_date: Date.current, title: "Bob prod smoke test", category: "production")
  end

  def login(user)
    post login_path, params: { email: user.email, password: "secret123" }
  end

  test "requires login" do
    get daily_tasks_path
    assert_redirected_to login_path
  end

  test "log form page shows only inputs, not other users' logs" do
    login @alice
    get new_daily_task_path
    assert_response :success
    assert_select "select[name='daily_task[work_session]'] option", 3
    assert_select "input[type=radio][name='daily_task[category]']", 6
    assert_not_includes response.body, "Bob prod smoke test"
  end

  test "user logs a task and sees only their own" do
    login @alice
    post daily_tasks_path, params: { daily_task: { task_date: Date.current, title: "Uploaded pricing catalog", category: "sheet_updation", work_session: "morning", status: "completed", user_id: @bob.id } }
    assert_redirected_to new_daily_task_path
    assert_equal @alice.id, DailyTask.find_by!(title: "Uploaded pricing catalog").user_id, "user_id param must be ignored"

    get daily_tasks_path
    assert_response :success
    assert_includes response.body, "Uploaded pricing catalog"
    assert_includes response.body, "Morning"
    assert_includes response.body, "Sheet Updation"
    assert_not_includes response.body, "Bob prod smoke test"
  end

  test "rejects unknown session and category" do
    login @alice
    post daily_tasks_path, params: { daily_task: { task_date: Date.current, title: "x", category: "meeting", work_session: "night", status: "completed" } }
    assert_response :unprocessable_entity
    assert_equal 0, @alice.daily_tasks.count
  end

  test "non-admin cannot reach team view" do
    login @alice
    get daily_tasks_path(view: "team", user_id: @bob.id)
    assert_response :success
    assert_not_includes response.body, "Bob prod smoke test"
  end

  test "user cannot edit, update or delete another user's task" do
    login @alice
    get edit_daily_task_path(@bob_task)
    assert_response :not_found
    patch daily_task_path(@bob_task), params: { daily_task: { title: "hacked" } }
    assert_response :not_found
    delete daily_task_path(@bob_task)
    assert_response :not_found
    assert_equal "Bob prod smoke test", @bob_task.reload.title
  end

  test "admin sees all users in team view but cannot edit others" do
    login @admin
    get daily_tasks_path(view: "team")
    assert_response :success
    assert_includes response.body, "Bob prod smoke test"
    assert_includes response.body, @alice.email

    get daily_tasks_path(view: "team", partial: "logs")
    assert_response :success
    assert_includes response.body, "Bob prod smoke test"

    delete daily_task_path(@bob_task)
    assert_response :not_found
    assert DailyTask.exists?(@bob_task.id)
  end

  test "rejects future dates and non-http links" do
    login @alice
    post daily_tasks_path, params: { daily_task: { task_date: Date.current + 1, title: "x", category: "other", work_session: "full_day", status: "completed", reference_url: "javascript:alert(1)" } }
    assert_response :unprocessable_entity
    assert_equal 0, @alice.daily_tasks.count
  end

  test "signup cannot self-assign admin" do
    post signup_path, params: { user: { email: "sneaky@example.com", password: "secret123", password_confirmation: "secret123", role: "admin" } }
    assert User.find_by!(email: "sneaky@example.com").member?
  end

  test "owner can edit and update their own task" do
    login @bob
    get edit_daily_task_path(@bob_task)
    assert_response :success
    patch daily_task_path(@bob_task), params: { daily_task: { title: "Bob prod smoke test v2", status: "blocked", work_session: "afternoon" } }
    assert_redirected_to %r{/daily_tasks\?.*#task-#{@bob_task.id}}
    @bob_task.reload
    assert_equal [ "blocked", "afternoon" ], [ @bob_task.status, @bob_task.work_session ]

    get daily_tasks_path
    assert_select "#task-#{@bob_task.id}"
    assert_select "a[href='#{edit_daily_task_path(@bob_task)}']"
  end

  test "features dashboard links to daily tasks" do
    login @alice
    get features_path
    assert_response :success
    assert_includes response.body, new_daily_task_path
    assert_includes response.body, daily_tasks_path
  end
end
