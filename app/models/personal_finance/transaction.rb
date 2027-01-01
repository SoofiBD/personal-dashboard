module PersonalFinance
  class Transaction < ApplicationRecord
    self.table_name = "finance_transactions"

    belongs_to :user, class_name: "::User"
    belongs_to :account, class_name: "PersonalFinance::Account", foreign_key: :financial_account_id
    belongs_to :category, class_name: "PersonalFinance::Category", optional: true
    belongs_to :recurring_rule, class_name: "PersonalFinance::RecurringRule", optional: true
    has_many :transaction_tags, class_name: "PersonalFinance::TransactionTag", foreign_key: :transaction_id, dependent: :destroy
    has_many :tags, through: :transaction_tags, class_name: "PersonalFinance::Tag"

    has_one :goal_contribution, class_name: "PersonalFinance::GoalContribution", foreign_key: :transaction_id, dependent: :destroy

    enum :kind, {income: "income", expense: "expense", transfer: "transfer"}, validate: true
    enum :transfer_direction, {outbound: "outbound", inbound: "inbound"}, prefix: true

    # Rate from the account's currency to the user's: the stored pair, else its inverse. NULL when neither
    # exists, so sums leave the row out; report those with missing_rate_currencies.
    # shortcut: old transactions use today's rate, store a rate per transaction once history must not move.
    RATE_SQL = "CASE WHEN financial_accounts.currency = users.currency THEN 1 ELSE COALESCE(direct_rates.rate, 1 / inverse_rates.rate) END"
    CONVERTED_AMOUNT_SQL = "(finance_transactions.amount * #{RATE_SQL})"

    attr_accessor :recurrence_interval, :recurrence_end_date, :recurrence_count, :savings_goal_id

    validates :amount, numericality: {greater_than: 0, less_than_or_equal_to: 99_999_999}
    validates :occurred_on, presence: true
    validates :note, length: {maximum: 500}
    validate :owned_account
    validate :matching_category_kind
    validate :goal_contribution_requires_savings_transfer
    validate :paired_transfer_has_direction

    scope :during, ->(range) { where(occurred_on: range) }
    scope :with_rates, -> {
      joins(:account, :user)
        .joins("LEFT JOIN finance_exchange_rates direct_rates ON direct_rates.user_id = users.id AND direct_rates.base_currency = financial_accounts.currency AND direct_rates.quote_currency = users.currency")
        .joins("LEFT JOIN finance_exchange_rates inverse_rates ON inverse_rates.user_id = users.id AND inverse_rates.base_currency = users.currency AND inverse_rates.quote_currency = financial_accounts.currency")
    }
    scope :search_notes, ->(query) { where("finance_transactions.note ILIKE ?", "%#{sanitize_sql_like(query)}%") }

    # Sum in the user's currency; use instead of sum(:amount) whenever more than one account can be involved.
    def self.converted_sum
      with_rates.sum(CONVERTED_AMOUNT_SQL)
    end

    def self.missing_rate_currencies
      with_rates.where("#{RATE_SQL} IS NULL").distinct.pluck("financial_accounts.currency").sort
    end

    # nil when there is no exchange rate.
    def amount_in_user_currency
      CurrencyConverter.new(user).convert(amount, account.currency)&.round(2)
    end

    private

    def owned_account
      errors.add(:account, :invalid) if account && account.user_id != user_id
    end

    def matching_category_kind
      return unless category
      errors.add(:category, :invalid) if category.user_id != user_id || category.kind != kind
    end

    def goal_contribution_requires_savings_transfer
      return if savings_goal_id.blank?
      errors.add(:base, :goal_needs_savings_transfer) unless transfer? && account&.savings?
    end

    def paired_transfer_has_direction
      return if transfer_group_id.blank?
      errors.add(:transfer_direction, :invalid) unless transfer? && transfer_direction.present?
    end
  end
end
