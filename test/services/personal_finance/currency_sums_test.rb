require "test_helper"

# One user with TRY, USD (stored rate), GBP (only the inverse rate) and EUR (no rate) accounts.
class PersonalFinance::CurrencySumsTest < ActiveSupport::TestCase
  setup do
    @user = User.create!(name: "Currencies", currency: "TRY", time_zone: "Europe/Istanbul", role: "owner", daily_spending_limit: 500)
    PersonalFinance::ExchangeRate.create!(user: @user, base_currency: "USD", quote_currency: "TRY", rate: 40)
    PersonalFinance::ExchangeRate.create!(user: @user, base_currency: "TRY", quote_currency: "GBP", rate: 0.02)
    @accounts = %w[TRY USD GBP EUR].index_with { |currency| @user.financial_accounts.create!(name: currency, kind: "bank", opening_balance: 10, currency: currency) }
    @parent = @user.finance_categories.create!(name: "Food", kind: "expense", color: "#EF4444")
    @child = @user.finance_categories.create!(name: "Market", kind: "expense", color: "#EF4444", parent: @parent)
    @salary = @user.finance_categories.create!(name: "Salary", kind: "income", color: "#10B981")
  end

  test "sums transactions in the user's currency and names currencies without a rate" do
    spend_in_every_currency
    expenses = @user.finance_transactions.expense

    assert_equal 1 + 40 + 50, expenses.converted_sum
    assert_equal({@child.id => 91}, expenses.group(:category_id).converted_sum)
    assert_equal ["EUR"], expenses.missing_rate_currencies
  end

  test "the converter uses the inverse pair and does not guess" do
    converter = PersonalFinance::CurrencyConverter.new(@user)

    assert_equal 50, converter.convert(1, "GBP")
    assert_nil converter.convert(1, "EUR")
  end

  test "total balance converts accounts and ignores transfers between them" do
    other = @user.financial_accounts.create!(name: "Cash", kind: "cash", opening_balance: 0)
    PersonalFinance::TransferRecorder.call(user: @user, source_account: @accounts["TRY"], destination_account: other, amount: 5, occurred_on: Date.current)
    PersonalFinance::Transaction.create!(user: @user, account: @accounts["TRY"], kind: "transfer", transfer_direction: "outbound", amount: 3, occurred_on: Date.current)

    assert_equal 10 + 400 + 500 - 3, PersonalFinance::Account.total_balance(@user)
  end

  test "a future-dated transaction does not change today's balance" do
    @user.finance_transactions.create!(account: @accounts["TRY"], kind: "expense", amount: 4, occurred_on: Date.current + 1)

    assert_equal 10, @accounts["TRY"].current_balance
    assert_equal 10 + 400 + 500, PersonalFinance::Account.total_balance(@user)
  end

  test "budgets count converted spending" do
    spend_in_every_currency
    budget = @user.finance_budget_periods.create!(starts_on: Date.current.beginning_of_month, ends_on: Date.current.end_of_month)
    allocation = budget.allocations.create!(category: @parent, planned_amount: 90)

    assert_equal 91, budget.actual_spending
    assert_equal(-1, allocation.remaining)
  end

  test "the health score uses converted totals, transfers and only budgeted categories" do
    spend_in_every_currency
    @user.finance_transactions.create!(account: @accounts["USD"], category: @salary, kind: "income", amount: 10, occurred_on: Date.current)
    budget = @user.finance_budget_periods.create!(starts_on: Date.current.beginning_of_month, ends_on: Date.current.end_of_month)
    budget.allocations.create!(category: @parent, planned_amount: 91)
    budget.allocations.create!(category: @child, planned_amount: 0)

    metrics = PersonalFinance::FinancialHealthScore.new(@user).metrics

    assert_in_delta (400 - 91) / 400.0, metrics[:savings_rate], 0.0001
    assert_equal 1, metrics[:budget_ratio]
    assert_equal PersonalFinance::FinancialHealthScore.new(@user).score, PersonalFinance::FinancialHealthScore.trend(@user).last[:score]
  end

  test "the health score does not fall below zero with a negative balance" do
    @user.finance_transactions.create!(account: @accounts["TRY"], kind: "expense", amount: 50_000, occurred_on: Date.current.beginning_of_month)
    @user.finance_transactions.create!(account: @accounts["TRY"], kind: "expense", amount: 1, occurred_on: 2.months.ago)

    assert_equal 0, PersonalFinance::FinancialHealthScore.new(@user).metrics[:emergency]
    assert PersonalFinance::FinancialHealthScore.trend(@user).all? { |point| point[:score] >= 0 }
  end

  test "forecast and purchase assessment use converted amounts" do
    spend_in_every_currency(occurred_on: 1.month.ago.to_date)
    PersonalFinance::RecurringRule.create!(user: @user, account: @accounts["USD"], category: @child, kind: "expense", amount: 2, starts_on: Date.current, last_generated_on: Date.current, recurrence_interval: "monthly")
    forecast = PersonalFinance::CashFlowForecast.new(@user, months: 3)
    assessment = @user.finance_purchase_plans.create!(name: "Phone", price: 100).assessment

    assert_equal 91, forecast.baseline_expenses
    assert_equal 80, forecast.projection.first[:recurring_expenses]
    assert_equal 910 - 91, forecast.starting_balance
    assert_equal 91, assessment.monthly_expenses
    assert_equal 910 - 91, assessment.available_cash
  end

  test "averages use full months and only as many as there is history for" do
    record = ->(amount, date, kind = "expense") { @user.finance_transactions.create!(account: @accounts["TRY"], category: (kind == "income") ? @salary : @child, kind: kind, amount: amount, occurred_on: date) }
    last_month = Date.current.beginning_of_month - 1

    record.call(900, Date.current)
    assert_equal 900, averages.expenses, "a first month is the only data there is"

    record.call(300, last_month)
    record.call(600, last_month, "income")
    assert_equal [600, 300], [averages.income, averages.expenses]

    record.call(300, last_month.beginning_of_month - 1)
    record.call(300, 1.year.ago)
    assert_equal [200, 200], [averages.income, averages.expenses]
  end

  test "spending notifications compare converted amounts" do
    @user.finance_transactions.create!(account: @accounts["USD"], category: @child, kind: "expense", amount: 24, occurred_on: Date.current)
      .then { |transaction| PersonalFinance::SpendingNotificationGenerator.call(transaction) }

    notification = @user.finance_notifications.find_by!(kind: "daily_limit_#{Date.current}")
    assert_includes notification.body, "960,00 TRY"
  end

  test "the finance tool reports converted totals, uncategorized spending and skipped currencies" do
    spend_in_every_currency
    @user.finance_transactions.create!(account: @accounts["TRY"], kind: "expense", amount: 9, occurred_on: Date.current)
    budget = @user.finance_budget_periods.create!(starts_on: Date.current.beginning_of_month, ends_on: Date.current.end_of_month)
    budget.allocations.create!(category: @parent, planned_amount: 200)
    tool = FinanceTool.new(user: @user)

    summary = tool.get_monthly_summary
    assert_equal 100.0, summary[:total_expense]
    assert_equal({"Market" => 91.0, "uncategorized" => 9.0}, summary[:by_category][:expenses])
    assert_equal "TRY", summary[:currency]
    assert_equal ["EUR"], summary[:currencies_without_rate]

    status = tool.get_budget_status
    assert_equal [200.0, 100.0, 100.0], status.values_at(:total_budget, :total_spent, :remaining)
    assert_equal 91.0, status[:by_category].first[:spent]
  end

  test "accounts without a rate are reported while they are open" do
    user = User.create!(name: "Rates", currency: "TRY", time_zone: "Europe/Istanbul")
    user.financial_accounts.create!(name: "Lira", kind: "bank", currency: "TRY")
    user.financial_accounts.create!(name: "Dollar", kind: "bank", currency: "USD")
    user.financial_accounts.create!(name: "Pound", kind: "bank", currency: "GBP")
    user.financial_accounts.create!(name: "Franc", kind: "bank", currency: "CHF", is_active: false)
    user.financial_accounts.create!(name: "Euro", kind: "bank", currency: "EUR")
    PersonalFinance::ExchangeRate.create!(user: user, base_currency: "TRY", quote_currency: "EUR", rate: 0.02)

    assert_equal %w[GBP USD], PersonalFinance::Account.missing_rate_currencies(user)
  end

  private

  def averages = PersonalFinance::MonthlyAverages.new(@user)

  def spend_in_every_currency(occurred_on: Date.current)
    @accounts.each_value { |account| @user.finance_transactions.create!(account: account, category: @child, kind: "expense", amount: 1, occurred_on: occurred_on) }
  end
end
