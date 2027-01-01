module PersonalFinance
  class ApplicationRecord < ActiveRecord::Base
    self.abstract_class = true

    private

    # Keeps the wanted day across short months: 31 January, 28 February, 31 March.
    def months_later(date, months, day)
      month = date.beginning_of_month.advance(months: months)
      month.change(day: [day, month.end_of_month.day].min)
    end
  end
end
