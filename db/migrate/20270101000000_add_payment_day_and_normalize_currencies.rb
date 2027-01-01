class AddPaymentDayAndNormalizeCurrencies < ActiveRecord::Migration[8.1]
  def up
    # The day a debt is normally paid, so that 31 January, 28 February goes on to 31 March.
    add_column :finance_debts, :payment_day, :integer
    execute "UPDATE finance_debts SET payment_day = EXTRACT(DAY FROM next_payment_on) WHERE next_payment_on IS NOT NULL"

    # Codes typed in lower case never matched an exchange rate.
    execute "UPDATE users SET currency = UPPER(currency) WHERE currency <> UPPER(currency)"
    execute "UPDATE financial_accounts SET currency = UPPER(currency) WHERE currency <> UPPER(currency)"
  end

  def down
    remove_column :finance_debts, :payment_day
  end
end
