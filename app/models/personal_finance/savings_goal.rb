module PersonalFinance
  class SavingsGoal < ApplicationRecord
    self.table_name = "finance_savings_goals"

    belongs_to :user, class_name: "::User"
    has_many :contributions, class_name: "PersonalFinance::GoalContribution", foreign_key: :savings_goal_id, dependent: :destroy
    has_many :purchase_plans, class_name: "PersonalFinance::PurchasePlan", dependent: :nullify

    enum :status, {active: "active", paused: "paused", completed: "completed", archived: "archived"}, validate: true
    validates :name, presence: true, length: {maximum: 100}
    validates :target_amount, numericality: {greater_than: 0}
    validates :starting_amount, :monthly_contribution, numericality: {greater_than_or_equal_to: 0}

    def saved_amount
      starting_amount + contributions.sum(:amount)
    end

    def remaining_amount
      [target_amount - saved_amount, 0].max
    end

    # What has to be saved each month to get there by the target date.
    def required_monthly_contribution
      remaining = remaining_amount
      return unless target_date && remaining.positive?

      today = Date.current
      months = (target_date.year - today.year) * 12 + target_date.month - today.month
      months -= 1 if target_date.day < today.day
      (remaining / [months, 1].max).ceil(2)
    end

    def estimated_months
      monthly_contribution.positive? ? (remaining_amount / monthly_contribution).ceil : nil
    end
  end
end
