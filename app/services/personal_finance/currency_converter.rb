module PersonalFinance
  class CurrencyConverter
    def initialize(user)
      @user = user
    end

    # Returns nil when neither the pair nor its inverse has a rate; Transaction::RATE_SQL follows the same rule.
    def convert(amount, from_currency, to_currency = @user.currency)
      return amount.to_d if from_currency == to_currency
      return amount.to_d * rates[[from_currency, to_currency]] if rates.key?([from_currency, to_currency])

      amount.to_d / rates[[to_currency, from_currency]] if rates.key?([to_currency, from_currency])
    end

    private

    def rates
      @rates ||= ExchangeRate.where(user: @user).pluck(:base_currency, :quote_currency, :rate).to_h { |base, quote, rate| [[base, quote], rate] }
    end
  end
end
