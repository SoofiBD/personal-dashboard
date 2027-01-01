# frozen_string_literal: true

class AiProviderStatus
  Result = Data.define(:code, :message) do
    def available?
      code == :ok
    end
  end

  def self.check(model:)
    AiGeminiClient.generate(
      model: model,
      body: {contents: [{role: "user", parts: [{text: "Reply with OK."}]}], generationConfig: {maxOutputTokens: 8}},
      read_timeout: 10
    )
    result(:ok)
  rescue AiGeminiClient::Error => error
    Rails.logger.warn(event: "ai_provider_check_failed", code: error.code, detail: error.message) unless error.code == :missing
    result(error.code)
  end

  def self.result(code)
    Result.new(code: code, message: (code == :ok) ? I18n.t("ai_assistant.connected") : I18n.t(code, scope: "ai_assistant.errors"))
  end
  private_class_method :result
end
