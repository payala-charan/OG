# Access rules for daily tasks.
# - Every logged-in user can log tasks and see only their own.
# - Admins can additionally read every user's tasks (read-only), so the log stays an honest audit trail.
class DailyTaskPolicy
  attr_reader :user, :record

  def initialize(user, record)
    @user = user
    @record = record
  end

  def index?   = user.present?
  def show?    = owner? || user&.admin?
  def new?     = create?
  def create?  = owner?
  def update?  = owner?
  def edit?    = update?
  def destroy? = owner?

  def team_view? = user&.admin?

  private

  def owner?
    user.present? && record.user_id == user.id
  end

  class Scope
    def initialize(user, scope)
      @user = user
      @scope = scope
    end

    def resolve
      return @scope.none if @user.nil?

      @user.admin? ? @scope.all : @scope.where(user_id: @user.id)
    end
  end
end
