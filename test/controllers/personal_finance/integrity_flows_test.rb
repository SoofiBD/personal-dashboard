require "test_helper"

class PersonalFinance::IntegrityFlowsTest < PersonalFinance::IntegrationTest
  setup do
    @user = User.dashboard_owner
    @user.update!(onboarded_at: Time.current)
    @bank = @user.financial_accounts.create!(name: "Bank", kind: "bank", currency: "USD")
    @savings = @user.financial_accounts.create!(name: "Savings", kind: "savings", currency: "USD")
    @category = @user.finance_categories.create!(name: "Ulaşım", kind: "expense", color: "#EF4444")
    @goal = @user.finance_savings_goals.create!(name: "Trip", target_amount: 50_000)
  end

  test "a foreign transfer counts towards the goal in the user's currency and leaves with its contribution" do
    PersonalFinance::ExchangeRate.create!(user: @user, base_currency: "USD", quote_currency: "TRY", rate: 40)
    transfer(savings_goal_id: @goal.id)

    assert_redirected_to finance_transactions_path
    assert_equal 400, @goal.saved_amount

    assert_difference("PersonalFinance::Transaction.count", -2) { delete finance_transaction_path(@goal.contributions.sole.linked_transaction) }
    assert_equal 0, @goal.saved_amount
  end

  test "a transfer is not half saved when its goal contribution fails" do
    assert_no_difference(["PersonalFinance::Transaction.count", "PersonalFinance::GoalContribution.count"]) { transfer(savings_goal_id: @goal.id) }

    assert_response :unprocessable_entity
  end

  test "linking a foreign transfer on the goal page converts it" do
    PersonalFinance::ExchangeRate.create!(user: @user, base_currency: "USD", quote_currency: "TRY", rate: 40)
    transfer
    inbound = @user.finance_transactions.transfer_direction_inbound.sole

    post finance_savings_goal_goal_contributions_path(@goal), params: {goal_contribution: {transaction_id: inbound.id, amount: 10, contributed_on: Date.current}}

    assert_equal 400, @goal.saved_amount
  end

  test "an expense cannot be edited into a transfer without a second account" do
    expense = @user.finance_transactions.create!(account: @bank, category: @category, kind: "expense", amount: 10, occurred_on: Date.current)

    patch finance_transaction_path(expense), params: {transaction: {kind: "transfer", category_id: "", amount: 10}}

    assert_response :unprocessable_entity
    assert_equal(-10, @bank.current_balance)
  end

  test "a transaction is not saved when one of its tags is invalid" do
    assert_no_difference("PersonalFinance::Transaction.count") do
      post finance_transactions_path, params: {transaction: {financial_account_id: @bank.id, kind: "expense", amount: 10, occurred_on: Date.current, tag_names: "x" * 60}}
    end

    assert_response :unprocessable_entity
  end

  test "accounts and categories in use explain why they stay" do
    child = @user.finance_categories.create!(name: "Taksi", kind: "expense", color: "#EF4444", parent: @category)
    @user.finance_transactions.create!(account: @bank, category: child, kind: "expense", amount: 10, occurred_on: Date.current)

    delete finance_account_path(@bank)
    assert_redirected_to finance_accounts_path
    assert_match "kullanılıyor", flash[:alert]

    delete finance_category_path(@category)
    assert_redirected_to finance_categories_path
    assert_match "alt kategori", flash[:alert]
  end

  test "imports semicolon files saved by Turkish Excel without losing letters" do
    file = Tempfile.new(["bank", ".csv"], binmode: true)
    file.write("tarih;tutar;kategori;açıklama\r\n01.08.2026;1.234,56;Ulaşım;Şoför ücreti\r\n".encode("Windows-1254"))
    file.rewind

    post import_finance_transactions_path, params: {financial_account_id: @bank.id, csv_file: Rack::Test::UploadedFile.new(file.path, "text/csv")}
    assert_response :success
    import = PersonalFinance::TransactionImport.sole
    post preview_import_finance_transactions_path(import_id: import.id), params: {column_mapping: {date: "tarih", amount: "tutar", category: "kategori", note: "açıklama"}}

    row = import.reload.preview_rows.sole
    assert_equal ["ready", "1234.56", @category.id, "Şoför ücreti"], row.values_at("status", "amount", "category_id", "note")
  ensure
    file&.close!
  end

  test "form errors are written in Turkish" do
    post finance_transactions_path, params: {transaction: {financial_account_id: @bank.id, kind: "expense", amount: "", occurred_on: ""}}

    assert_select ".form-errors", text: /Tutar bir sayı olmalı/
    assert_select ".form-errors", text: /Tarih boş bırakılamaz/
  end

  test "ids of another user are refused" do
    other = User.create!(name: "Other", currency: "TRY", time_zone: "Europe/Istanbul")
    account = other.financial_accounts.create!(name: "Private", kind: "bank")
    category = other.finance_categories.create!(name: "Private", kind: "expense", color: "#EF4444")
    goal = other.finance_savings_goals.create!(name: "Private", target_amount: 10)
    rule = PersonalFinance::RecurringRule.create!(user: other, account: account, kind: "expense", amount: 1, starts_on: Date.current, last_generated_on: Date.current, recurrence_interval: "monthly")
    valid = {financial_account_id: @bank.id, kind: "expense", amount: 1, occurred_on: Date.current}

    assert_no_difference(["PersonalFinance::Transaction.count", "PersonalFinance::GoalContribution.count", "PersonalFinance::Subscription.count", "PersonalFinance::PurchasePlan.count", "PersonalFinance::Category.count", "PersonalFinance::TransactionImport.count"]) do
      post finance_transactions_path, params: {transaction: valid.merge(financial_account_id: account.id)}
      assert_response :unprocessable_entity
      post finance_transactions_path, params: {transaction: valid.merge(category_id: category.id)}
      assert_response :unprocessable_entity
      post finance_transactions_path, params: {transaction: valid.merge(kind: "transfer", transfer_account_id: account.id)}
      assert_response :not_found
      transfer(savings_goal_id: goal.id)
      assert_response :not_found
      post finance_subscriptions_path, params: {subscription: {name: "A", amount: 1, billing_interval: "monthly", recurring_rule_id: rule.id}}
      assert_response :unprocessable_entity
      post finance_purchase_plans_path, params: {purchase_plan: {name: "A", price: 1, savings_goal_id: goal.id}}
      assert_response :unprocessable_entity
      post finance_categories_path, params: {category: {name: "A", kind: "expense", color: "#EF4444", parent_id: category.id}}
      assert_response :unprocessable_entity
      post import_finance_transactions_path, params: {financial_account_id: account.id, csv_file: fixture_file_upload("finance-backup.json", "text/csv")}
      assert_response :unprocessable_entity
    end
    delete finance_account_path(account)
    assert_response :not_found
  end

  test "saving or deleting a transaction returns to the filtered list" do
    expense = @user.finance_transactions.create!(account: @bank, category: @category, kind: "expense", amount: 10, occurred_on: Date.current)
    get finance_transactions_path(kind: "expense")

    patch finance_transaction_path(expense), params: {transaction: {amount: 12}}
    assert_redirected_to finance_transactions_path(kind: "expense")
    delete finance_transaction_path(expense)
    assert_redirected_to finance_transactions_path(kind: "expense")
  end

  test "day totals cover the whole day in the user's currency without transfers" do
    PersonalFinance::ExchangeRate.create!(user: @user, base_currency: "USD", quote_currency: "TRY", rate: 40)
    tags = %w[one two].map { |name| PersonalFinance::Tag.create!(user: @user, name: name) }
    26.times { @user.finance_transactions.create!(account: @bank, kind: "expense", amount: 1, occurred_on: Date.current).tags = tags }
    @user.finance_transactions.create!(account: @bank, kind: "income", amount: 30, occurred_on: Date.current)
    transfer

    get finance_transactions_path
    assert_equal({Date.current => 160}, controller.view_assigns["day_totals"])

    get finance_transactions_path(tag_id: tags.first.id)
    assert_equal({Date.current => -1040}, controller.view_assigns["day_totals"])
  end

  test "a recurring rule's amount and note can be changed" do
    rule = PersonalFinance::RecurringRule.create!(user: @user, account: @bank, category: @category, kind: "expense", amount: 100, starts_on: Date.current, last_generated_on: Date.current, recurrence_interval: "monthly")

    patch finance_recurring_rule_path(rule), params: {recurring_rule: {amount: 120, note: "Rent"}}

    assert_equal [120, "Rent"], [rule.reload.amount, rule.note]
  end

  test "category suggestions stay within the chosen kind" do
    refund = @user.finance_categories.create!(name: "Refund", kind: "income", color: "#EF4444")
    2.times { @user.finance_transactions.create!(account: @bank, category: refund, kind: "income", amount: 10, occurred_on: Date.current, note: "Metro") }
    @user.finance_transactions.create!(account: @bank, category: @category, kind: "expense", amount: 10, occurred_on: Date.current, note: "Metro")

    suggestion = ->(**params) {
      get category_suggestion_finance_transactions_path(note: "metro", **params)
      response.parsed_body["category_id"]
    }
    assert_equal refund.id, suggestion.call
    assert_equal @category.id, suggestion.call(kind: "expense")
  end

  test "merging without a source tag says so" do
    target = PersonalFinance::Tag.create!(user: @user, name: "Travel")

    patch merge_finance_tags_path, params: {target_id: target.id}

    assert_equal I18n.t("backend.personal_finance.tags.no_source", locale: @user.locale), flash[:alert]
  end

  private

  def transfer(extra = {})
    post finance_transactions_path, params: {transaction: {financial_account_id: @bank.id, transfer_account_id: @savings.id, kind: "transfer", amount: 10, occurred_on: Date.current}.merge(extra)}
  end
end
