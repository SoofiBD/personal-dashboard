require "test_helper"

class PersonalFinance::IntegrityTest < ActiveSupport::TestCase
  setup do
    @user = User.create!(name: "Integrity", currency: "TRY", time_zone: "Europe/Istanbul")
    @account = @user.financial_accounts.create!(name: "Savings", kind: "savings")
    @category = @user.finance_categories.create!(name: "Food", kind: "expense", color: "#EF4444")
  end

  test "a category cannot be its own parent, nest deeper or change kind while in use" do
    child = @user.finance_categories.create!(name: "Market", kind: "expense", color: "#EF4444", parent: @category)
    other = @user.finance_categories.create!(name: "Home", kind: "expense", color: "#EF4444")

    assert_not @category.update(parent: @category)
    assert_not @category.reload.update(parent: other)
    assert_not @category.reload.update(kind: "income"), "its child is an expense category"

    @user.finance_transactions.create!(account: @account, category: child, kind: "expense", amount: 1, occurred_on: Date.current)
    assert_not child.update(parent: nil, kind: "income")
    assert other.update(kind: "income")
  end

  test "deleting a category removes its budget lines" do
    budget = @user.finance_budget_periods.create!(starts_on: Date.current.beginning_of_month, ends_on: Date.current.end_of_month)
    budget.allocations.create!(category: @category, planned_amount: 10)

    assert @category.destroy
    assert_empty budget.allocations.reload
  end

  test "deleting a goal keeps its purchase plans" do
    goal = @user.finance_savings_goals.create!(name: "Trip", target_amount: 100)
    plan = @user.finance_purchase_plans.create!(name: "Ticket", price: 50, savings_goal: goal)

    assert goal.destroy
    assert_nil plan.reload.savings_goal_id
  end

  test "deleting an unused account removes its import history" do
    PersonalFinance::TransactionImport.create!(user: @user, account: @account, source_csv: "date,amount")

    assert @account.destroy
  end

  test "a withdrawal from savings is not a goal contribution" do
    goal = @user.finance_savings_goals.create!(name: "Trip", target_amount: 100)
    cash = @user.financial_accounts.create!(name: "Cash", kind: "cash")
    outbound, = PersonalFinance::TransferRecorder.call(user: @user, source_account: @account, destination_account: cash, amount: 10, occurred_on: Date.current)

    assert_not goal.contributions.build(linked_transaction: outbound, amount: 10, contributed_on: Date.current).valid?
  end

  test "a goal knows what each remaining month needs" do
    travel_to Date.new(2026, 3, 10) do
      goal = @user.finance_savings_goals.create!(name: "Trip", target_amount: 1_000, starting_amount: 100, target_date: Date.new(2026, 6, 9))
      assert_equal 450, goal.required_monthly_contribution, "9 June is two whole months away"

      goal.target_date = Date.new(2026, 6, 10)
      assert_equal 300, goal.required_monthly_contribution
      goal.target_date = Date.new(2026, 1, 1)
      assert_equal 900, goal.required_monthly_contribution
      goal.target_date = nil
      assert_nil goal.required_monthly_contribution
      goal.assign_attributes(target_date: Date.new(2026, 6, 10), starting_amount: 1_000)
      assert_nil goal.required_monthly_contribution
    end
  end

  test "a purchase assessment recommends the first payment that fits" do
    account = @user.financial_accounts.create!(name: "Main", kind: "bank", opening_balance: 2_000)
    @user.finance_transactions.create!(account: account, kind: "income", amount: 1_000, occurred_on: Date.current)
    plan = @user.finance_purchase_plans.create!(name: "Phone", price: 6_000, planned_on: Date.current)

    assert_equal :installment_6, plan.assessment.recommended[:key]
    assert_equal 3, plan.assessment.months_until_cash

    plan.price = 2_500
    assert_equal :cash, plan.assessment.recommended[:key]
    assert_equal 1, plan.assessment.months_until_cash

    plan.assign_attributes(price: 100_000)
    assert_nil plan.assessment.recommended

    plan.assign_attributes(price: 500, down_payment: 900)
    assert plan.assessment.scenarios.all? { |scenario| scenario[:monthly_cost] >= 0 && scenario[:down_payment] <= 500 }
  end

  test "the purchase assessment has no waiting time without free cash" do
    plan = @user.finance_purchase_plans.create!(name: "Phone", price: 6_000, planned_on: Date.current)
    assert_nil plan.assessment.months_until_cash
    assert_equal 0, plan.assessment.assumptions[:savings_goal_saved]
  end
end
