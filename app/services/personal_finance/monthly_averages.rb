module PersonalFinance
  # Average income and spending per full month over the last three, or fewer when the history is shorter.
  # A user in their first month has no full month yet, so that month so far is used.
  class MonthlyAverages
    MONTHS = 3

    def initialize(user, transactions = Transaction.all)
      @user = user
      @transactions = transactions
    end

    def income = average("income")

    def expenses = average("expense")

    private

    def average(kind)
      @totals ||= @transactions.where(user: @user, occurred_on: period).group(:kind).converted_sum
      @totals.fetch(kind, 0).to_d / months
    end

    def months
      (period.end.year * 12 + period.end.month) - (period.begin.year * 12 + period.begin.month) + 1
    end

    def period
      @period ||= begin
        this_month = Date.current.beginning_of_month
        first_month = Transaction.where(user: @user, kind: %w[income expense]).minimum(:occurred_on)&.beginning_of_month
        from = [this_month - MONTHS.months, first_month].compact.max
        (from < this_month) ? from..(this_month - 1) : this_month..Date.current
      end
    end
  end
end
