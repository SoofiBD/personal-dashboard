module PersonalFinance
  class DebtPayment < ApplicationRecord
    self.table_name = "finance_debt_payments"
    belongs_to :debt, class_name: "PersonalFinance::Debt"
    validates :amount, numericality: {greater_than: 0}
    # Only when paying: afterwards the balance is already lower.
    validates :amount, numericality: {less_than_or_equal_to: ->(payment) { payment.debt&.remaining_amount || 0 }}, on: :create
    validates :paid_on, presence: true
    after_create :update_debt_balance

    private

    def update_debt_balance
      debt.with_lock do
        remaining_amount = debt.remaining_amount - amount
        if remaining_amount.negative?
          errors.add(:amount, :exceeds_balance)
          raise ActiveRecord::RecordInvalid, self
        end

        debt.update!(
          remaining_amount: remaining_amount,
          remaining_installments: remaining_installments(remaining_amount),
          next_payment_on: (debt.following_payment_on if remaining_amount.positive?),
          active: remaining_amount.positive?
        )
      end
    end

    def remaining_installments(remaining_amount)
      return 0 if remaining_amount.zero? || debt.remaining_installments.zero?

      [debt.remaining_installments - 1, 1].max
    end
  end
end
