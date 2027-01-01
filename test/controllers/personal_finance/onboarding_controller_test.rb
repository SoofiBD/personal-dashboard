require "test_helper"

class PersonalFinance::OnboardingControllerTest < PersonalFinance::IntegrationTest
  setup do
    # Clear any existing data so we test clean first-time user experience
    PersonalFinance::BudgetAllocation.delete_all
    PersonalFinance::BudgetPeriod.delete_all
    PersonalFinance::Transaction.delete_all
    PersonalFinance::Category.delete_all
    PersonalFinance::Account.delete_all
    PersonalFinance::SavingsGoal.delete_all
    PersonalFinance::PurchasePlan.delete_all
    User.delete_all
    sign_in_dashboard_owner
  end

  test "new user visiting finance root is redirected to onboarding" do
    get finance_root_path

    assert_redirected_to finance_onboarding_path
  end

  test "onboarding page shows every step and the submit button without JavaScript" do
    get finance_onboarding_path

    assert_response :success
    assert_select "h1", I18n.t("onboarding.title")
    assert_select "[data-step-panel]", 3
    assert_select "[data-step-panel][hidden]", 0
    assert_select "#onboarding-form button[type=submit]:not([hidden])", I18n.t("onboarding.finish")
    assert_select "[style]", 0
  end

  test "completing onboarding creates accounts, categories and limits in the chosen currency" do
    post finance_onboarding_path, params: {
      currency: "EUR",
      planned_income: "45000",
      accounts: [
        {name: "Cüzdan", kind: "cash", opening_balance: "750,50"},
        {name: "Kart", kind: "card", opening_balance: "-2500"},
        {name: "", kind: "bank", opening_balance: "99"}
      ],
      allocations: {"Market & Yemek" => "10000", "Ev & Faturalar" => "15000", "Ulaşım" => "", "Bilinmeyen" => "5"}
    }

    assert_redirected_to finance_root_path
    user = User.dashboard_owner.reload

    assert user.onboarded?
    assert_equal "EUR", user.currency
    assert_equal [["Cüzdan", 750.5, "EUR"], ["Kart", -2500, "EUR"]], user.financial_accounts.order(:name).map { |account| [account.name, account.opening_balance, account.currency] }
    assert_operator user.finance_categories.count, :>=, 9

    budget = user.finance_budget_periods.find_by!(starts_on: Date.current.beginning_of_month)
    assert_equal 45000, budget.planned_income
    assert_equal({"Market & Yemek" => 10000, "Ev & Faturalar" => 15000}, budget.allocations.to_h { |allocation| [allocation.category.name, allocation.planned_amount] })

    get finance_root_path
    assert_response :success
  end

  test "everything except the submit is optional" do
    post finance_onboarding_path, params: {currency: "TRY", planned_income: ""}

    assert_redirected_to finance_root_path
    user = User.dashboard_owner.reload
    assert user.onboarded?
    assert_equal 0, user.financial_accounts.count
  end

  test "an invalid balance saves nothing, keeps the entered values and opens the accounts step" do
    post finance_onboarding_path, params: {
      currency: "USD", planned_income: "1234.5",
      accounts: [{name: "Cüzdan", kind: "savings", opening_balance: "abc"}, {name: "Banka", kind: "bank", opening_balance: "10"}],
      allocations: {"Ulaşım" => "300"}
    }

    assert_response :unprocessable_content
    assert_select ".form-errors", /#{PersonalFinance::Account.human_attribute_name(:opening_balance)}/
    assert_select "#onboarding-form[data-step='2']"
    assert_select "input[name='currency'][value='USD'][checked]"
    assert_select "input[name='planned_income'][value='1234.5']"
    assert_select "[data-account-list] input[name='accounts[][name]'][value='Banka']"
    assert_select "[data-account-list] select option[value='savings'][selected]"
    assert_select "input[name='allocations[Ulaşım]'][value='300']"

    user = User.dashboard_owner.reload
    assert_not user.onboarded?
    assert_equal "TRY", user.currency
    assert_equal 0, user.financial_accounts.count
  end

  test "finished setup cannot be repeated" do
    post finance_onboarding_path, params: {accounts: [{name: "Banka", kind: "bank", opening_balance: "10"}]}

    assert_no_difference("PersonalFinance::Account.count") do
      post finance_onboarding_path, params: {accounts: [{name: "Banka", kind: "bank", opening_balance: "10"}]}
    end
    assert_redirected_to finance_root_path
    get finance_onboarding_path
    assert_redirected_to finance_root_path
  end

  test "a new viewer is not stuck in setup" do
    viewer = User.create!(name: "Viewer", email: "viewer@example.test", role: "viewer", currency: "TRY", time_zone: "Europe/Istanbul", password: TEST_PASSWORD, password_confirmation: TEST_PASSWORD)
    delete session_path
    post session_path, params: {identifier: viewer.email, password: TEST_PASSWORD}

    get finance_root_path
    assert_redirected_to finance_onboarding_path
    follow_redirect!
    assert_redirected_to finance_root_path
    follow_redirect!
    assert_response :success
  end

  test "skipping entire wizard seeds default categories and budget period" do
    post skip_finance_onboarding_path

    assert_redirected_to finance_root_path
    user = User.dashboard_owner.reload

    assert user.onboarded?
    assert_operator user.finance_categories.count, :>=, 9
    assert_not_nil user.finance_budget_periods.find_by(starts_on: Date.current.beginning_of_month)

    get finance_root_path
    assert_response :success
  end
end
