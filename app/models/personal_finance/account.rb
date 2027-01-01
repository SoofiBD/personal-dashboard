module PersonalFinance
  class Account < ApplicationRecord
    self.table_name = "financial_accounts"

    belongs_to :user, class_name: "::User"
    has_many :transactions, class_name: "PersonalFinance::Transaction", foreign_key: :financial_account_id, dependent: :restrict_with_error
    has_many :recurring_rules, class_name: "PersonalFinance::RecurringRule", foreign_key: :financial_account_id, dependent: :restrict_with_error

    has_many :transaction_imports, class_name: "PersonalFinance::TransactionImport", foreign_key: :financial_account_id, dependent: :delete_all

    enum :kind, {cash: "cash", bank: "bank", card: "card", savings: "savings"}, validate: true

    scope :active, -> { where(is_active: true) }

    validates :name, presence: true, length: {maximum: 80}
    validates :opening_balance, numericality: true
    validates :currency, presence: true, length: {is: 3}
    before_validation do
      self.currency = (currency.presence || user&.currency || "TRY").to_s.upcase
    end

    def current_balance
      opening_balance + transactions.where(occurred_on: ..Date.current).sum(self.class.balance_sql)
    end

    def balance_history(months: 6)
      first_month = (Date.current.beginning_of_month - (months - 1).months)
      running_balance = opening_balance + transactions.where("occurred_on < ?", first_month).sum(self.class.balance_sql)
      totals = transactions.where(occurred_on: first_month..Date.current).group("DATE_TRUNC('month', occurred_on)").sum(self.class.balance_sql)
      months.times.map do |offset|
        month = first_month + offset.months
        running_balance += totals[month.to_time.beginning_of_month] || 0
        {month: month, balance: running_balance.to_f}
      end
    end

    def self.balance_histories(accounts, months: 6)
      accounts = accounts.to_a
      return {} if accounts.empty?

      first_month = Date.current.beginning_of_month - (months - 1).months
      account_ids = accounts.map(&:id)
      balance_sql = self.balance_sql
      opening_totals = Transaction.where(financial_account_id: account_ids).where("occurred_on < ?", first_month).group(:financial_account_id).sum(balance_sql)
      monthly_totals = Transaction.where(financial_account_id: account_ids, occurred_on: first_month..Date.current).group(:financial_account_id, "DATE_TRUNC('month', occurred_on)").sum(balance_sql).to_h { |(account_id, month), amount| [[account_id, month.to_date.beginning_of_month], amount] }

      accounts.to_h do |account|
        running_balance = account.opening_balance + opening_totals.fetch(account.id, 0)
        history = months.times.map do |offset|
          month = first_month + offset.months
          running_balance += monthly_totals.fetch([account.id, month], 0)
          {month: month, balance: running_balance.to_f}
        end
        [account, history]
      end
    end

    def self.balance_sql
      "CASE WHEN finance_transactions.kind = 'income' THEN finance_transactions.amount WHEN finance_transactions.kind = 'expense' THEN -finance_transactions.amount WHEN finance_transactions.kind = 'transfer' AND finance_transactions.transfer_direction = 'inbound' THEN finance_transactions.amount WHEN finance_transactions.kind = 'transfer' AND finance_transactions.transfer_direction = 'outbound' THEN -finance_transactions.amount ELSE 0 END"
    end

    # Accounts with a `balance` attribute in their own currency, in one query.
    def self.with_balance
      left_joins(:transactions).group("financial_accounts.id")
        .select(sanitize_sql(["financial_accounts.*, financial_accounts.opening_balance + COALESCE(SUM(#{balance_sql}) FILTER (WHERE finance_transactions.occurred_on <= ?), 0) AS balance", Date.current]))
    end

    # Active accounts in the user's currency; accounts without an exchange rate are left out.
    def self.total_balance(user)
      converter = CurrencyConverter.new(user)
      active.where(user: user).with_balance.sum { |account| converter.convert(account.balance, account.currency) || 0 }
    end

    # Currencies that total_balance leaves out because no exchange rate is stored.
    def self.missing_rate_currencies(user)
      converter = CurrencyConverter.new(user)
      active.where(user: user).distinct.pluck(:currency).reject { |currency| converter.convert(1, currency) }.sort
    end
  end
end
