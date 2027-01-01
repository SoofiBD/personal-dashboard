require "test_helper"

class SignupsControllerTest < ActionDispatch::IntegrationTest
  PASSWORD = "first-owner-password"

  setup { User.destroy_all }

  test "first visit leads to sign-up, and the form creates an owner who can sign in" do
    get new_session_path
    assert_redirected_to new_signup_path
    follow_redirect!
    assert_select "input[name='user[name]']"
    assert_select "input[name='user[password]']"

    post signup_path, params: {user: {name: "Ada", email: "", password: PASSWORD, password_confirmation: PASSWORD}}
    assert_redirected_to new_session_path
    assert_predicate User.sole, :owner?
    assert_equal "tr", User.sole.locale

    post session_path, params: {identifier: "ada", password: PASSWORD}
    assert_redirected_to root_path
    get finance_root_path
    assert_redirected_to finance_onboarding_path
  end

  test "user errors are written in one language" do
    user = User.new(name: "", email: "x", role: "viewer")
    user.password = "short"
    user.password_confirmation = "other"

    {
      tr: ["Ad boş bırakılamaz", "E-posta geçersiz", "Parola en az 16 karakter olmalı", "Parola tekrarı parolayla aynı olmalı"],
      en: ["Name can't be blank", "Email is invalid", "Password must be at least 16 characters", "Password confirmation must match the password"]
    }.each do |locale, messages|
      I18n.with_locale(locale) do
        user.valid?
        assert_equal messages, user.errors.full_messages
      end
    end
  end

  test "errors are shown and entered values stay" do
    post signup_path, params: {user: {name: "Ada", password: PASSWORD, password_confirmation: "something-else-entirely"}}
    assert_response :unprocessable_content
    assert_select ".form-errors"
    assert_select "input[name='user[name]'][value='Ada']"

    post signup_path, params: {user: {name: "Ada"}}
    assert_response :unprocessable_content
    assert_equal 0, User.count
  end

  test "sign-up closes once an account exists" do
    User.create!(name: "Ada", password: PASSWORD, password_confirmation: PASSWORD)
    get new_signup_path
    assert_redirected_to new_session_path
    post signup_path, params: {user: {name: "Eve", password: PASSWORD, password_confirmation: PASSWORD}}
    assert_redirected_to new_session_path
    assert_equal 1, User.count
  end
end
