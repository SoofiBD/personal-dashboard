module PersonalFinance
  class NotificationSettingsController < ApplicationController
    def update
      current_panel_user.update!(notification_params)
      redirect_to finance_notifications_path, notice: I18n.t("backend.personal_finance.notification_settings.saved")
    rescue ActiveRecord::RecordInvalid
      redirect_to finance_notifications_path, alert: I18n.t("backend.personal_finance.notification_settings.failed")
    end

    private

    def notification_params
      params.require(:user).permit(:daily_spending_limit, :weekly_spending_limit)
    end
  end
end
