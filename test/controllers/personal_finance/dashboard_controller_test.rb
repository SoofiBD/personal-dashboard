require "test_helper"

class PersonalFinance::DashboardControllerTest < PersonalFinance::IntegrationTest
  setup do
    User.dashboard_owner.update!(onboarded_at: Time.current)
  end

  test "dashboard is available after authentication" do
    get finance_root_path

    assert_response :success
    assert_select "h1", I18n.t("dashboard.title")
    assert_equal 1, User.count
  end

  test "root opens the overview" do
    get root_path

    assert_redirected_to finance_root_path
  end

  test "overview shows what is left of the budget after this month's upcoming payments" do
    travel_to Time.zone.local(2026, 12, 18, 12) do
      user = User.dashboard_owner
      account = PersonalFinance::Account.create!(user: user, name: "Bank", kind: "bank", opening_balance: 0)
      food = PersonalFinance::Category.create!(user: user, name: "Food", kind: "expense")
      budget = PersonalFinance::BudgetPeriod.create!(user: user, starts_on: Date.new(2026, 12, 1), ends_on: Date.new(2026, 12, 31), planned_income: 9000)
      budget.allocations.create!(category: food, planned_amount: 5000)
      PersonalFinance::Transaction.create!(user: user, account: account, category: food, kind: "expense", amount: 1200, occurred_on: Date.new(2026, 12, 3))
      PersonalFinance::Transaction.create!(user: user, account: account, category: food, kind: "expense", amount: 300, occurred_on: Date.new(2026, 12, 20))

      get finance_root_path

      assert_select ".outlook-amount", text: /3\.500,00/
      assert_select ".month-strip li", count: 31
      assert_select ".month-strip li.is-today", count: 1, text: /18/
      assert_equal [Date.new(2026, 12, 3)], controller.view_assigns["recent_transactions"].map(&:occurred_on)
    end
  end

  test "an unpaid instalment due today is shown as planned, not as spent" do
    user = User.dashboard_owner
    user.finance_debts.create!(name: "Loan", total_amount: 5000, remaining_amount: 5000, monthly_payment: 5000, remaining_installments: 1, next_payment_on: Date.current)

    get finance_root_path

    assert_select ".month-strip li.is-today [data-day-summary]" do |(day)|
      assert_includes day["data-day-summary"], "TRY planlı ödeme"
      assert_not_includes day["data-day-summary"], "harcama"
    end
    assert_select ".month-strip li.is-today rect.strip-planned", count: 1
    assert_select ".month-strip li.is-today rect.strip-spent", count: 0
  end

  test "quick add offers a real category field for each kind and saves the choice" do
    user = User.dashboard_owner
    account = PersonalFinance::Account.create!(user: user, name: "Bank", kind: "bank", opening_balance: 0)
    food = PersonalFinance::Category.create!(user: user, name: "Food", kind: "expense")
    get finance_root_path
    assert_select "#quick-add fieldset[data-quick-add-for=expense] input[type=radio][name='transaction[category_id]'][value='#{food.id}']"

    post finance_transactions_path, params: {transaction: {kind: "expense", amount: "12.50", financial_account_id: account.id, category_id: food.id, occurred_on: Date.current}}

    assert_equal food, user.finance_transactions.sole.category
  end

  test "dashboard renders interactive cash flow chart and category bars with data" do
    user = User.dashboard_owner
    account = PersonalFinance::Account.create!(user: user, name: "Bank", kind: "bank", opening_balance: 0)
    expense_cat = PersonalFinance::Category.create!(user: user, name: "Food", kind: "expense", color: "#3B82F6")
    income_cat = PersonalFinance::Category.create!(user: user, name: "Salary", kind: "income", color: "#10B981")

    PersonalFinance::Transaction.create!(user: user, account: account, category: income_cat, kind: "income", amount: 5000, occurred_on: Date.current)
    PersonalFinance::Transaction.create!(user: user, account: account, category: expense_cat, kind: "expense", amount: 1200, occurred_on: Date.current)
    PersonalFinance::Transaction.create!(user: user, account: account, category: expense_cat, kind: "expense", amount: 900, occurred_on: 1.month.ago)

    budget = PersonalFinance::BudgetPeriod.create!(
      user: user, starts_on: Date.current.beginning_of_month, ends_on: Date.current.end_of_month, planned_income: 1000
    )
    budget.allocations.create!(category: expense_cat, planned_amount: 500)

    get finance_root_path

    assert_response :success
    assert_select "canvas#cashflow-chart"
    assert_select "script#cashflow-chart-data"
    assert_select "table#cashflow-data-table"
    assert_select ".category-bars .cat-bar-row"
  end

  test "dashboard shows empty state for chart when no transactions exist" do
    get finance_root_path

    assert_response :success
    assert_select "canvas#cashflow-chart", count: 0
    assert_select ".empty-state"
  end

  test "spending report renders category distribution, comparison, and sub-category drill-down data" do
    user = User.dashboard_owner
    account = PersonalFinance::Account.create!(user: user, name: "Bank", kind: "bank", opening_balance: 0)
    food = PersonalFinance::Category.create!(user: user, name: "Food", kind: "expense", color: "#3B82F6")
    groceries = PersonalFinance::Category.create!(user: user, parent: food, name: "Groceries", kind: "expense", color: "#60A5FA")
    PersonalFinance::Transaction.create!(user: user, account: account, category: groceries, kind: "expense", amount: 1200, occurred_on: Date.current)
    PersonalFinance::Transaction.create!(user: user, account: account, category: food, kind: "expense", amount: 300, occurred_on: 1.month.ago)

    get finance_spending_report_path(from: Date.current.beginning_of_month, to: Date.current.end_of_month)

    assert_response :success
    assert_select "#spending-ranking > li", count: 1 do
      assert_select "strong", text: "Food"
      assert_select "strong.num", text: /1\.200,00/
      assert_select "svg[aria-label*='300,00'] .rank-previous"
      assert_select "details dl", text: /Groceries.*1\.200,00/m
    end
  end

  test "cash flow forecast renders editable assumptions and projected balance chart" do
    get finance_cash_flow_forecast_path(months: 3, baseline_income: 5000, baseline_expenses: 2000)

    assert_response :success
    assert_select "canvas#cash-flow-forecast-chart"
    assert_select "input[name='baseline_income'][value='5000']"
    assert_select "#forecast-table tbody tr", count: 3
  end

  test "dashboard shows a primary-currency total for foreign-currency accounts" do
    user = User.dashboard_owner
    PersonalFinance::ExchangeRate.create!(user: user, base_currency: "USD", quote_currency: user.currency, rate: 30)
    PersonalFinance::Account.create!(user: user, name: "USD Account", kind: "bank", currency: "USD", opening_balance: 100)

    get finance_root_path

    assert_response :success
    assert_select ".metric-label", text: I18n.t("dashboard.total_balance")
    assert_select ".overview-stats strong", text: /3\.000,00/
  end
end
