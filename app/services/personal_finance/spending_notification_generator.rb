module PersonalFinance
  class SpendingNotificationGenerator
    def self.call(transaction, goal: nil)
      new(transaction, goal).call
    end

    def initialize(transaction, goal)
      @transaction = transaction
      @goal = goal
      @user = transaction.user
    end

    def call
      create_goal_milestone_notification if @goal
      return unless @transaction.expense?

      create_limit_notification(:daily, @user.daily_spending_limit, @transaction.occurred_on..@transaction.occurred_on)
      create_limit_notification(:weekly, @user.weekly_spending_limit, @transaction.occurred_on.beginning_of_week..@transaction.occurred_on.end_of_week)
      create_budget_notification
      create_unusual_spending_notification
    end

    private

    def create_limit_notification(period, limit, range)
      return unless limit.to_d.positive?

      spent = expenses.during(range).converted_sum
      return unless spent > limit

      body = translate("limit_body", period: translate((period == :daily) ? "today" : "this_week"), spent: money(spent), limit: money(limit))
      create_once("#{period}_limit_#{range.begin}", translate("limit_title", period: translate(period)), body)
    end

    def create_budget_notification
      budget = BudgetPeriod.find_by(user: @user, starts_on: @transaction.occurred_on.beginning_of_month)
      return unless budget && @transaction.category

      # A parent's budget covers its children; 0 is what the budget form saves for "no limit".
      category_ids = [@transaction.category_id, @transaction.category.parent_id].compact
      budget.allocations.where(category_id: category_ids, planned_amount: 0.01..).includes(:category).each do |allocation|
        next unless allocation.spent > allocation.planned_amount

        body = translate("budget_body", category: allocation.category.name, amount: money(allocation.planned_amount))
        create_once("budget_overspend_#{budget.id}_#{allocation.id}", translate("budget_title"), body)
      end
    end

    def create_unusual_spending_notification
      amount = Transaction.where(id: @transaction.id).converted_sum
      previous = expenses.where("occurred_on < ?", @transaction.occurred_on).order(occurred_on: :desc).limit(10)
        .with_rates.pluck(Arel.sql(Transaction::CONVERTED_AMOUNT_SQL)).compact
      return if previous.size < 3 || amount < previous.sum / previous.size * 2

      body = translate("unusual_body", amount: money(amount))
      create_once("unusual_spending_#{@transaction.id}", translate("unusual_title"), body)
    end

    def create_goal_milestone_notification
      percentage = (@goal.saved_amount / @goal.target_amount * 100).floor
      milestone = [100, 75, 50, 25].find { |value| percentage >= value }
      return unless milestone

      title = translate("goal_title", milestone: milestone)
      body = translate("goal_body", goal: @goal.name, milestone: milestone)
      create_once("goal_milestone_#{@goal.id}_#{milestone}", title, body)
    end

    def expenses
      Transaction.where(user: @user, kind: "expense")
    end

    def create_once(kind, title, body)
      return if Notification.exists?(user: @user, kind: kind)

      Notification.create!(user: @user, kind: kind, title: title, body: body)
    end

    def money(amount)
      Notification.money(@user, amount)
    end

    def translate(key, **options)
      I18n.t("backend.personal_finance.notifications.#{key}", **options, locale: @user.locale)
    end
  end
end
