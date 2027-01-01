module PersonalFinance
  class AccountsController < ApplicationController
    before_action :set_account, only: %i[edit update destroy]
    def index
      @accounts = owned(Account).order(:name).to_a
      @account_histories = Account.balance_histories(@accounts)
      converter = CurrencyConverter.new(current_panel_user)
      # Like every other total, closed accounts and accounts without a rate are left out.
      active_histories = @account_histories.select { |account, _history| account.is_active? }
      @unconverted_accounts = active_histories.keys.reject { |account| converter.convert(1, account.currency) }
      @net_worth_history = 6.times.map do |offset|
        points = active_histories.to_h { |account, history| [account, history[offset]] }
        {month: Date.current.beginning_of_month - (5 - offset).months, balance: points.sum { |account, point| converter.convert(point[:balance], account.currency) || 0 }}
      end
      @converted_total = @net_worth_history.last[:balance]
    end

    def new
      @account = owned(Account).new(kind: "bank")
    end

    def edit
    end

    def create
      @account = owned(Account).new(account_params)
      save_or_render
    end

    def update
      @account.assign_attributes(account_params)
      save_or_render
    end

    def destroy
      if @account.destroy
        redirect_to finance_accounts_path, notice: t("accounts.flash.deleted", default: "Account deleted.")
      else
        redirect_to finance_accounts_path, alert: I18n.t("backend.personal_finance.accounts.in_use")
      end
    end

    private

    def set_account
      @account = owned(Account).find(params[:id])
    end

    def account_params
      params.require(:account).permit(:name, :kind, :opening_balance, :is_active, :currency)
    end

    def save_or_render
      if @account.save
        redirect_to(finance_accounts_path, notice: t("accounts.flash.saved", default: "Account saved."))
      else
        render((action_name == "update") ? :edit : :new, status: :unprocessable_entity)
      end
    end
  end
end
