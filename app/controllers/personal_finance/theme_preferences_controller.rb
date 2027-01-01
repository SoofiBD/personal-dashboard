module PersonalFinance
  class ThemePreferencesController < ApplicationController
    include PreviousPage

    # Appearance is not financial data, so viewers may change it too.
    skip_before_action :require_finance_access

    def update
      preference = params[:theme_preference].to_s
      if %w[dark light system].include?(preference)
        current_panel_user.update!(theme_preference: preference)
        redirect_to_previous_page finance_root_path, notice: t("profile.theme_updated")
      else
        redirect_to_previous_page finance_root_path, alert: t("profile.theme_invalid")
      end
    end
  end
end
