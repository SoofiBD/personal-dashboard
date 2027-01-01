require "test_helper"

class PersonalFinance::PurchasePlansControllerTest < PersonalFinance::IntegrationTest
  setup do
    @user = User.first || User.create!(name: "Test User", currency: "TRY", time_zone: "Europe/Istanbul")
    @account = PersonalFinance::Account.create!(user: @user, name: "Card", kind: :bank, opening_balance: 5000)
    @category = PersonalFinance::Category.create!(user: @user, name: "Electronics", kind: :expense, color: "#EF4444")
    @plan = PersonalFinance::PurchasePlan.create!(
      user: @user,
      name: "Laptop",
      price: 2500,
      down_payment: 500,
      monthly_cost: 200,
      planned_on: Date.current + 1.month
    )
  end

  test "should get show with assessment details" do
    get finance_purchase_plan_path(@plan)
    assert_response :success
    assert_select "h1", "Laptop"
    assert_select "[data-scenario-input='price']"
  end

  test "answers first, with the easiest payment that fits" do
    get finance_purchase_plan_path(@plan)
    assert_select "[data-verdict-title]", text: I18n.t("purchase_plans.verdict.cash")
    assert_select "tr.is-recommended[data-scenario=cash]"

    @plan.update!(price: 90_000)
    get finance_purchase_plan_path(@plan)
    assert_select ".verdict.is-defer [data-verdict-title]", text: I18n.t("purchase_plans.verdict.defer")
    assert_select "tr.is-recommended", count: 0
  end

  test "should convert purchase plan to transaction" do
    assert_difference -> { PersonalFinance::Transaction.count }, 1 do
      post convert_finance_purchase_plan_path(@plan), params: {
        financial_account_id: @account.id,
        category_id: @category.id
      }
    end

    assert_redirected_to finance_purchase_plan_path(@plan)
    follow_redirect!
    assert_select ".flash-notice", text: I18n.t("purchase_plans.flash.converted")

    # Verify transaction details
    t = PersonalFinance::Transaction.last
    assert_equal @account.id, t.financial_account_id
    assert_equal @category.id, t.category_id
    assert_equal 2500.0, t.amount.to_f
    assert_equal "Satın Alma: Laptop", t.note
  end

  test "saving a plan shows its answer" do
    post finance_purchase_plans_path, params: {purchase_plan: {name: "Bike", price: 900, down_payment: 0, monthly_cost: 0, planned_on: Date.current}}
    assert_redirected_to finance_purchase_plan_path(PersonalFinance::PurchasePlan.find_by!(name: "Bike"))

    patch finance_purchase_plan_path(@plan), params: {purchase_plan: {price: 2000, down_payment: 100}}
    assert_redirected_to finance_purchase_plan_path(@plan)

    patch finance_purchase_plan_path(@plan), params: {purchase_plan: {price: 2000, down_payment: 2001}}
    assert_response :unprocessable_entity
  end

  test "a purchase is recorded today unless another date is sent" do
    post convert_finance_purchase_plan_path(@plan), params: {financial_account_id: @account.id}
    assert_equal Date.current, PersonalFinance::Transaction.sole.occurred_on

    post convert_finance_purchase_plan_path(@plan), params: {financial_account_id: @account.id, occurred_on: "2026-02-03"}
    assert PersonalFinance::Transaction.exists?(occurred_on: Date.new(2026, 2, 3))

    assert_no_difference("PersonalFinance::Transaction.count") do
      post convert_finance_purchase_plan_path(@plan), params: {financial_account_id: @account.id, occurred_on: "soon"}
    end
    assert_redirected_to finance_purchase_plan_path(@plan)
  end
end
