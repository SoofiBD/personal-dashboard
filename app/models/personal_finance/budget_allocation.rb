module PersonalFinance
  class BudgetAllocation < ApplicationRecord
    self.table_name = "finance_budget_allocations"

    belongs_to :budget_period, class_name: "PersonalFinance::BudgetPeriod"
    belongs_to :category, class_name: "PersonalFinance::Category"

    validates :category_id, uniqueness: {scope: :budget_period_id}
    validates :planned_amount, numericality: {greater_than_or_equal_to: 0}
    validate :expense_category_owned_by_budget_user

    # A subcategory's limit is part of its parent's, so the larger of the two counts.
    def self.combine(limits)
      limits.group_by { |category, _amount| category.parent_id || category.id }.sum do |root_id, rows|
        parent, children = rows.partition { |category, _amount| category.id == root_id }
        [parent.sum(&:last), children.sum(&:last)].max
      end
    end

    def target_category_ids
      category ? category.self_and_descendant_ids : [category_id]
    end

    def spent
      return 0 unless budget_period && category
      PersonalFinance::Transaction.where(
        user_id: budget_period.user_id,
        category_id: target_category_ids,
        kind: "expense",
        occurred_on: budget_period.starts_on..budget_period.ends_on
      ).converted_sum
    end

    def remaining
      planned_amount - spent
    end

    private

    def expense_category_owned_by_budget_user
      return unless budget_period && category
      errors.add(:category, :invalid) unless category.user_id == budget_period.user_id && category.expense?
    end
  end
end
