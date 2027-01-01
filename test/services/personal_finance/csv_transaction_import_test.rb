require "test_helper"

class PersonalFinance::CsvTransactionImportTest < ActiveSupport::TestCase
  setup do
    @user = User.create!(name: "Import User", currency: "TRY", time_zone: "Europe/Istanbul")
    @account = PersonalFinance::Account.create!(user: @user, name: "Card", kind: :bank, opening_balance: 0)
    @category = PersonalFinance::Category.create!(user: @user, name: "Food", kind: :expense, color: "#EF4444")
  end

  test "previews valid rows and flags duplicates" do
    PersonalFinance::Transaction.create!(user: @user, account: @account, category: @category, kind: :expense, amount: 12.5, occurred_on: Date.new(2026, 8, 1), note: "Coffee")
    import = create_import("date,amount,type,category,note\n01.08.2026,\"12,50\",gider,Food,Coffee\n02.08.2026,\"1.234,56\",gider,Food,Lunch")

    parser = PersonalFinance::CsvTransactionImport.new(import, mapping)
    parser.preview

    assert_empty parser.errors
    assert_equal %w[duplicate ready], parser.rows.pluck("status")
    assert_equal "1234.56", parser.rows.second["amount"]
  end

  test "imports ready rows and reports skipped duplicates" do
    import = create_import("date,amount,type,category,note\n2026-08-02,25,expense,Food,Lunch")
    parser = PersonalFinance::CsvTransactionImport.new(import, mapping)
    parser.preview
    import.update!(column_mapping: mapping, preview_rows: parser.rows)

    PersonalFinance::CsvTransactionImport.new(import).confirm!

    assert_equal 1, import.reload.created_count
    assert_equal 1, PersonalFinance::Transaction.where(user: @user, note: "Lunch").count
  end

  test "does not import the same confirmed file twice" do
    import = create_import("date,amount,type,category,note\n2026-08-02,25,expense,Food,Lunch")
    parser = PersonalFinance::CsvTransactionImport.new(import, mapping)
    parser.preview
    import.update!(column_mapping: mapping, preview_rows: parser.rows)

    2.times { PersonalFinance::CsvTransactionImport.new(import).confirm! }

    assert_equal 1, PersonalFinance::Transaction.where(user: @user, note: "Lunch").count
    assert_predicate import.reload, :imported?
  end

  test "rejects oversized CSV shapes before building preview rows" do
    source = ("date,amount\n" + (1..PersonalFinance::CsvTransactionImport::MAX_ROWS + 1).map { |index| "2026-08-01,#{index}" }.join("\n"))
    parser = PersonalFinance::CsvTransactionImport.new(create_import(source), mapping)

    parser.preview

    assert_includes parser.errors, "CSV dosyası en fazla 10000 satır içerebilir."
    assert_empty parser.rows
  end

  test "reads Turkish and English amounts" do
    amounts = {"1.234,56" => "1234.56", "1.234" => "1234.0", "1.234.567" => "1234567.0", "1,234.56" => "1234.56", "12,345" => "12345.0", "12,5" => "12.5", "12.50 TL" => "12.5", "₺1.234,5" => "1234.5", "0.125" => "0.13"}

    rows = preview("date;amount\n" + amounts.keys.map { |amount| "2026-08-01;#{amount}" }.join("\n")).rows

    assert_equal amounts.values, rows.pluck("amount")
  end

  test "rejects amounts the database or the app would refuse" do
    rows = preview("date;amount\n2026-08-01;99999999999999\n2026-08-01;abc\n2026-08-01;0").rows

    assert_equal [I18n.t("backend.personal_finance.csv_import.invalid_amount", locale: :tr)] * 3, rows.pluck("error")
  end

  test "reads dates with two-digit years and times and picks one slash order per file" do
    assert_equal ["2026-08-01", "2026-08-02"], preview("date,amount\n01.08.26,1\n02.08.2026 14:30,1").rows.pluck("occurred_on")
    assert_equal ["2026-07-08", "2026-12-31"], preview("date,amount\n08/07/2026,1\n31/12/2026,1").rows.pluck("occurred_on")
    assert_equal ["2026-08-07", "2026-12-31"], preview("date,amount\n08/07/2026,1\n12/31/2026,1").rows.pluck("occurred_on")
  end

  test "understands upper-case Turkish types and refuses transfers" do
    rows = preview("date,amount,type\n2026-08-01,1,GİDER\n2026-08-01,1,GELİR\n2026-08-01,1,transfer").rows

    assert_equal ["expense", "income"], rows.first(2).pluck("kind")
    assert_match(/Transferler/, rows.third["error"])
  end

  test "keeps repeated purchases but skips what is already recorded in the same account" do
    other = PersonalFinance::Account.create!(user: @user, name: "Other", kind: :bank, opening_balance: 0)
    record = ->(account, kind) { PersonalFinance::Transaction.create!(user: @user, account: account, kind: kind, amount: 20, occurred_on: Date.new(2026, 8, 1), note: "Metro") }
    record.call(@account, :expense)
    record.call(@account, :income)
    record.call(other, :expense)
    import = create_import("date,amount,note\n" + "2026-08-01,20,Metro\n" * 3)

    2.times do
      parser = PersonalFinance::CsvTransactionImport.new(import, mapping.slice("date", "amount", "note")).preview
      assert_equal %w[duplicate ready ready], parser.rows.pluck("status")
      import.update!(preview_rows: parser.rows)
    end
    PersonalFinance::CsvTransactionImport.new(import).confirm!

    assert_equal [2, 1], [import.created_count, import.skipped_count]
    assert_equal 3, @account.transactions.expense.count
  end

  test "imports long notes and rows whose category was deleted after the preview" do
    import = create_import("date,amount,category,note\n2026-08-01,20,Food,#{"x" * 600}")
    import.update!(preview_rows: PersonalFinance::CsvTransactionImport.new(import, mapping.except("type")).preview.rows)
    @category.destroy!

    PersonalFinance::CsvTransactionImport.new(import).confirm!

    transaction = @account.transactions.sole
    assert_equal [nil, 500], [transaction.category_id, transaction.note.length]
  end

  test "signed amounts decide the type when the file has no type column" do
    signed = mapping.except("type")

    rows = PersonalFinance::CsvTransactionImport.new(create_import("date,amount,type,category,note\n2026-08-02,-25,,Food,Lunch\n2026-08-03,900,,,Salary"), signed).preview.rows
    assert_equal [%w[expense 25.0 ready], %w[income 900.0 ready]], rows.map { |row| row.values_at("kind", "amount", "status") }

    unsigned = PersonalFinance::CsvTransactionImport.new(create_import("date,amount,type,category,note\n2026-08-02,25,,Food,Lunch"), signed).preview.rows
    assert_equal ["expense"], unsigned.pluck("kind"), "a file without any minus sign only lists spending"
  end

  private

  def preview(source)
    PersonalFinance::CsvTransactionImport.new(create_import(source), {"date" => "date", "amount" => "amount", "type" => "type"}).preview
  end

  def create_import(source)
    PersonalFinance::TransactionImport.create!(user: @user, account: @account, source_csv: source)
  end

  def mapping
    {"date" => "date", "amount" => "amount", "type" => "type", "category" => "category", "note" => "note"}
  end
end
