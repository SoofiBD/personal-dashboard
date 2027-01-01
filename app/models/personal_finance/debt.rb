module PersonalFinance
  class Debt < ApplicationRecord
    self.table_name = "finance_debts"
    belongs_to :user, class_name: "::User"
    has_many :payments, class_name: "PersonalFinance::DebtPayment", dependent: :destroy

    scope :active, -> { where(active: true) }
    validates :name, presence: true
    validates :total_amount, :remaining_amount, :monthly_payment, numericality: {greater_than_or_equal_to: 0}
    validates :remaining_installments, numericality: {only_integer: true, greater_than_or_equal_to: 0}

    before_save :remember_payment_day

    # The last instalment is often smaller than the others.
    def next_payment_amount
      [monthly_payment, remaining_amount].min
    end

    def payoff_date
      return unless next_payment_on && remaining_installments.positive?
      following_payment_on(remaining_installments - 1)
    end

    def following_payment_on(months = 1)
      months_later(next_payment_on, months, payment_day || next_payment_on.day) if next_payment_on
    end

    private

    # After 31 January comes 28 February, but the payment day is still the 31st.
    def remember_payment_day
      return if next_payment_on.nil?

      shortened = next_payment_on == next_payment_on.end_of_month && payment_day.to_i > next_payment_on.day
      self.payment_day = next_payment_on.day unless shortened
    end
  end
end
