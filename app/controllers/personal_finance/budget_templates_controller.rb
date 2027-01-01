module PersonalFinance
  class BudgetTemplatesController < ApplicationController
    before_action :ensure_predefined_templates
    before_action :set_template, only: %i[update destroy refresh]

    def index
      @templates = owned(BudgetTemplate).order(predefined: :desc, name: :asc)
    end

    def update
      if @template.predefined?
        redirect_to finance_budget_templates_path, alert: I18n.t("backend.personal_finance.budget_templates.predefined_name")
        return
      end

      @template.update!(template_params)
      redirect_to finance_budget_templates_path, notice: I18n.t("backend.personal_finance.budget_templates.renamed")
    rescue ActiveRecord::RecordInvalid
      redirect_to finance_budget_templates_path, alert: I18n.t("backend.personal_finance.budget_templates.rename_failed")
    end

    def destroy
      if @template.predefined?
        redirect_to finance_budget_templates_path, alert: I18n.t("backend.personal_finance.budget_templates.predefined_delete")
      else
        @template.destroy!
        redirect_to finance_budget_templates_path, notice: I18n.t("backend.personal_finance.budget_templates.deleted")
      end
    end

    def refresh
      budget = owned(BudgetPeriod).find_by!(starts_on: Date.strptime(params[:month], "%Y-%m").beginning_of_month)
      BudgetTemplate.save_budget!(user: current_panel_user, budget: budget, name: @template.name)
      redirect_to finance_budget_templates_path, notice: I18n.t("backend.personal_finance.budget_templates.refreshed")
    rescue ArgumentError, ActiveRecord::RecordNotFound
      redirect_to finance_budget_templates_path, alert: I18n.t("backend.personal_finance.budget_templates.invalid_month")
    end

    private

    def ensure_predefined_templates
      BudgetTemplate.ensure_predefined_for!(current_panel_user)
    end

    def set_template
      @template = owned(BudgetTemplate).find(params[:id])
    end

    def template_params
      params.require(:budget_template).permit(:name)
    end
  end
end
