module PersonalFinance
  class ApplicationController < ::ApplicationController
    before_action :prevent_sensitive_caching
    before_action :require_authentication
    before_action :require_panel_user
    before_action :require_finance_access
    before_action :ensure_onboarding_completed
    helper_method :current_panel_user, :missing_currencies

    private

    def current_panel_user
      @current_panel_user ||= PersonalFinance.current_user_for(self)
    end

    def missing_currencies
      @missing_currencies ||= (Account.missing_rate_currencies(current_panel_user) + owned(Transaction).missing_rate_currencies).uniq.sort
    end

    def require_panel_user
      return if current_panel_user

      raise ActionController::RoutingError, "Not Found"
    end

    def require_finance_access
      return if request.get? || request.head? || current_panel_user.can_manage_finances?

      redirect_to finance_root_path, alert: I18n.t("backend.personal_finance.read_only")
    end

    def ensure_onboarding_completed
      return if controller_name == "onboarding"
      return if current_panel_user&.onboarded?

      redirect_to finance_onboarding_path
    end

    def owned(scope)
      scope.where(user_id: current_panel_user.id)
    end
  end
end
