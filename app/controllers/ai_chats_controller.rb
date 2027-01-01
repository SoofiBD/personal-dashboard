# frozen_string_literal: true

class AiChatsController < ApplicationController
  MESSAGE_LIMIT = 6_000
  REQUEST_LIMIT = 30
  REQUEST_WINDOW = 10.minutes

  rescue_from ActionController::InvalidAuthenticityToken, with: :render_signed_out

  before_action :require_authentication
  before_action :prevent_sensitive_caching

  def show
    @conversations = current_user.ai_conversations.order(:created_at).last(40)
    @pending_actions = AiAction.pending_for(current_user)
  end

  def create
    message = params[:message].to_s.strip
    return render_error(:blank, :unprocessable_content) if message.blank?
    return render_error(:too_long, :unprocessable_content) if message.length > MESSAGE_LIMIT

    result = RateLimitCounter.with_attempt(
      key: "ai_chat:#{current_user.id}:#{request.remote_ip}",
      limit: REQUEST_LIMIT,
      window: REQUEST_WINDOW
    ) { :invalid }
    if result == :throttled
      audit_security_event("ai_chat_throttled")
      response.set_header("Retry-After", REQUEST_WINDOW.to_i.to_s)
      return render_error(:throttled, :too_many_requests)
    end

    reply = AiAssistantService.new(user: current_user).ask(message)
    render json: {response: reply, pending_html: render_to_string(partial: "pending_actions", formats: :html, locals: {actions: AiAction.pending_for(current_user)})}
  rescue AiAssistantService::Error => e
    audit_security_event("ai_chat_failed", error_class: e.class.name, code: e.code)
    render_error(e.code, :service_unavailable)
  end

  def destroy
    current_user.ai_conversations.delete_all
    render json: {success: true}
  end

  private

  def render_error(code, status)
    render json: {code: code, error: t(code, scope: "ai_assistant.errors")}, status: status
  end

  # The chat sends JSON: a redirect to the sign-in page or an HTML error would hide what happened.
  def require_authentication
    return super if request.get? || authenticated?

    render_signed_out
  end

  def render_signed_out
    session[:return_to] = ai_assistant_path
    set_locale
    render_error(:signed_out, :unauthorized)
  end
end
