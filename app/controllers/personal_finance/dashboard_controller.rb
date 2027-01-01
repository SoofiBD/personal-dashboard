module PersonalFinance
  class DashboardController < ApplicationController
    def show
      month = Date.current.all_month
      @outlook = MonthOutlook.new(current_panel_user)
      @total_balance = Account.total_balance(current_panel_user)
      @missing_currencies = (Account.missing_rate_currencies(current_panel_user) + @outlook.missing_currencies).uniq.sort
      @total_debt = owned(Debt).where(active: true).sum(:remaining_amount)
      @budget_rows = budget_rows(month)
      @goals = owned(SavingsGoal).active.order(:target_date).limit(3)
      @recent_transactions = owned(Transaction).where(occurred_on: ..Date.current).includes(:category, :account, :tags).order(occurred_on: :desc, created_at: :desc).limit(6)
      @unread_notifications = owned(Notification).unread.recent_first.limit(3)
      @financial_health = FinancialHealthScore.new(current_panel_user)
      @monthly_cash_flow = cash_flow_for_last_six_months
    end

    private

    def budget_rows(month)
      budget = owned(BudgetPeriod).includes(allocations: {category: %i[parent children]}).find_by(starts_on: month.begin)
      return [] unless budget

      spending = owned(Transaction).expense.during(month).group(:category_id).converted_sum
      budget.allocations.select { |allocation| allocation.planned_amount.positive? }.map do |allocation|
        category = allocation.category
        spent = [category.id, *category.children.map(&:id)].sum { |id| spending[id] || 0 }
        {category: category, planned: allocation.planned_amount, spent: spent, percent: (spent / allocation.planned_amount * 100).round}
      end.sort_by { |row| -row[:percent] }
    end

    def cash_flow_for_last_six_months
      first_month = 5.months.ago.to_date.beginning_of_month
      totals = owned(Transaction).where(kind: %w[income expense], occurred_on: first_month..Date.current.end_of_month)
        .group(Arel.sql("DATE_TRUNC('month', occurred_on)::date"), :kind).converted_sum

      6.times.map do |offset|
        month = first_month + offset.months
        {label: I18n.l(month, format: "%b"), income: totals[[month, "income"]] || 0, expenses: totals[[month, "expense"]] || 0}
      end
    end
  end
end
