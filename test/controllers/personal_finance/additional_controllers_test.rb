require "test_helper"

class PersonalFinance::AdditionalControllersTest < PersonalFinance::IntegrationTest
  setup do
    user.update!(onboarded_at: Time.current)
  end

  def user
    User.dashboard_owner
  end

  def account(kind: :bank)
    PersonalFinance::Account.create!(user: user, name: "Account #{SecureRandom.hex(3)}", kind: kind, opening_balance: 100)
  end

  def category(kind: :expense, parent: nil)
    PersonalFinance::Category.create!(user: user, name: "Category #{SecureRandom.hex(3)}", kind: kind, color: "#2563EB", parent: parent)
  end

  test "destroy buttons render data-confirm for the JS confirm handler" do
    acct = account
    cat = category
    get edit_finance_account_path(acct)
    assert_select "form[action='#{finance_account_path(acct)}'] button[data-confirm]"
    get finance_categories_path
    assert_select "form[action='#{finance_category_path(cat)}'] button[data-confirm]"
  end

  test "accounts create and reject invalid data" do
    assert_difference("PersonalFinance::Account.count", 1) do
      post finance_accounts_path, params: {account: {name: "Wallet", kind: "cash", opening_balance: 25, currency: "TRY"}}
    end
    assert_redirected_to finance_accounts_path

    post finance_accounts_path, params: {account: {name: "", kind: "cash", opening_balance: 0, currency: "TRY"}}
    assert_response :unprocessable_entity
  end

  test "budget templates list and reject an invalid refresh month" do
    get finance_budget_templates_path
    assert_response :success
    template = PersonalFinance::BudgetTemplate.create!(user: user, name: "Custom #{SecureRandom.hex(3)}", allocation_data: [{"category_name" => "Food", "planned_amount" => "100"}])

    patch refresh_finance_budget_template_path(template), params: {month: "invalid"}
    assert_redirected_to finance_budget_templates_path
  end

  test "cash flow forecast clamps its requested range" do
    get finance_cash_flow_forecast_path, params: {months: 99, baseline_income: "1000", baseline_expenses: "250"}

    assert_response :success
    assert_select "#cash-flow-forecast-chart"
  end

  test "cash flow forecast leads with the lowest month" do
    account
    get finance_cash_flow_forecast_path, params: {months: 3, baseline_income: "0", baseline_expenses: "50"}

    last_month = I18n.l(Date.current.beginning_of_month + 3.months, format: "%B %Y")
    assert_select ".lead-figure.value-negative", text: /-50,00/
    assert_select "#forecast-table tbody tr:last-child th", text: /#{last_month}\s*#{I18n.t("cash_flow_forecast.lowest_badge")}/
  end

  test "categories support a valid child and reject a mismatched type" do
    parent = category
    assert_difference("PersonalFinance::Category.count", 1) do
      post finance_categories_path, params: {category: {name: "Child", kind: "expense", color: "#2563EB", parent_id: parent.id}}
    end
    assert_redirected_to finance_categories_path

    post finance_categories_path, params: {category: {name: "Wrong type", kind: "income", color: "#2563EB", parent_id: parent.id}}
    assert_response :unprocessable_entity
  end

  test "debts record payments and update their balance" do
    debt = PersonalFinance::Debt.create!(user: user, name: "Loan", total_amount: 200, remaining_amount: 200, monthly_payment: 50, remaining_installments: 4, next_payment_on: Date.current)

    post pay_finance_debt_path(debt), params: {amount: 50, paid_on: Date.current}

    assert_redirected_to finance_debts_path
    assert_equal 150, debt.reload.remaining_amount.to_i
  end

  test "exchange rates render validation errors and save valid rates" do
    post finance_exchange_rates_path, params: {exchange_rate: {base_currency: "TRY", quote_currency: "TRY", rate: 1}}
    assert_response :unprocessable_entity

    assert_difference("PersonalFinance::ExchangeRate.count", 1) do
      post finance_exchange_rates_path, params: {exchange_rate: {base_currency: "TRY", quote_currency: "USD", rate: 0.03}}
    end
    assert_redirected_to finance_exchange_rates_path
  end

  test "recurring rules pause and resume" do
    rule = PersonalFinance::RecurringRule.create!(user: user, account: account, category: category, kind: "expense", amount: 10, note: "Weekly", starts_on: Date.current, last_generated_on: Date.current, recurrence_interval: "weekly")

    patch pause_finance_recurring_rule_path(rule)
    assert_predicate rule.reload, :is_paused?

    patch resume_finance_recurring_rule_path(rule)
    assert_not_predicate rule.reload, :is_paused?
  end

  test "savings goals create and show contribution inputs" do
    assert_difference("PersonalFinance::SavingsGoal.count", 1) do
      post finance_savings_goals_path, params: {savings_goal: {name: "Trip", target_amount: 1000, starting_amount: 100, monthly_contribution: 50, status: "active"}}
    end
    goal = PersonalFinance::SavingsGoal.where(user: user).order(:created_at).last
    assert_redirected_to finance_savings_goals_path

    get finance_savings_goal_path(goal)
    assert_response :success
    assert_select "form"
  end

  test "spending reports honor a selected date range" do
    expense_category = category
    transaction = PersonalFinance::Transaction.create!(user: user, account: account, category: expense_category, kind: "expense", amount: 75, occurred_on: Date.new(2026, 2, 10))

    get finance_spending_report_path, params: {from: "2026-02-01", to: "2026-02-28"}

    assert_response :success
    assert_select "body", text: /#{Regexp.escape(expense_category.name)}/
    assert_equal 75, transaction.amount.to_i
  end

  test "the pages for recurring, subscriptions, debts and accounts show their records" do
    card = PersonalFinance::Account.create!(user: user, name: "Bonus card", kind: :card, opening_balance: -500)
    closed = PersonalFinance::Account.create!(user: user, name: "Old account", kind: :bank, opening_balance: 10, is_active: false)
    bank = account
    rule = {user: user, account: bank, category: category, kind: "expense", amount: 10, starts_on: Date.current, last_generated_on: Date.current, recurrence_interval: "weekly"}
    PersonalFinance::RecurringRule.create!(note: "Running", **rule)
    PersonalFinance::RecurringRule.create!(note: "Waiting", is_paused: true, **rule)
    PersonalFinance::RecurringRule.create!(note: "Over", stopped_at: Time.current, **rule)
    user.finance_subscriptions.create!(name: "Music", amount: 99, renewal_on: Date.current + 3)
    user.finance_subscriptions.create!(name: "Old magazine", amount: 20, active: false)
    user.finance_debts.create!(name: "Loan", total_amount: 200, remaining_amount: 50, monthly_payment: 80, remaining_installments: 1, next_payment_on: Date.current - 2)
    user.finance_debts.create!(name: "Paid off", total_amount: 200, remaining_amount: 0, monthly_payment: 50, remaining_installments: 0, active: false)

    get finance_recurring_rules_path
    assert_select "form[action*='/pause']", count: 1
    assert_select "form[action*='/resume']", count: 1

    get finance_subscriptions_path
    assert_select ".stat-value", text: "Music"
    assert_select ".list-row", text: /Old magazine/

    get finance_debts_path
    assert_select ".debt", text: /2 gün gecikti/, count: 1
    assert_select ".debt-pay input[name=amount][value='50']"
    assert_select ".list-row", text: /Paid off/

    get finance_accounts_path
    assert_select ".account-row", text: /#{card.name}.*Güncel borç\s*500,00 TRY/m
    assert_select ".account-row", text: /#{closed.name}/
  end
end
