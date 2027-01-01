module PersonalFinance
  class CashFlowForecast
    attr_reader :months, :baseline_income, :baseline_expenses

    def initialize(user, months: 6, baseline_income: nil, baseline_expenses: nil)
      @user = user
      @months = [months.to_i, 3].max.clamp(3, 6)
      # Recurring transactions are projected from their rules instead.
      averages = MonthlyAverages.new(user, Transaction.where(is_recurring: false))
      @baseline_income = baseline_income || averages.income
      @baseline_expenses = baseline_expenses || averages.expenses
    end

    def starting_balance
      @starting_balance ||= Account.total_balance(@user).to_f
    end

    def projection
      balance = starting_balance
      remaining_goals = active_goals.to_h { |goal| [goal.id, goal.remaining_amount.to_f] }

      future_months.map do |month|
        recurring_income, recurring_expenses = recurring_for(month)
        goal_contributions = goal_contributions_for(remaining_goals)
        purchase_commitments = purchase_commitments_for(month)
        net_change = baseline_income - baseline_expenses + recurring_income - recurring_expenses - goal_contributions - purchase_commitments
        balance += net_change

        {
          month: month,
          label: I18n.l(month, format: "%b %Y"),
          baseline_income: baseline_income.to_f,
          baseline_expenses: baseline_expenses.to_f,
          recurring_income: recurring_income,
          recurring_expenses: recurring_expenses,
          goal_contributions: goal_contributions,
          purchase_commitments: purchase_commitments,
          net_change: net_change,
          balance: balance
        }
      end
    end

    def active_goals
      @active_goals ||= SavingsGoal.where(user: @user, status: "active").to_a
    end

    def purchase_plans
      @purchase_plans ||= PurchasePlan.where(user: @user, planned_on: future_months.first..future_months.last.end_of_month).order(:planned_on).to_a
    end

    private

    def future_months
      @future_months ||= months.times.map { |offset| Date.current.next_month.beginning_of_month + offset.months }
    end

    def recurring_for(month)
      totals = {"income" => 0.0, "expense" => 0.0}
      recurring_rules.each do |rule, amount|
        totals[rule.kind] += amount.to_f * rule.upcoming_occurrences(month.all_month).size
      end
      totals.values
    end

    # Rules with their amount in the user's currency; nil (counted as 0) when there is no rate.
    def recurring_rules
      @recurring_rules ||= begin
        converter = CurrencyConverter.new(@user)
        RecurringRule.active.where(user: @user, kind: %w[income expense]).includes(:account).map { |rule| [rule, converter.convert(rule.amount, rule.account.currency)] }
      end
    end

    def goal_contributions_for(remaining_goals)
      active_goals.sum do |goal|
        amount = [goal.monthly_contribution.to_f, remaining_goals[goal.id]].min
        remaining_goals[goal.id] -= amount
        amount
      end
    end

    def purchase_commitments_for(month)
      purchase_plans.select { |plan| plan.planned_on.between?(month, month.end_of_month) }.sum { |plan| plan.price.to_f }
    end
  end
end
