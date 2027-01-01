module PersonalFinance
  class PaymentReminderNotificationGenerator
    SUBSCRIPTION_LEAD_DAYS = 3
    DEBT_LEAD_DAYS = 5

    def self.call(today: Date.current)
      new(today: today).call
    end

    def initialize(today:)
      @today = today
    end

    def call
      create_subscription_renewal_notifications
      create_debt_payment_notifications
      create_subscription_review_notifications
    end

    private

    # The whole window is checked, not one day, so a missed run or a late entry still gets its reminder;
    # the kind holds the payment date, which keeps it to one reminder per payment.
    def create_subscription_renewal_notifications
      Subscription.active.where.not(renewal_on: nil).includes(:user).find_each do |subscription|
        renewal_on = subscription.next_renewal_on(@today)
        next if renewal_on > @today + SUBSCRIPTION_LEAD_DAYS

        create_once(subscription.user, "subscription_renewal_#{subscription.id}_#{renewal_on}", "subscription_renewal", name: subscription.name, date: renewal_on, amount: subscription.amount)
      end
    end

    def create_debt_payment_notifications
      Debt.active.where(next_payment_on: @today..(@today + DEBT_LEAD_DAYS)).includes(:user).find_each do |debt|
        create_once(debt.user, "debt_payment_#{debt.id}_#{debt.next_payment_on}", "debt_payment", name: debt.name, date: debt.next_payment_on, amount: debt.next_payment_amount)
      end
    end

    def create_subscription_review_notifications
      Subscription.active.includes(:user).find_each do |subscription|
        next unless subscription.potentially_cancellable?

        create_once(subscription.user, "subscription_review_#{subscription.id}_#{@today.beginning_of_month}", "subscription_review", name: subscription.name)
      end
    end

    def create_once(user, kind, text, name:, date: nil, amount: nil)
      Notification.find_or_create_by!(user: user, kind: kind) do |notification|
        scope = "backend.personal_finance.notifications"
        notification.title = I18n.t("#{text}_title", scope: scope, locale: user.locale)
        notification.body = I18n.t("#{text}_body", scope: scope, locale: user.locale, name: name,
          date: date && I18n.l(date, locale: user.locale), amount: Notification.money(user, amount))
      end
    end
  end
end
