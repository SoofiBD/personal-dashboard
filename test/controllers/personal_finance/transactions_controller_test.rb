require "test_helper"
require "csv"

class PersonalFinance::TransactionsControllerTest < PersonalFinance::IntegrationTest
  setup do
    @user = User.first || User.create!(name: "Test User", currency: "TRY", time_zone: "Europe/Istanbul")
    @account = PersonalFinance::Account.create!(user: @user, name: "Card", kind: :bank, opening_balance: 1000)
    @category_food = PersonalFinance::Category.create!(user: @user, name: "Food", kind: :expense, color: "#EF4444")
    @category_salary = PersonalFinance::Category.create!(user: @user, name: "Salary", kind: :income, color: "#10B981")

    @t1 = PersonalFinance::Transaction.create!(
      user: @user,
      account: @account,
      category: @category_food,
      kind: :expense,
      amount: 50,
      occurred_on: Date.current - 5.days,
      note: "Weekly groceries buy"
    )

    @t2 = PersonalFinance::Transaction.create!(
      user: @user,
      account: @account,
      category: @category_salary,
      kind: :income,
      amount: 5000,
      occurred_on: Date.current,
      note: "Monthly payout salary"
    )
    @tag = PersonalFinance::Tag.create!(user: @user, name: "Vacation")
    @t1.tags << @tag
  end

  test "should get index with all transactions" do
    get finance_transactions_path
    assert_response :success
    assert_select ".list-title", text: /Weekly groceries buy/
    assert_select ".list-title", text: /Monthly payout salary/
  end

  test "paginates transaction results while preserving the requested page" do
    24.times do |index|
      PersonalFinance::Transaction.create!(user: @user, account: @account, category: @category_food, kind: :expense, amount: index + 1, occurred_on: Date.current, note: "Paged transaction #{index}")
    end

    get finance_transactions_path(page: 2)

    assert_response :success
    assert_select ".tx-row", count: 1
    assert_select ".pagination a", text: "1"
  end

  test "should filter by search query" do
    get finance_transactions_path(q: "groceries")
    assert_response :success
    assert_select ".list-title", text: /Weekly groceries buy/
    assert_select ".list-title", text: /Monthly payout salary/, count: 0
  end

  test "should filter by transaction kind" do
    get finance_transactions_path(kind: "income")
    assert_response :success
    assert_select ".list-title", text: /Monthly payout salary/
    assert_select ".list-title", text: /Weekly groceries buy/, count: 0
  end

  test "should filter by account" do
    other_account = PersonalFinance::Account.create!(user: @user, name: "Cash", kind: :cash, opening_balance: 100)
    get finance_transactions_path(account_id: other_account.id)
    assert_response :success
    assert_select ".list-title", count: 0
  end

  test "should filter by date range" do
    get finance_transactions_path(from: (Date.current - 2.days).to_s, to: Date.current.to_s)
    assert_response :success
    assert_select ".list-title", text: /Monthly payout salary/
    assert_select ".list-title", text: /Weekly groceries buy/, count: 0
  end

  test "should filter by category" do
    get finance_transactions_path(category_id: [@category_food.id.to_s])
    assert_response :success
    assert_select ".list-title", text: /Weekly groceries buy/
    assert_select ".list-title", text: /Monthly payout salary/, count: 0
  end

  test "should filter by tag" do
    get finance_transactions_path(tag_id: @tag.id)

    assert_response :success
    assert_select ".tx-tag", text: "Vacation"
    assert_select ".list-title", text: /Monthly payout salary/, count: 0
  end

  test "creates transaction with comma-separated tags" do
    post finance_transactions_path, params: {transaction: {financial_account_id: @account.id, category_id: @category_food.id, kind: "expense", amount: 80, occurred_on: Date.current, tag_names: "Vacation, Work"}}

    assert_redirected_to finance_transactions_path
    assert_equal %w[Vacation Work], PersonalFinance::Transaction.find_by!(amount: 80).tags.order(:name).pluck(:name)
  end

  test "creates and deletes both sides of a transfer" do
    savings = PersonalFinance::Account.create!(user: @user, name: "Savings", kind: :savings, opening_balance: 0)
    source_balance = @account.current_balance

    post finance_transactions_path, params: {transaction: {financial_account_id: @account.id, transfer_account_id: savings.id, kind: "transfer", amount: 120, occurred_on: Date.current, note: "Move to savings"}}

    assert_redirected_to finance_transactions_path
    outbound = PersonalFinance::Transaction.find_by!(account: @account, kind: "transfer")
    assert_equal 2, PersonalFinance::Transaction.where(transfer_group_id: outbound.transfer_group_id).count
    assert_equal (source_balance - 120).to_f, @account.reload.current_balance.to_f
    assert_equal 120.0, savings.reload.current_balance.to_f

    delete finance_transaction_path(outbound)

    assert_redirected_to finance_transactions_path
    assert_empty PersonalFinance::Transaction.where(transfer_group_id: outbound.transfer_group_id)
  end

  test "exports filtered transactions as an Excel-compatible CSV" do
    from = (Date.current - 7.days).to_s
    to = Date.current.to_s

    get finance_transactions_path(format: :csv, category_id: [@category_food.id], from: from, to: to)

    assert_response :success
    assert_match "text/csv", response.content_type
    assert_equal "\uFEFF", response.body[0]
    expected_month = @t1.occurred_on.strftime("%Y-%m")
    assert_includes response.headers["Content-Disposition"], "transactions_#{expected_month}_#{expected_month}.csv"

    rows = CSV.parse(response.body.delete_prefix("\uFEFF"))
    assert_equal %w[date type amount category account tags note], rows.first
    assert_equal 2, rows.size
    assert_equal [(Date.current - 5.days).iso8601, "expense", "50.0", "Food", "Card", "Vacation", "Weekly groceries buy"], rows.second
  end

  test "exports every filtered transaction regardless of the requested page" do
    24.times do |index|
      PersonalFinance::Transaction.create!(user: @user, account: @account, category: @category_food, kind: :expense, amount: index + 1, occurred_on: Date.current, note: "Export transaction #{index}")
    end

    get finance_transactions_path(format: :csv, page: 2)

    assert_response :success
    assert_equal 27, CSV.parse(response.body.delete_prefix("\uFEFF")).size
  end

  test "groups transactions by day and keeps the export link in step with the filters" do
    get finance_transactions_path(kind: "expense", q: "groceries")

    assert_select ".tx-day", count: 1
    assert_select ".tx-day-heading time[datetime='#{@t1.occurred_on.iso8601}']"
    assert_select "#transaction-results a[href='#{finance_transactions_path(format: :csv, kind: "expense", q: "groceries")}']"
    assert_select ".tx-chips a[href='#{finance_transactions_path(q: "groceries")}']", text: "Gider"
    assert_select ".tx-chips a[href='#{finance_transactions_path(kind: "expense")}']", text: /groceries/
  end

  test "a broken filter address still shows the page" do
    get finance_transactions_path(from: "2026-02-31", account_id: "unknown", kind: "unknown", category_id: ["unknown"])

    assert_response :success
  end

  test "transfers say where the money went and are not shown as income" do
    savings = PersonalFinance::Account.create!(user: @user, name: "Savings", kind: :savings, opening_balance: 0)
    outbound, inbound = PersonalFinance::TransferRecorder.call(user: @user, source_account: @account, destination_account: savings, amount: 120, occurred_on: Date.current)

    get finance_transactions_path(kind: "transfer")

    assert_select ".tx-row", count: 2
    assert_select ".tx-row", text: /Card hesabından çıktı/
    assert_select ".tx-row", text: /Savings hesabına geldi/
    assert_select ".tx-amount", text: "120,00 TRY", count: 2
    assert_select ".tx-amount.value-positive", count: 0

    get edit_finance_transaction_path(outbound)
    assert_select "form[action='#{finance_transaction_path(outbound)}'] button[data-confirm]"
    assert_select ".tx-form", count: 0
    assert_predicate inbound, :persisted?
  end

  test "a rejected transaction keeps what was typed" do
    post finance_transactions_path, params: {transaction: {financial_account_id: @account.id, kind: "expense", amount: 0, occurred_on: Date.current, tag_names: "Vacation, Work"}}

    assert_response :unprocessable_entity
    assert_select ".form-errors"
    assert_select "input[name='transaction[tag_names]'][value='Vacation, Work']"
  end

  test "imports a CSV in three steps and explains rejected rows" do
    csv = "Tarih,Tutar,Tür,Kategori,Not\n2026-01-31,125.50,gider,Food,Import lunch\n2026-13-45,10,gider,Food,Bad date\n"
    file = Rack::Test::UploadedFile.new(StringIO.new(csv), "text/csv", original_filename: "bank.csv")

    post import_finance_transactions_path, params: {csv_file: file, financial_account_id: @account.id}
    assert_response :success
    assert_select "#column_mapping_date option[selected]", text: "Tarih"
    assert_select "#column_mapping_amount option[selected]", text: "Tutar"

    import = PersonalFinance::TransactionImport.where(user: @user).order(:created_at).last
    post preview_import_finance_transactions_path, params: {import_id: import.id, column_mapping: {date: "Tarih", amount: "Tutar", type: "Tür", category: "Kategori", note: "Not"}}
    assert_response :success
    assert_select ".import-error", text: /tarih/i

    assert_difference("PersonalFinance::Transaction.count", 1) { post confirm_import_finance_transactions_path, params: {import_id: import.id} }
    assert_select ".import-error", count: 1
  end
end
