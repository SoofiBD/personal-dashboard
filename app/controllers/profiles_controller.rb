class ProfilesController < ApplicationController
  PASSWORD_ATTEMPT_LIMIT = 10
  PASSWORD_ATTEMPT_WINDOW = 15.minutes

  before_action :require_authentication
  before_action :prevent_sensitive_caching

  def show
    @user = current_user
  end

  def update
    @user = current_user
    return change_password if params.require(:user).key?(:current_password)

    if @user.update(profile_params)
      session[:locale] = @user.locale
      I18n.locale = @user.locale
      redirect_to profile_path, notice: I18n.t("backend.profiles.updated")
    else
      render :show, status: :unprocessable_content
    end
  end

  def recovery_code
    @user = current_user
    @recovery_code = @user.generate_recovery_code!
    audit_security_event("recovery_code_created", user_id: @user.id)
    render :show
  end

  private

  def change_password
    @password_form = true
    credentials = params.require(:user).permit(:current_password, :password, :password_confirmation)
    result = RateLimitCounter.with_attempt(key: "password-change:#{@user.id}", limit: PASSWORD_ATTEMPT_LIMIT, window: PASSWORD_ATTEMPT_WINDOW) do
      @user.authenticate(credentials[:current_password].to_s) ? :valid : :invalid
    end

    if result != :valid
      audit_security_event("password_change_#{result}")
      @user.errors.add(:base, t("profile.password_#{result}", minutes: PASSWORD_ATTEMPT_WINDOW.in_minutes.to_i))
    elsif credentials[:password].blank?
      @user.errors.add(:password, :blank)
    else
      @user.assign_attributes(password: credentials[:password], password_confirmation: credentials[:password_confirmation].to_s)
      @user.authentication_version += 1
      if @user.save
        session[:authentication_version] = @user.authentication_version
        audit_security_event("password_changed")
        return redirect_to(profile_path, notice: t("profile.password_changed"))
      end
    end

    render :show, status: (result == :throttled) ? :too_many_requests : :unprocessable_content
  end

  def profile_params
    params.require(:user).permit(:name, :email, :currency, :time_zone, :locale, :theme_preference)
  end
end
