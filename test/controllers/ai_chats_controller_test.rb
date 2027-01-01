require "test_helper"

class AiChatsControllerTest < PersonalFinance::IntegrationTest
  test "answers with the reply and the cards waiting for approval" do
    AiAction.propose!(user: User.dashboard_owner, action_type: "finance.delete_subscription", payload: {"id" => SecureRandom.uuid}, summary: "Aboneliği sil: Netflix")

    gemini(->(**) { {"candidates" => [{"content" => {"parts" => [{"text" => "Merhaba"}]}}]} }) { send_message("Selam") }

    assert_response :success
    assert_equal "Merhaba", response.parsed_body["response"]
    assert_includes response.parsed_body["pending_html"], "Aboneliği sil: Netflix"
  end

  test "approval cards are written in the user's language" do
    user = User.dashboard_owner
    item = user.learning_items.create!(title: "Graphs", track: "interview", kind: "topic", status: "planned", difficulty: "medium", position: 1, confidence: 0, estimated_minutes: 30)
    {tr: ["Çalışma kaydı ekle: Graphs", "Çözdüm"], en: ["Log a practice session: Graphs", "Solved"]}.each do |locale, (summary, outcome)|
      AiAction.delete_all
      I18n.with_locale(locale) { LearningTool.new(user: user).record_attempt(item_id: item.id, outcome: "solved", minutes: 20, confidence: 3) }

      get ai_assistant_path(locale: locale)

      assert_select ".approval-card h3", summary
      assert_select ".approval-card dd", {text: outcome, count: 1}
      assert_select ".approval-card dd" do |values|
        assert values.all? { |value| value.text == value.text.strip }
      end
    end
  end

  test "explains provider failures as JSON in the user's language" do
    %i[missing model_missing timeout quota].each do |code|
      %i[tr en].each do |locale|
        gemini(->(**) { raise AiGeminiClient::Error.new(code) }) { send_message("Selam", locale: locale) }
        assert_response :service_unavailable
        assert_equal({"code" => code.to_s, "error" => I18n.t("ai_assistant.errors.#{code}", locale: locale)}, response.parsed_body)
      end
    end
  end

  test "rejects blank, overlong and too frequent messages with a reason" do
    send_message(" ")
    assert_equal [422, "blank"], [response.status, response.parsed_body["code"]]
    send_message("a" * (AiChatsController::MESSAGE_LIMIT + 1))
    assert_equal [422, "too_long"], [response.status, response.parsed_body["code"]]

    RateLimitCounter.stub(:with_attempt, :throttled) { send_message("Selam") }
    assert_equal [429, "throttled"], [response.status, response.parsed_body["code"]]
  end

  test "an ended session answers with JSON instead of the sign-in page" do
    delete session_path
    send_message("Selam")
    assert_equal [401, "signed_out"], [response.status, response.parsed_body["code"]]
    get ai_assistant_path
    assert_redirected_to new_session_path
  end

  test "a lost session cookie answers the same way instead of an HTML error" do
    previous = ActionController::Base.allow_forgery_protection
    ActionController::Base.allow_forgery_protection = true
    send_message("Selam")
    assert_equal [401, "signed_out"], [response.status, response.parsed_body["code"]]
  ensure
    ActionController::Base.allow_forgery_protection = previous
  end

  test "says what to do and blocks sending while no key is configured" do
    previous = ENV.delete("GEMINI_API_KEY")
    get ai_assistant_path
    assert_select ".notice-panel", text: /GEMINI_API_KEY/
    assert_select "[data-ai-form] button[disabled]"

    ENV["GEMINI_API_KEY"] = "test-key"
    get ai_assistant_path
    assert_select ".notice-panel", count: 0
    assert_select "[data-ai-form] button:not([disabled])"
    assert_not_includes response.body, "test-key"
  ensure
    previous ? ENV["GEMINI_API_KEY"] = previous : ENV.delete("GEMINI_API_KEY")
  end

  private

  def send_message(message, locale: :tr)
    post ai_chat_path(locale: locale), params: {message: message}, as: :json
  end

  def gemini(generate, &block) = AiGeminiClient.stub(:generate, generate, &block)
end
