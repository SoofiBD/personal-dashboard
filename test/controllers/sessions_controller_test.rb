require "test_helper"

class SessionsControllerTest < ActionDispatch::IntegrationTest
  PASSWORD = ENV.fetch("DASHBOARD_AUTH_PASSWORD")

  setup do
    @owner = User.dashboard_owner
    @owner.update!(password: PASSWORD, password_confirmation: PASSWORD, onboarded_at: Time.current)
    RateLimitCounter.delete_all
  end

  test "valid password creates an authenticated session" do
    post session_path, params: {password: PASSWORD}

    assert_redirected_to root_path
    follow_redirect!
    assert_redirected_to finance_root_path
    follow_redirect!
    assert_response :success
  end

  test "blank identifier cannot silently sign in as the owner when other accounts exist" do
    User.create!(name: "Nisa", email: "nisa@example.test", role: "editor", currency: "TRY", time_zone: "Europe/Istanbul", password: PASSWORD, password_confirmation: PASSWORD)

    post session_path, params: {password: PASSWORD}

    assert_response :unprocessable_content
    get finance_root_path
    assert_redirected_to new_session_path
  end

  test "login returns to the requested finance path" do
    get export_finance_data_path(format: :json)
    post session_path, params: {password: PASSWORD}

    assert_redirected_to export_finance_data_path(format: :json)
  end

  test "oversized return paths are not persisted in the cookie session" do
    get finance_transactions_path(search: "x" * 3000)
    post session_path, params: {password: PASSWORD}

    assert_redirected_to root_path
  end

  test "invalid password does not create an authenticated session" do
    post session_path, params: {password: "incorrect-password"}

    assert_response :unprocessable_content
    get finance_root_path
    assert_redirected_to new_session_path
  end

  test "login is rate limited after repeated invalid passwords" do
    SessionsController::LOGIN_ATTEMPT_LIMIT.times do
      post session_path, params: {password: "incorrect-password"}, headers: {"REMOTE_ADDR" => "192.0.2.1"}
      assert_response :unprocessable_content
    end

    post session_path, params: {password: "incorrect-password"}, headers: {"REMOTE_ADDR" => "192.0.2.1"}
    assert_response :too_many_requests
    assert_equal SessionsController::LOGIN_ATTEMPT_WINDOW.to_i.to_s, response.headers["Retry-After"]
    assert_select "h1", I18n.t("auth.throttled_title")
  end

  test "failed sign-in keeps the identifier and the page can still change language" do
    post session_path, params: {identifier: "someone@example.test", password: "incorrect-password"}
    assert_select "input[name='identifier'][value='someone@example.test']"
    assert_select "[style]", 0

    get change_locale_path(:en), headers: {"Referer" => "http://www.example.com/session"}
    assert_redirected_to new_session_path
    get change_locale_path(:tr), headers: {"Referer" => "http://www.example.com/password/new"}
    assert_redirected_to "http://www.example.com/password/new"
  end

  test "logout invalidates the authenticated session" do
    post session_path, params: {password: PASSWORD}
    delete session_path
    get finance_root_path

    assert_redirected_to new_session_path
  end

  test "password rotation revokes the existing session" do
    post session_path, params: {password: PASSWORD}
    @owner.rotate_dashboard_password!("rotated-dashboard-password")
    get finance_root_path

    assert_redirected_to new_session_path
  end

  test "deleted session user is rejected" do
    orphaned_user = User.create!(name: "Temporary User", email: "temporary@example.test", currency: "TRY", time_zone: "Europe/Istanbul", role: "viewer", password: PASSWORD, password_confirmation: PASSWORD, onboarded_at: Time.current)
    post session_path, params: {identifier: orphaned_user.email, password: PASSWORD}
    orphaned_user.destroy!
    get finance_root_path

    assert_redirected_to new_session_path
  end

  test "mfa-enabled user must complete a second step before accessing finance data" do
    @owner.prepare_mfa!
    @owner.enable_mfa!(Totp.code_for(@owner.mfa_secret))

    post session_path, params: {password: PASSWORD}
    assert_redirected_to mfa_path

    get finance_root_path
    assert_redirected_to new_session_path

    post verify_mfa_path, params: {code: Totp.code_for(@owner.mfa_secret)}
    assert_redirected_to root_path
  end

  test "login MFA challenge is rate limited and invalidated after repeated invalid codes" do
    @owner.prepare_mfa!
    @owner.enable_mfa!(Totp.code_for(@owner.mfa_secret))

    post session_path, params: {password: PASSWORD}
    assert_redirected_to mfa_path

    MfaController::MFA_ATTEMPT_LIMIT.times do
      post verify_mfa_path, params: {code: "000000"}, headers: {"REMOTE_ADDR" => "192.0.2.1"}
      assert_response :unprocessable_content
    end

    post verify_mfa_path, params: {code: "000000"}, headers: {"REMOTE_ADDR" => "198.51.100.1"}
    assert_response :too_many_requests
    assert_equal MfaController::MFA_ATTEMPT_WINDOW.to_i.to_s, response.headers["Retry-After"]

    get finance_root_path
    assert_redirected_to new_session_path
  end

  test "a valid MFA code remains accepted before the rate limit is reached" do
    @owner.prepare_mfa!
    @owner.enable_mfa!(Totp.code_for(@owner.mfa_secret))

    post session_path, params: {password: PASSWORD}
    (MfaController::MFA_ATTEMPT_LIMIT - 1).times do
      post verify_mfa_path, params: {code: "000000"}
      assert_response :unprocessable_content
    end

    post verify_mfa_path, params: {code: Totp.code_for(@owner.mfa_secret)}
    assert_redirected_to root_path
  end
end
