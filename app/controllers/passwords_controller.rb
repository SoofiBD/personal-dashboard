class PasswordsController < ApplicationController
  RESET_ATTEMPT_LIMIT = 3
  RESET_ATTEMPT_WINDOW = 60.minutes
  TOKEN_EXPIRY = 2.hours
  RECOVERY_ATTEMPT_LIMIT = 5
  RECOVERY_ATTEMPT_WINDOW = 15.minutes

  layout "authentication"
  before_action :prevent_sensitive_caching
  before_action :require_no_authentication, only: %i[new create edit update recovery recover]
  before_action :set_user_by_token, only: %i[edit update]

  def new
  end

  def create
    email = params[:email].to_s.strip.downcase.first(254)
    user = User.find_by(email: email)

    result = RateLimitCounter.with_attempt(
      key: "password_reset:#{request.remote_ip}:#{email}",
      limit: RESET_ATTEMPT_LIMIT,
      window: RESET_ATTEMPT_WINDOW
    ) do
      :counted # :valid would clear the counter and the limit would never be reached
    end

    if result == :throttled
      audit_security_event("password_reset_throttled", email: email)
      response.set_header("Retry-After", RESET_ATTEMPT_WINDOW.to_i.to_s)
      render "sessions/throttled", status: :too_many_requests, locals: {minutes: RESET_ATTEMPT_WINDOW.in_minutes.to_i}
      return
    end

    if user&.email.present? && PasswordMailer.configured?
      begin
        token = user.generate_password_reset_token!
        PasswordMailer.reset(user, token).deliver_now
        audit_security_event("password_reset_requested", user_id: user.id)
      rescue => error
        user.clear_password_reset_token!
        Rails.logger.warn(event: "password_reset_delivery_failed", error_class: error.class.name)
        audit_security_event("password_reset_delivery_failed", user_id: user.id)
      end
    elsif user&.email.present?
      audit_security_event("password_reset_unavailable", user_id: user.id)
    else
      audit_security_event("password_reset_requested_unknown_email", email: email)
    end

    redirect_to confirm_password_path, notice: I18n.t("backend.passwords.reset_sent")
  end

  def confirm
  end

  def edit
  end

  def recovery
  end

  def recover
    code = params[:recovery_code].to_s.strip
    credentials = params[:user].is_a?(ActionController::Parameters) ? params[:user] : {}
    outcome = RateLimitCounter.with_attempt(
      key: "password_recovery:#{request.remote_ip}",
      limit: RECOVERY_ATTEMPT_LIMIT,
      window: RECOVERY_ATTEMPT_WINDOW
    ) do
      @user = User.find_by(recovery_code_digest: Digest::SHA256.hexdigest(code)) if code.present?
      @user ? :valid : :invalid
    end

    if outcome == :throttled
      response.set_header("Retry-After", RECOVERY_ATTEMPT_WINDOW.to_i.to_s)
      render "sessions/throttled", status: :too_many_requests, locals: {minutes: RECOVERY_ATTEMPT_WINDOW.in_minutes.to_i}
      return
    end

    unless @user
      audit_security_event("password_recovery_invalid_code")
      @error = t("backend.passwords.invalid_recovery_code")
      render :recovery, status: :unprocessable_content
      return
    end

    if credentials[:password].blank? || credentials[:password_confirmation].blank? || credentials[:password] != credentials[:password_confirmation]
      @error = t("backend.passwords.confirmation_required")
      render :recovery, status: :unprocessable_content
      return
    end

    @user.assign_attributes(password: credentials[:password], password_confirmation: credentials[:password_confirmation])
    @user.authentication_version += 1
    @user.password_reset_digest = nil
    @user.password_reset_sent_at = nil
    if @user.save
      audit_security_event("password_recovery_completed", user_id: @user.id)
      reset_session
      redirect_to new_session_path, notice: t("backend.passwords.updated")
    else
      @error = @user.errors.full_messages.to_sentence
      render :recovery, status: :unprocessable_content
    end
  end

  def update
    if @user.password_reset_token_expired?
      audit_security_event("password_reset_token_expired", user_id: @user.id)
      redirect_to new_password_path, alert: I18n.t("backend.passwords.token_expired")
      return
    end

    credentials = params.fetch(:user, {})
    if credentials[:password].blank? || credentials[:password_confirmation].blank?
      @user.errors.add(:password, I18n.t("backend.passwords.blank"))
      render :edit, status: :unprocessable_content
      return
    end

    if credentials[:password] != credentials[:password_confirmation]
      @user.errors.add(:password_confirmation, I18n.t("backend.passwords.mismatch"))
      render :edit, status: :unprocessable_content
      return
    end

    @user.assign_attributes(password: credentials[:password], password_confirmation: credentials[:password_confirmation])
    @user.authentication_version += 1
    if @user.save
      @user.clear_password_reset_token!
      audit_security_event("password_reset_completed", user_id: @user.id)
      reset_session
      redirect_to new_session_path, notice: I18n.t("backend.passwords.updated")
    else
      render :edit, status: :unprocessable_content
    end
  end

  private

  def require_no_authentication
    redirect_to root_path if authenticated?
  end

  def set_user_by_token
    token = params[:token].to_s
    @user = User.find_by(password_reset_digest: Digest::SHA256.hexdigest(token)) if token.present?

    unless @user
      audit_security_event("password_reset_invalid_token")
      redirect_to new_password_path, alert: I18n.t("backend.passwords.invalid_token")
    end
  end
end
