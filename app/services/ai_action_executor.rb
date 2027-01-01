# frozen_string_literal: true

# Applies a user-approved AiAction through the tool that proposed it (see AiTool::ACTIONS).
class AiActionExecutor
  class Error < StandardError; end

  def initialize(action)
    @action = action
    @user = action.user
  end

  def execute!
    action.with_lock do
      raise Error, I18n.t("ai_assistant.actions.not_pending") unless action.status == "pending"
      raise Error, I18n.t("ai_assistant.actions.forbidden") unless user.can_manage_workspace?
      if action.expired?
        action.expire_if_needed!
        raise Error, I18n.t("ai_assistant.actions.expired")
      end
      tool = AiTool.for_action(action.action_type) || raise(Error, I18n.t("ai_assistant.actions.failed"))

      action.update!(status: "approved")
      result = ApplicationRecord.transaction { tool.new(user: user).apply(action) }
      action.update!(status: "executed", executed_at: Time.current, result: result)
      result
    end
  rescue Error
    raise
  rescue ActiveRecord::RecordNotFound
    raise Error, I18n.t("ai_assistant.actions.record_gone")
  rescue
    action.update!(status: "failed", error_message: I18n.t("ai_assistant.actions.failed")) if action.persisted?
    raise Error, I18n.t("ai_assistant.actions.failed")
  end

  private

  attr_reader :action, :user
end
