module PersonalFinance
  class GoalContributionsController < ApplicationController
    def create
      goal = owned(SavingsGoal).find(params[:savings_goal_id])
      contribution = goal.contributions.new(contribution_params)
      linked = contribution.linked_transaction
      contribution.amount = linked.amount_in_user_currency if linked && linked.account.currency != current_panel_user.currency
      if contribution.save
        redirect_to finance_savings_goal_path(goal), notice: I18n.t("backend.personal_finance.goal_contributions.added")
      else
        redirect_to finance_savings_goal_path(goal), alert: contribution.errors.full_messages.to_sentence
      end
    end

    private

    def contribution_params
      params.require(:goal_contribution).permit(:amount, :contributed_on, :note, :transaction_id)
    end
  end
end
