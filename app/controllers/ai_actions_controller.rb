# frozen_string_literal: true

class AiActionsController < ApplicationController
  before_action :require_authentication
  before_action :prevent_sensitive_caching
  before_action :require_workspace_edit_permission
  before_action :set_action

  def approve
    result = AiActionExecutor.new(@action).execute!
    audit_security_event("ai_action_executed", action_id: @action.id, action_type: @action.action_type, result: result)
    redirect_to ai_assistant_path, notice: t("ai_assistant.actions.approved")
  rescue AiActionExecutor::Error => e
    audit_security_event("ai_action_failed", action_id: @action.id, action_type: @action.action_type)
    redirect_to ai_assistant_path, alert: e.message
  end

  def reject
    return redirect_to ai_assistant_path, alert: t("ai_assistant.actions.not_pending") unless @action.status == "pending"
    if @action.expired?
      @action.expire_if_needed!
      return redirect_to ai_assistant_path, alert: t("ai_assistant.actions.expired")
    end

    @action.update!(status: "rejected")
    audit_security_event("ai_action_rejected", action_id: @action.id, action_type: @action.action_type)
    redirect_to ai_assistant_path, notice: t("ai_assistant.actions.rejected")
  end

  private

  def require_workspace_edit_permission
    redirect_to ai_assistant_path, alert: t("ai_assistant.actions.forbidden") unless current_user.can_manage_workspace?
  end

  def set_action
    @action = current_user.ai_actions.find(params[:id])
  end
end
