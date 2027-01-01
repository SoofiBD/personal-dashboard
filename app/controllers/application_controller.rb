class ApplicationController < ActionController::Base
  include Pagy::Method

  before_action :set_locale
  before_action :ensure_csp_nonce
  helper_method :current_user, :current_panel_user, :authenticated?, :csp_nonce

  def current_user
    return @current_user if defined?(@current_user)

    candidate = User.find_by(id: session[:user_id])
    @current_user = candidate if candidate &&
      session[:authentication_version].present? &&
      session[:authentication_version].to_i == candidate.authentication_version

    if session[:user_id].present? && @current_user.nil?
      session.delete(:user_id)
      session.delete(:authentication_version)
    end
    @current_user
  end

  def current_panel_user
    current_user
  end

  def authenticated?
    current_user.present?
  end

  def csp_nonce
    session[:csp_nonce]
  end

  private

  def ensure_csp_nonce
    session[:csp_nonce] ||= SecureRandom.base64(32)
  end

  def require_authentication
    return if authenticated?

    if request.get? && request.fullpath.bytesize <= 2048
      session[:return_to] = request.fullpath
    else
      session.delete(:return_to)
    end
    redirect_to new_session_path, alert: I18n.t("backend.sessions.sign_in_required")
  end

  def prevent_sensitive_caching
    response.headers["Cache-Control"] = "no-store"
    response.headers["Pragma"] = "no-cache"
  end

  def audit_security_event(action, details = {})
    Rails.logger.info({
      event: "security_audit",
      action: action,
      user_id: current_user&.id,
      request_id: request.request_id,
      remote_ip: request.remote_ip,
      details: details
    }.to_json)
  end

  def set_locale
    locale = params[:locale] || current_user&.locale || session[:locale] || cookies[:locale] || I18n.default_locale
    locale = I18n.available_locales.map(&:to_s).include?(locale.to_s) ? locale.to_sym : I18n.default_locale
    session[:locale] = locale
    cookies[:locale] = {value: locale.to_s, expires: 1.year.from_now}
    I18n.locale = locale
  end
end
