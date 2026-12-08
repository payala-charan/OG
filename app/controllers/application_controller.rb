class ApplicationController < ActionController::Base
  include Pundit::Authorization

  rescue_from Pundit::NotAuthorizedError do
    redirect_back fallback_location: features_path, alert: "You are not authorized to perform that action."
  end

  before_action :require_login
  helper_method :current_user, :logged_in?, :current_user_admin?

  def current_user
    @current_user ||= User.find_by(id: session[:user_id])
  end

  def current_user_admin?
    current_user&.admin? || false
  end

  def logged_in?
    current_user.present?
  end

  def require_login
    redirect_to login_path, alert: "Please log in first" unless logged_in?
  end
  # Only allow modern browsers supporting webp images, web push, badges, import maps, CSS nesting, and CSS :has.
  allow_browser versions: :modern
end
