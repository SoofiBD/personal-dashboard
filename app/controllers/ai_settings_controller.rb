# frozen_string_literal: true

class AiSettingsController < ApplicationController
  before_action :require_authentication
  before_action :prevent_sensitive_caching

  def show
    @user = current_user
    @gemini_status = AiProviderStatus.check(model: AiAssistantService.model_for(@user))
  end

  def update
    model = params.dig(:user, :ai_model).to_s.strip

    # Blank means "use the default model".
    unless model.match?(/\A[a-zA-Z0-9._-]{0,200}\z/)
      @user = current_user
      @user.errors.add(:base, t("ai_assistant.settings.invalid_model"))
      @gemini_status = AiProviderStatus.check(model: AiAssistantService.model_for(@user))
      return render :show, status: :unprocessable_content
    end

    current_user.update!(ai_model: model.presence)
    redirect_to ai_settings_path, notice: t("ai_assistant.settings.saved")
  end
end
