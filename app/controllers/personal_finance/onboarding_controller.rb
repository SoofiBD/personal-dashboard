module PersonalFinance
  class OnboardingController < ApplicationController
    CURRENCIES = %w[TRY USD EUR GBP CHF CAD AUD JPY].freeze
    STEP_BY_RECORD = {"PersonalFinance::Account" => 2, "PersonalFinance::BudgetAllocation" => 3}.freeze

    skip_before_action :ensure_onboarding_completed
    before_action :leave_when_nothing_to_set_up

    def show
      load_form
    end

    def create
      ActiveRecord::Base.transaction do
        save_currency
        save_accounts
        save_budget(SeedDefaultCategories.call(current_panel_user).index_by(&:name))
        current_panel_user.update!(onboarded_at: Time.current)
      end

      redirect_to finance_root_path, notice: t("onboarding.completed_notice")
    rescue ActiveRecord::RecordInvalid => error
      @errors = error.record.errors.full_messages
      @step = STEP_BY_RECORD.fetch(error.record.class.name, 1)
      load_form
      render :show, status: :unprocessable_content
    end

    def skip
      ActiveRecord::Base.transaction do
        SeedDefaultCategories.call(current_panel_user)
        save_budget({})
        current_panel_user.update!(onboarded_at: Time.current)
      end

      redirect_to finance_root_path, notice: t("onboarding.skipped_notice")
    end

    private

    # Running setup twice would duplicate accounts. Viewers cannot save it, so they would be stuck here.
    def leave_when_nothing_to_set_up
      current_panel_user.touch(:onboarded_at) unless current_panel_user.onboarded? || current_panel_user.can_manage_finances?
      redirect_to finance_root_path if current_panel_user.onboarded?
    end

    def load_form
      @step ||= 1
      @currency = current_panel_user.currency
      @accounts = account_rows.presence || %w[cash bank].map { |kind| {name: t("onboarding.kinds.#{kind}"), kind: kind} }
      @categories = SeedDefaultCategories::DEFAULT_EXPENSE_CATEGORIES
      @limits = limits
    end

    def save_currency
      currency = params[:currency].to_s.upcase
      current_panel_user.update!(currency: currency) if CURRENCIES.include?(currency)
    end

    def save_accounts
      account_rows.each do |row|
        next if row[:name].blank?

        current_panel_user.financial_accounts.create!(
          name: row[:name].strip,
          kind: row[:kind].presence_in(Account.kinds.keys) || "cash",
          opening_balance: amount(row[:opening_balance]),
          currency: current_panel_user.currency, # the column defaults to TRY
          is_active: true
        )
      end
    end

    def save_budget(categories)
      period = current_panel_user.finance_budget_periods.find_or_initialize_by(starts_on: Date.current.beginning_of_month)
      period.update!(ends_on: Date.current.end_of_month, planned_income: amount(params[:planned_income]))

      limits.each do |name, value|
        next if ["", "0"].include?(value.to_s.strip) || !categories.key?(name)

        period.allocations.create!(category: categories.fetch(name), planned_amount: amount(value))
      end
    end

    def account_rows
      rows = params.permit(accounts: %i[name kind opening_balance])[:accounts] || []
      rows.respond_to?(:values) ? rows.values : rows
    end

    def limits
      params[:allocations].is_a?(ActionController::Parameters) ? params[:allocations].to_unsafe_h : {}
    end

    # Left as text so the models reject anything that is not a number.
    def amount(value)
      value.to_s.strip.tr(",", ".").presence || 0
    end
  end
end
