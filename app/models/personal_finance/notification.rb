module PersonalFinance
  class Notification < ApplicationRecord
    self.table_name = "finance_notifications"

    belongs_to :user, class_name: "::User"

    validates :kind, :title, :body, presence: true

    scope :unread, -> { where(read_at: nil) }
    scope :recent_first, -> { order(created_at: :desc) }

    # Notifications are written in jobs too, so the recipient's language is used instead of the request's.
    def self.money(user, amount)
      I18n.with_locale(user.locale) { ::ApplicationController.helpers.format_money(amount, user.currency) }
    end

    def read?
      read_at.present?
    end
  end
end
