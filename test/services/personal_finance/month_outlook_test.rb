require "test_helper"

class PersonalFinance::MonthOutlookTest < ActiveSupport::TestCase
  setup do
    @date = Date.new(2026, 3, 10)
    @user = User.create!(name: "Outlook", currency: "TRY", time_zone: "Europe/Istanbul", role: "owner")
    @account = @user.financial_accounts.create!(name: "Main", kind: "bank")
    @food = @user.finance_categories.create!(name: "Food", kind: "expense", color: "#EF4444")
    @home = @user.finance_categories.create!(name: "Home", kind: "expense", color: "#EF4444")
    @salary = @user.finance_categories.create!(name: "Salary", kind: "income", color: "#10B981")
  end

  test "lists every day with actuals up to the date and payments after it" do
    record("income", 10_000, 1, @salary)
    record("expense", 300, 10, @food)
    rule(kind: "income", amount: 2_000, day: 20, category: @salary)
    @user.finance_subscriptions.create!(name: "Music", amount: 99, renewal_on: Date.new(2026, 3, 15))
    @user.finance_debts.create!(name: "Loan", total_amount: 5_000, remaining_amount: 400, monthly_payment: 1_000, remaining_installments: 1, next_payment_on: Date.new(2026, 3, 31))

    outlook = outlook()

    assert_equal 31, outlook.days.size
    assert_equal({date: Date.new(2026, 3, 1), income: 10_000, expenses: 0, upcoming: []}, outlook.days.first)
    assert_equal 300, day(outlook, 10)[:expenses]
    assert_equal [{name: "Music", amount: 99, kind: :subscription, direction: :expense}], day(outlook, 15)[:upcoming]
    assert_equal [{name: "Salary", amount: 2_000, kind: :recurring, direction: :income}], day(outlook, 20)[:upcoming]
    assert_equal [{name: "Loan", amount: 400, kind: :debt, direction: :expense}], day(outlook, 31)[:upcoming]
    assert_equal [10_000, 300, 499, 2_000], [outlook.income, outlook.expenses, outlook.upcoming_expenses, outlook.upcoming_income]
  end

  test "without a budget spendable comes from income, commitments and goal contributions" do
    record("income", 10_000, 1, @salary)
    record("expense", 3_000, 5, @food)
    @user.finance_subscriptions.create!(name: "Music", amount: 100, renewal_on: Date.new(2026, 3, 15))
    goal = @user.finance_savings_goals.create!(name: "Trip", target_amount: 9_000, monthly_contribution: 1_000)
    goal.contributions.create!(amount: 400, contributed_on: Date.new(2026, 3, 2))
    nearly_done = @user.finance_savings_goals.create!(name: "Phone", target_amount: 500, monthly_contribution: 1_000)
    nearly_done.contributions.create!(amount: 300, contributed_on: Date.new(2026, 2, 2))
    @user.finance_budget_periods.create!(starts_on: @date.beginning_of_month, ends_on: @date.end_of_month)

    outlook = outlook()

    assert_equal :income, outlook.basis, "an empty budget created by opening the budget page is not a budget"
    assert_equal 1_200, outlook.goal_contributions
    assert_equal 10_000 - 3_000 - 100 - 1_200, outlook.spendable
    assert_equal 22, outlook.days_left
    assert_equal (5_700 / 22.0).floor(2), outlook.daily_allowance
  end

  test "with a budget every upcoming payment reduces spendable, also without a budgeted category" do
    budget(@food => 5_000)
    record("expense", 1_000, 5, @food)
    record("expense", 200, 6, @home)
    rule(kind: "expense", amount: 700, day: 20, category: @home)
    rule(kind: "expense", amount: 300, day: 21, category: @food)

    outlook = outlook()

    assert_equal :budget, outlook.basis
    assert_equal 5_000 - 1_200 - 1_000, outlook.spendable
  end

  test "spendable can be negative but the daily allowance cannot" do
    budget(@food => 100)
    record("expense", 250, 5, @food)

    assert_equal(-150, outlook.spendable)
    assert_equal 0, outlook.daily_allowance
  end

  test "counts a subscription linked to a recurring rule once" do
    linked = rule(kind: "expense", amount: 150, day: 20, category: @home)
    subscription = @user.finance_subscriptions.create!(name: "Video", amount: 150, renewal_on: Date.new(2026, 3, 20), recurring_rule: linked)

    assert_equal [{name: "Video", amount: 150, kind: :subscription, direction: :expense}], day(outlook, 20)[:upcoming]
    assert_equal 150, outlook.upcoming_expenses

    linked.update!(is_paused: true)
    assert_equal 150, outlook.upcoming_expenses, "a paused rule records nothing, so the subscription itself counts"

    subscription.update!(active: false)
    assert_equal 0, outlook.upcoming_expenses
  end

  test "rolls an old renewal date forward" do
    @user.finance_subscriptions.create!(name: "Music", amount: 99, renewal_on: Date.new(2025, 12, 31))
    @user.finance_subscriptions.create!(name: "Domain", amount: 500, billing_interval: "yearly", renewal_on: Date.new(2024, 3, 12))
    @user.finance_subscriptions.create!(name: "Other month", amount: 900, billing_interval: "yearly", renewal_on: Date.new(2024, 4, 12))

    assert_equal ["Domain"], day(outlook, 12)[:upcoming].pluck(:name)
    assert_equal ["Music"], day(outlook, 31)[:upcoming].pluck(:name)
    assert_equal 599, outlook.upcoming_expenses
  end

  test "treats transactions dated after the date as planned" do
    record("expense", 800, 25, @home)

    assert_equal 0, outlook.expenses
    assert_equal [{name: "Home", amount: 800, kind: :planned, direction: :expense}], day(outlook, 25)[:upcoming]
    assert_equal(-800, outlook.spendable)
  end

  test "converts to the user's currency and reports currencies without a rate" do
    PersonalFinance::ExchangeRate.create!(user: @user, base_currency: "USD", quote_currency: "TRY", rate: 40)
    dollars = @user.financial_accounts.create!(name: "Dollars", kind: "bank", currency: "USD")
    euros = @user.financial_accounts.create!(name: "Euros", kind: "bank", currency: "EUR")
    record("expense", 24, 2, @food, dollars)
    record("expense", 10, 3, @food, euros)
    rule(kind: "expense", amount: 5, day: 20, category: @home, account: dollars)
    rule(kind: "expense", amount: 7, day: 21, category: @home, account: euros)

    assert_equal 960, outlook.expenses
    assert_equal 200, outlook.upcoming_expenses
    assert_equal ["EUR"], outlook.missing_currencies
  end

  test "stays within a fixed number of queries" do
    3.times do |index|
      record("expense", 10, index + 1, @food)
      rule(kind: "expense", amount: 5, day: 20 + index, category: @home)
      @user.finance_subscriptions.create!(name: "S#{index}", amount: 9, renewal_on: Date.new(2026, 3, 20))
      @user.finance_savings_goals.create!(name: "G#{index}", target_amount: 100, monthly_contribution: 5)
    end
    queries = 0
    counter = ->(*, payload) { queries += 1 unless payload[:name] == "SCHEMA" || payload[:cached] }

    ActiveSupport::Notifications.subscribed(counter, "sql.active_record") do
      outlook = outlook()
      2.times { [outlook.days, outlook.spendable, outlook.daily_allowance, outlook.missing_currencies] }
    end

    assert_operator queries, :<=, 13
  end

  test "debts due today or overdue are reserved today until they are paid" do
    record("income", 10_000, 1, @salary)
    late = @user.finance_debts.create!(name: "Late", total_amount: 5_000, remaining_amount: 2_000, monthly_payment: 500, remaining_installments: 4, next_payment_on: Date.new(2026, 2, 20))
    @user.finance_debts.create!(name: "Today", total_amount: 5_000, remaining_amount: 2_000, monthly_payment: 300, remaining_installments: 7, next_payment_on: @date)
    @user.finance_debts.create!(name: "Closed", total_amount: 5_000, remaining_amount: 2_000, monthly_payment: 900, remaining_installments: 3, next_payment_on: @date, active: false)

    assert_equal %w[Late Today], day(outlook, 10)[:upcoming].pluck(:name).sort
    assert_equal 500 + 500 + 300, outlook.upcoming_expenses, "the instalment of 20 March is still to come"
    assert_equal 8_700, outlook.spendable

    late.payments.create!(amount: 500, paid_on: @date)
    assert_equal ["Today"], day(outlook, 10)[:upcoming].pluck(:name)
    assert_equal ["Late"], day(outlook, 20)[:upcoming].pluck(:name)
  end

  test "reserves every instalment that is due by the end of the month, up to the remaining balance" do
    debt = @user.finance_debts.create!(name: "Loan", total_amount: 10_000, remaining_amount: 10_000, monthly_payment: 1_000, remaining_installments: 10, next_payment_on: Date.new(2026, 1, 20))

    assert_equal [1_000, 1_000], day(outlook, 10)[:upcoming].pluck(:amount)
    assert_equal [1_000], day(outlook, 20)[:upcoming].pluck(:amount)

    debt.update!(remaining_amount: 1_500)
    assert_equal 1_500, outlook.upcoming_expenses
  end

  private

  def outlook = PersonalFinance::MonthOutlook.new(@user, @date)

  def day(outlook, number) = outlook.days[number - 1]

  def record(kind, amount, day, category, account = @account)
    @user.finance_transactions.create!(kind: kind, amount: amount, occurred_on: @date.change(day: day), category: category, account: account)
  end

  def rule(kind:, amount:, day:, category:, account: @account)
    last = Date.new(2026, 2, day)
    PersonalFinance::RecurringRule.create!(user: @user, account: account, category: category, kind: kind, amount: amount, starts_on: last, last_generated_on: last, recurrence_interval: "monthly")
  end

  def budget(amounts)
    period = @user.finance_budget_periods.create!(starts_on: @date.beginning_of_month, ends_on: @date.end_of_month)
    amounts.each { |category, amount| period.allocations.create!(category: category, planned_amount: amount) }
  end
end
