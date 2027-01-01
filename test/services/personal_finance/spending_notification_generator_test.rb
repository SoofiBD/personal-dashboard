require "test_helper"

class PersonalFinance::SpendingNotificationGeneratorTest < ActiveSupport::TestCase
  test "creates one daily notification when the configured limit is exceeded" do
    user = User.dashboard_owner
    user.update!(daily_spending_limit: 100)
    account = PersonalFinance::Account.create!(user: user, name: "Cash", kind: "cash", opening_balance: 0)
    transaction = PersonalFinance::Transaction.create!(user: user, account: account, kind: "expense", amount: 120, occurred_on: Date.current)

    PersonalFinance::SpendingNotificationGenerator.call(transaction)
    PersonalFinance::SpendingNotificationGenerator.call(transaction)

    assert_equal 1, user.finance_notifications.where(kind: "daily_limit_#{Date.current}").count
  end

  test "spending in a child category counts against the parent's budget" do
    user, account = user_with_account
    parent = user.finance_categories.create!(name: "Food", kind: "expense", color: "#EF4444")
    child = user.finance_categories.create!(name: "Market", kind: "expense", color: "#EF4444", parent: parent)
    budget = user.finance_budget_periods.create!(starts_on: Date.current.beginning_of_month, ends_on: Date.current.end_of_month)
    allocation = budget.allocations.create!(category: parent, planned_amount: 100)
    unlimited = budget.allocations.create!(category: child, planned_amount: 0)

    spend(user, account, 120, category: child)

    assert_equal ["budget_overspend_#{budget.id}_#{allocation.id}"], user.finance_notifications.where("kind LIKE 'budget_overspend%'").pluck(:kind), "#{unlimited.id} has no limit"
    assert_includes user.finance_notifications.last.body, "Food"
  end

  test "creates one weekly notification per week" do
    user, account = user_with_account(weekly_spending_limit: 100)
    monday = Date.current.beginning_of_week

    spend(user, account, 120, occurred_on: monday)
    spend(user, account, 10, occurred_on: monday + 1)

    assert_equal 1, user.finance_notifications.where("kind LIKE 'weekly_limit%'").count
  end

  test "compares unusual spending with the last ten expenses only" do
    user, account = user_with_account
    user.finance_transactions.create!(account: account, kind: "expense", amount: 50_000, occurred_on: 1.year.ago)
    10.times { |index| user.finance_transactions.create!(account: account, kind: "expense", amount: 10, occurred_on: Date.current - index - 1) }

    transaction = spend(user, account, 25)

    assert user.finance_notifications.exists?(kind: "unusual_spending_#{transaction.id}")
  end

  private

  def user_with_account(attributes = {})
    user = User.create!({name: "Spender", currency: "TRY", time_zone: "Europe/Istanbul"}.merge(attributes))
    [user, user.financial_accounts.create!(name: "Cash", kind: "cash")]
  end

  def spend(user, account, amount, occurred_on: Date.current, category: nil)
    user.finance_transactions.create!(account: account, category: category, kind: "expense", amount: amount, occurred_on: occurred_on)
      .tap { |transaction| PersonalFinance::SpendingNotificationGenerator.call(transaction) }
  end
end
