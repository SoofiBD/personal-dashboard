class UsersController < ApplicationController
  before_action :require_authentication
  before_action :require_owner
  before_action :prevent_sensitive_caching
  before_action :set_user, only: %i[edit update]

  def index
    @users = User.order(:role, :name)
  end

  def new
    @user = User.new(currency: current_user.currency, time_zone: current_user.time_zone, locale: current_user.locale, role: "editor")
  end

  def create
    @user = User.new(user_params)
    @user.role = role_param || "editor"
    if @user.password.present? && @user.save
      audit_security_event("user_created", target_user_id: @user.id, role: @user.role)
      redirect_to users_path, notice: I18n.t("backend.users.created")
    else
      @user.errors.add(:password, :blank) if @user.password.blank?
      render :new, status: :unprocessable_content
    end
  end

  def update
    if @user == current_user && role_param.present? && role_param != "owner"
      @user.errors.add(:role, I18n.t("backend.users.cannot_remove_owner"))
      render :edit, status: :unprocessable_content
    elsif update_user
      audit_security_event("user_updated", target_user_id: @user.id, role: @user.role)
      redirect_to users_path, notice: I18n.t("backend.users.updated")
    else
      render :edit, status: :unprocessable_content
    end
  end

  private

  def require_owner
    return if current_user&.owner?

    redirect_to finance_root_path, alert: I18n.t("backend.users.owner_only")
  end

  def set_user
    @user = User.find(params[:id])
  end

  def user_params
    permitted = params.require(:user).permit(:name, :email, :currency, :time_zone, :locale, :password, :password_confirmation)
    permitted.delete(:password) if permitted[:password].blank?
    permitted.delete(:password_confirmation) if permitted[:password_confirmation].blank?
    permitted
  end

  def role_param
    params.dig(:user, :role).presence
  end

  def update_user
    @user.assign_attributes(user_params)
    @user.role = role_param if role_param
    @user.authentication_version += 1 if @user.password_digest_changed? # signs out every open session
    return false unless @user.save

    session[:authentication_version] = @user.authentication_version if @user == current_user
    true
  end
end
