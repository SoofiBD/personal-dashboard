module PersonalFinance
  # The month in the user's currency: what happened up to `date` and what is already known to follow.
  # Amounts without an exchange rate are left out and listed in `missing_currencies`.
  class MonthOutlook
    attr_reader :date

    def initialize(user, date = Date.current)
      @user = user
      @date = date.to_date
      @month = @date.all_month
    end

    def days
      @days ||= @month.map do |day|
        {date: day, income: actual(day, "income"), expenses: actual(day, "expense"), upcoming: upcoming.fetch(day, [])}
      end
    end

    def income
      days.sum { |day| day[:income] }
    end

    def expenses
      days.sum { |day| day[:expenses] }
    end

    def upcoming_income
      upcoming_total(:income)
    end

    def upcoming_expenses
      upcoming_total(:expense)
    end

    def basis
      budgeted.positive? ? :budget : :income
    end

    def spendable
      available = (basis == :budget) ? budgeted : income + upcoming_income - goal_contributions
      available - expenses - upcoming_expenses
    end

    def days_left
      (@month.end - @date).to_i + 1
    end

    def daily_allowance
      ([spendable, 0].max.to_d / days_left).floor(2)
    end

    # Money set aside for goals this month: what was contributed, or the monthly plan while it is still open.
    def goal_contributions
      @goal_contributions ||= begin
        goals = SavingsGoal.where(user: @user)
        contributions = GoalContribution.where(savings_goal: goals)
        this_month = contributions.where(contributed_on: @month).group(:savings_goal_id).sum(:amount)
        total = contributions.group(:savings_goal_id).sum(:amount)
        goals.sum do |goal|
          contributed = this_month.fetch(goal.id, 0)
          next contributed unless goal.active?

          open_amount = goal.target_amount - goal.starting_amount - total.fetch(goal.id, 0)
          goal.monthly_contribution.clamp(contributed, contributed + [open_amount, 0].max)
        end
      end
    end

    def missing_currencies
      upcoming
      (transactions.missing_rate_currencies + @missing_currencies).uniq.sort
    end

    private

    def budgeted
      @budgeted ||= BudgetPeriod.find_by(user: @user, starts_on: @month.begin)&.planned_spending || 0
    end

    def transactions
      Transaction.where(user: @user, kind: %w[income expense], occurred_on: @month)
    end

    def actual(day, kind)
      @actuals ||= transactions.where(occurred_on: ..@date).group(:occurred_on, :kind).converted_sum
      @actuals.fetch([day, kind], 0)
    end

    def upcoming_total(direction)
      upcoming.values.flatten.sum { |entry| (entry[:direction] == direction) ? entry[:amount] : 0 }
    end

    def upcoming
      @upcoming ||= begin
        @missing_currencies = []
        entries = Hash.new { |hash, day| hash[day] = [] }
        add_planned_transactions(entries)
        add_recurring_rules(entries)
        add_subscriptions(entries)
        add_debts(entries)
        entries
      end
    end

    def remaining_days
      (@date + 1)..@month.end
    end

    def add_planned_transactions(entries)
      transactions.where(occurred_on: remaining_days).with_rates.includes(:category)
        .select("finance_transactions.*, #{Transaction::CONVERTED_AMOUNT_SQL} AS converted_amount").each do |transaction|
        next unless transaction.converted_amount

        entries[transaction.occurred_on] << entry(transaction, transaction.converted_amount, :planned)
      end
    end

    def add_recurring_rules(entries)
      recurring_rules.each do |rule|
        dates = rule.upcoming_occurrences(remaining_days)
        next if dates.empty?

        amount = converter.convert(rule.amount, rule.account.currency)
        next @missing_currencies << rule.account.currency unless amount

        subscription = subscriptions.find { |item| item.recurring_rule_id == rule.id }
        item = subscription ? {name: subscription.name, amount: amount, kind: :subscription, direction: :expense} : entry(rule, amount, :recurring)
        dates.each { |day| entries[day] << item }
      end
    end

    # A subscription whose rule still records transactions is already listed through that rule.
    def add_subscriptions(entries)
      recording_rule_ids = recurring_rules.select { |rule| rule.can_generate_on?(rule.next_occurrence_on) }.map(&:id)
      subscriptions.each do |subscription|
        next if recording_rule_ids.include?(subscription.recurring_rule_id)

        day = subscription.next_renewal_on(remaining_days.begin)
        next unless day && remaining_days.cover?(day)

        entries[day] << {name: subscription.name, amount: subscription.amount, kind: :subscription, direction: :expense}
      end
    end

    # Instalments that are due or overdue still have to be paid, so they count as today's.
    def add_debts(entries)
      Debt.active.where(user: @user, next_payment_on: ..@month.end).order(:next_payment_on).each do |debt|
        remaining = debt.remaining_amount
        (0..).each do |index|
          day = debt.following_payment_on(index)
          amount = [debt.monthly_payment, remaining].min
          break if day > @month.end || !amount.positive?

          entries[[day, @date].max] << {name: debt.name, amount: amount, kind: :debt, direction: :expense}
          remaining -= amount
        end
      end
    end

    def entry(record, amount, kind)
      name = record.note.presence || record.category&.name || I18n.t("backend.personal_finance.month_outlook.#{record.kind}", locale: @user.locale)
      {name: name, amount: amount, kind: kind, direction: record.kind.to_sym}
    end

    def recurring_rules
      @recurring_rules ||= RecurringRule.active.where(user: @user, kind: %w[income expense]).includes(:account, :category).to_a
    end

    def subscriptions
      @subscriptions ||= Subscription.active.where(user: @user).to_a
    end

    def converter
      @converter ||= CurrencyConverter.new(@user)
    end
  end
end
