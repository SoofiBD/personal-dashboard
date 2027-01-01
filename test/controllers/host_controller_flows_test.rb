require "test_helper"

class HostControllerFlowsTest < ActionDispatch::IntegrationTest
  PASSWORD = ENV.fetch("DASHBOARD_AUTH_PASSWORD")

  setup do
    @owner = User.dashboard_owner
    @owner.update!(password: PASSWORD, password_confirmation: PASSWORD, onboarded_at: Time.current)
  end

  test "profiles require authentication and persist valid preferences" do
    get profile_path
    assert_redirected_to new_session_path

    sign_in(@owner)
    patch profile_path, params: {user: {name: "Updated Owner", email: @owner.email, currency: "USD", time_zone: "Europe/Istanbul", locale: "en", theme_preference: "dark"}}

    assert_redirected_to profile_path
    assert_equal "USD", @owner.reload.currency
    assert_equal "en", @owner.locale
  end

  test "owners manage users while viewers are redirected" do
    sign_in(@owner)
    assert_difference("User.count", 1) do
      post users_path, params: {user: {name: "Editor", email: "editor-controller@example.test", currency: "TRY", time_zone: "Europe/Istanbul", locale: "tr", password: PASSWORD, password_confirmation: PASSWORD}}
    end
    assert_redirected_to users_path
    assert_equal "editor", User.find_by!(email: "editor-controller@example.test").role

    viewer = User.create!(name: "Viewer", email: "viewer-controller@example.test", role: "viewer", currency: "TRY", time_zone: "Europe/Istanbul", password: PASSWORD, password_confirmation: PASSWORD, onboarded_at: Time.current)
    delete session_path
    sign_in(viewer)
    get users_path
    assert_redirected_to finance_root_path
  end

  test "MFA setup validates codes and can be disabled" do
    sign_in(@owner)
    get mfa_path
    assert_response :success

    post verify_mfa_path, params: {code: "000000"}
    assert_response :unprocessable_content

    post verify_mfa_path, params: {code: Totp.code_for(@owner.reload.mfa_secret)}
    assert_redirected_to profile_path
    assert_predicate @owner.reload, :mfa_enabled?

    delete mfa_path
    assert_redirected_to profile_path
    assert_not_predicate @owner.reload, :mfa_enabled?
  end

  test "the MFA secret is not shown again once MFA is on" do
    sign_in(@owner)
    @owner.prepare_mfa!
    @owner.enable_mfa!(Totp.code_for(@owner.mfa_secret))

    get mfa_path
    assert_redirected_to profile_path
  end

  test "changing the password needs the current one, keeps this session and revokes the others" do
    sign_in(@owner)
    @owner.generate_recovery_code!
    other = open_session
    other.post session_path, params: {identifier: @owner.name, password: PASSWORD}

    patch profile_path, params: {user: {current_password: "wrong", password: "a-brand-new-password", password_confirmation: "a-brand-new-password"}}
    assert_response :unprocessable_content
    patch profile_path, params: {user: {current_password: PASSWORD, password: "", password_confirmation: ""}}
    assert_response :unprocessable_content
    patch profile_path, params: {user: {current_password: PASSWORD, password: "short", password_confirmation: "short"}}
    assert_response :unprocessable_content
    assert @owner.reload.authenticate(PASSWORD)

    patch profile_path, params: {user: {current_password: PASSWORD, password: "a-brand-new-password", password_confirmation: "a-brand-new-password"}}
    assert_redirected_to profile_path
    assert @owner.reload.authenticate("a-brand-new-password")
    assert_nil @owner.recovery_code_digest
    get profile_path
    assert_response :success
    other.get finance_root_path
    other.assert_redirected_to new_session_path
  end

  test "password changes are rate limited" do
    sign_in(@owner)
    ProfilesController::PASSWORD_ATTEMPT_LIMIT.times { patch profile_path, params: {user: {current_password: "wrong", password: "x", password_confirmation: "x"}} }
    patch profile_path, params: {user: {current_password: PASSWORD, password: "a-brand-new-password", password_confirmation: "a-brand-new-password"}}

    assert_response :too_many_requests
    assert @owner.reload.authenticate(PASSWORD)
  end

  test "an owner resetting a password signs that user out, and users need a password" do
    editor = User.create!(name: "Editor", email: "editor@example.test", role: "editor", currency: "TRY", time_zone: "Europe/Istanbul", password: PASSWORD, password_confirmation: PASSWORD, onboarded_at: Time.current)
    other = open_session
    other.post session_path, params: {identifier: editor.email, password: PASSWORD}
    sign_in(@owner)

    patch user_path(editor), params: {user: {name: "Editor", password: "a-brand-new-password", password_confirmation: "a-brand-new-password"}}
    assert_redirected_to users_path
    other.get finance_root_path
    other.assert_redirected_to new_session_path

    assert_no_difference("User.count") { post users_path, params: {user: {name: "No password", email: "none@example.test"}} }
    assert_response :unprocessable_content
  end

  test "viewers can change their theme" do
    viewer = User.create!(name: "Viewer", email: "viewer@example.test", role: "viewer", currency: "TRY", time_zone: "Europe/Istanbul", password: PASSWORD, password_confirmation: PASSWORD, onboarded_at: Time.current)
    sign_in(viewer)
    patch finance_theme_preference_path, params: {theme_preference: "dark"}, headers: {"Referer" => "http://www.example.com/profile/recovery_code"}

    assert_redirected_to finance_root_path
    assert_equal "dark", viewer.reload.theme_preference
  end

  private

  def sign_in(user)
    post session_path, params: {identifier: user.login_identifier, password: PASSWORD}
    assert_response :redirect
  end
end
