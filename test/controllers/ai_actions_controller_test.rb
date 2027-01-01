require "test_helper"

class AiActionsControllerTest < PersonalFinance::IntegrationTest
  test "viewer cannot reject a pending action" do
    viewer = User.create!(name: "Viewer", email: "ai-action-viewer@example.test", role: "viewer", currency: "TRY", time_zone: "Europe/Istanbul", password: TEST_PASSWORD, password_confirmation: TEST_PASSWORD, onboarded_at: Time.current)
    action = AiAction.propose!(user: viewer, action_type: "finance.create_expense", payload: {"amount" => "10", "category_name" => "Market", "description" => "Test"}, summary: "Expense")
    delete session_path
    post session_path, params: {identifier: viewer.email, password: TEST_PASSWORD}

    post reject_ai_action_path(action)

    assert_redirected_to ai_assistant_path
    assert_equal "pending", action.reload.status
  end

  test "the approval card shows the exact escaped proposal payload next to its buttons" do
    action = AiAction.propose!(
      user: User.dashboard_owner,
      action_type: "learning.create_program",
      payload: {"items" => [{"title" => "Week 1 <script>alert(1)</script>", "target_on" => "2026-10-01"}]},
      summary: "New course"
    )

    get ai_assistant_path

    assert_response :success
    assert_select ".approval-card dd", text: /Week 1 <script>alert\(1\)<\/script> · 2026-10-01/
    assert_select ".approval-card script", count: 0
    assert_select ".approval-card form[action='#{approve_ai_action_path(action)}']", count: 1
  end
end
