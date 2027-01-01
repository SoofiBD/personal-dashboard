require "test_helper"

class PersonalFinance::CurrencyPagesTest < PersonalFinance::IntegrationTest
  setup do
    @user = User.dashboard_owner
    @user.update!(onboarded_at: Time.current)
    PersonalFinance::ExchangeRate.create!(user: @user, base_currency: "USD", quote_currency: "TRY", rate: 40)
    @dollars = @user.financial_accounts.create!(name: "Dollars", kind: "bank", currency: "USD")
    @category = @user.finance_categories.create!(name: "Food", kind: "expense", color: "#EF4444")
    @transaction = @user.finance_transactions.create!(account: @dollars, category: @category, kind: "expense", amount: 24, occurred_on: Date.current)
  end

  test "budget, year, spending and tag reports show converted spending" do
    @transaction.tags << PersonalFinance::Tag.create!(user: @user, name: "Work")

    [finance_budget_path(Date.current.strftime("%Y-%m")), finance_year_budget_path(Date.current.year), finance_spending_report_path, report_finance_tags_path].each do |path|
      get path
      assert_response :success
      assert_select "body", {text: /960,00/}, path
    end
  end

  test "the spending report includes expenses without a category" do
    @user.finance_transactions.create!(account: @dollars, kind: "expense", amount: 1, occurred_on: Date.current)

    get finance_spending_report_path

    assert_select "#spending-ranking li", text: /Kategorisiz\s*40,00/
  end

  test "account totals convert the history and leave closed accounts out" do
    @user.financial_accounts.create!(name: "Closed", kind: "bank", opening_balance: 5_000, is_active: false)

    get finance_accounts_path

    assert_select "body", text: /-960,00 TRY/
  end

  test "an invalid budget is shown again instead of failing" do
    patch finance_budget_path(Date.current.strftime("%Y-%m")), params: {allocations: [{category_id: @category.id, planned_amount: -5}]}

    assert_response :unprocessable_entity
  end
end
