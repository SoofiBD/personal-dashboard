require "test_helper"

class PersonalFinance::NotificationsControllerTest < PersonalFinance::IntegrationTest
  setup { User.dashboard_owner.update!(onboarded_at: Time.current) }

  test "shows notifications and saves spending limits" do
    get finance_notifications_path
    assert_response :success
    assert_select ".translation_missing", count: 0
    assert_select "label[for=user_daily_spending_limit]", text: I18n.t("notifications.daily_limit", currency: User.dashboard_owner.currency, raise: true)

    patch finance_notification_settings_path, params: {user: {daily_spending_limit: 300, weekly_spending_limit: 1500}}
    assert_equal 300, User.dashboard_owner.reload.daily_spending_limit.to_f
    assert_equal 1500, User.dashboard_owner.weekly_spending_limit.to_f
  end

  test "lists unread notifications first and marks all of them read" do
    user = User.dashboard_owner
    user.finance_notifications.create!(kind: "goal_1", title: "Old", body: "Seen", read_at: 1.hour.ago)
    user.finance_notifications.create!(kind: "daily_limit_1", title: "New", body: "Unseen", created_at: 1.day.ago)

    get finance_notifications_path
    assert_equal %w[New Old], css_select(".notification-row h3").map(&:text)

    post mark_all_read_finance_notifications_path
    follow_redirect!
    assert_select "form[action=?]", mark_all_read_finance_notifications_path, count: 0
    assert_equal 0, user.finance_notifications.unread.count
  end
end
