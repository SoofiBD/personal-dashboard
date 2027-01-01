require "test_helper"

class FormErrorsTest < PersonalFinance::IntegrationTest
  test "validation messages are translated" do
    messages = I18n.with_locale(:tr) do
      [PersonalFinance::Account, PersonalFinance::Transaction, PersonalFinance::Debt, Learning::Item].flat_map { |model| model.new.tap(&:valid?).errors.full_messages }
    end

    assert_includes messages, "Ad boş bırakılamaz"
    assert_empty messages.grep(/translation missing/i)
  end

  test "a rejected form names the problem next to the field" do
    User.dashboard_owner.update!(onboarded_at: Time.current)

    post finance_accounts_path, params: {account: {name: "", kind: "bank", opening_balance: 0, currency: "TRY"}}

    assert_response :unprocessable_entity
    assert_select ".field_with_errors input[name$='[name]'] + .field-error", count: 1
  end
end
