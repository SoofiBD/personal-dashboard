require "test_helper"

class PersonalFinance::DataControllerTest < PersonalFinance::IntegrationTest
  setup do
    @user = User.dashboard_owner
    @user.update!(onboarded_at: Time.current)
  end

  test "shows backup export options" do
    get finance_data_path

    assert_response :success
    assert_select "a[href='#{export_finance_data_path(format: :json)}']", text: I18n.t("data_backup.download_json")
    assert_select "a[href='#{export_finance_data_path(format: :csv)}']", text: I18n.t("data_backup.download_csv")
  end

  test "a downloaded backup restores deleted and edited records and keeps newer ones" do
    deleted = PersonalFinance::Account.create!(user: @user, name: "Deleted later", kind: "bank", opening_balance: 100)
    edited = PersonalFinance::Account.create!(user: @user, name: "Before", kind: "bank", opening_balance: 50)
    get export_finance_data_path(format: :json)
    backup = Rack::Test::UploadedFile.new(StringIO.new(response.body), "application/json", original_filename: "backup.json")

    deleted.destroy!
    edited.update!(name: "After")
    newer = PersonalFinance::Account.create!(user: @user, name: "Newer", kind: "cash", opening_balance: 1)
    post import_finance_data_path, params: {backup_file: backup}

    assert_redirected_to finance_data_path
    assert_equal I18n.t("data_backup.restored"), flash[:notice]
    assert_equal ["Before", "Deleted later", "Newer"], PersonalFinance::Account.where(id: [deleted.id, edited.id, newer.id]).order(:name).pluck(:name)
  end

  test "restore asks for confirmation" do
    get finance_data_path

    assert_select "form[action='#{import_finance_data_path}'][data-confirm]"
  end

  test "files that are not a backup are refused without an error page" do
    unknown_column = {metadata: {version: 2}, data: {accounts: [{id: SecureRandom.uuid, user_id: @user.id, name: "x", kind: "bank", nope: 1}]}}.to_json
    ["[]", "1", "not json", "\xFF\xFE".b, "{}", unknown_column].each do |content|
      upload = Rack::Test::UploadedFile.new(StringIO.new(content), "application/json", original_filename: "backup.json")
      assert_no_difference("PersonalFinance::Account.count", content) do
        post import_finance_data_path, params: {backup_file: upload}
      end
      assert_redirected_to finance_data_path, content
      assert flash[:alert].present?
    end

    post import_finance_data_path, params: {backup_file: "text"}
    assert_redirected_to finance_data_path
    post import_finance_data_path
    assert_redirected_to finance_data_path
  end

  test "exports the current users data as json" do
    account = PersonalFinance::Account.create!(user: @user, name: "Backup account", kind: "bank", opening_balance: 100)

    get export_finance_data_path(format: :json)

    assert_response :success
    assert_equal "application/json", response.media_type

    payload = JSON.parse(response.body)
    assert_equal 2, payload.dig("metadata", "version")
    assert_includes payload.dig("data", "accounts").pluck("id"), account.id
    assert_includes payload.fetch("data").keys, "budget_allocations"
    assert_includes payload.fetch("data").keys, "transaction_tags"
  end

  test "exports the current users data as csv" do
    PersonalFinance::Account.create!(user: @user, name: "Backup account", kind: "bank", opening_balance: 100)

    get export_finance_data_path(format: :csv)

    assert_response :success
    assert_equal "text/csv", response.media_type
    assert_equal %w[table id attributes], CSV.parse(response.body).first
  end

  test "imports a JSON backup for the current user" do
    upload = fixture_file_upload("finance-backup.json", "application/json")

    assert_difference("PersonalFinance::Account.count", 1) do
      post import_finance_data_path, params: {backup_file: upload}
    end

    assert_redirected_to finance_data_path
    assert_equal "Imported account", PersonalFinance::Account.where(user: @user).order(:created_at).last.name
  end
end
