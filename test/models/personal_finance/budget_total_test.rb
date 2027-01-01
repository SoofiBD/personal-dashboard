require "test_helper"

class PersonalFinance::BudgetTotalTest < ActiveSupport::TestCase
  setup do
    @user = User.dashboard_owner
    @home, @food = %w[Home Food].map { |name| category(name) }
    @rent, @power = %w[Rent Power].map { |name| category(name, parent: @home) }
    @budget = PersonalFinance::BudgetPeriod.create!(user: @user, starts_on: Date.current.beginning_of_month, ends_on: Date.current.end_of_month, planned_income: 0)
  end

  test "a subcategory limit is part of its parent's limit, not extra" do
    limit @home, 5000
    limit @rent, 3000
    limit @food, 1000

    assert_equal 6000, @budget.reload.planned_spending
    assert_equal 6000, PersonalFinance::MonthOutlook.new(@user).spendable
  end

  test "subcategory limits count in full when they exceed or replace the parent's" do
    limit @rent, 3000
    limit @power, 900
    assert_equal 3900, @budget.reload.planned_spending

    limit @home, 2000
    assert_equal 3900, @budget.reload.planned_spending
  end

  test "a template reports and applies the same total" do
    limit @home, 5000
    limit @rent, 3000
    template = PersonalFinance::BudgetTemplate.save_budget!(user: @user, budget: @budget, name: "Mine")
    assert_equal 5000, template.total

    template.apply_to!(@budget)
    assert_equal 5000, @budget.reload.planned_income
  end

  private

  def category(name, parent: nil)
    PersonalFinance::Category.create!(user: @user, name: name, kind: "expense", parent: parent)
  end

  def limit(category, amount)
    @budget.allocations.create!(category: category, planned_amount: amount)
  end
end
