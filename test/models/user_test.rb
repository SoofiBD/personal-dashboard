require "test_helper"

class UserTest < ActiveSupport::TestCase
  test "legacy owner remains valid before password provisioning" do
    user = User.new(name: "Owner", currency: "TRY", time_zone: "Europe/Istanbul")

    assert user.valid?
    assert_not user.authenticate("unconfigured-password")
  end

  test "password provisioning requires a strong confirmed password" do
    user = User.new(name: "Owner", currency: "TRY", time_zone: "Europe/Istanbul")
    user.password = "short"
    user.password_confirmation = "different"

    assert_not user.valid?
    assert user.errors.of_kind?(:password, :password_too_short)
    assert user.errors.of_kind?(:password_confirmation, :confirmation)
  end

  test "provisioned owner authenticates only with the configured password" do
    password = "a-strong-dashboard-password"
    user = User.create!(
      name: "Owner",
      currency: "TRY",
      time_zone: "Europe/Istanbul",
      password: password,
      password_confirmation: password
    )

    assert user.authenticate(password)
    assert_not user.authenticate("incorrect-password")
  end

  test "stores the currency in upper case" do
    assert_equal "USD", User.new(currency: " usd ").currency
  end

  test "dashboard owner is the oldest owner whatever the ids are" do
    attributes = {currency: "TRY", time_zone: "Europe/Istanbul"}
    User.create!(attributes.merge(id: "00000000-0000-4000-8000-000000000001", name: "Editor", role: "editor", email: "first@example.test", created_at: 2.days.ago))
    expected = User.create!(attributes.merge(id: "ffffffff-ffff-4fff-8fff-ffffffffffff", name: "Owner", created_at: 1.day.ago))
    User.create!(attributes.merge(id: "00000000-0000-4000-8000-000000000002", name: "Later owner"))

    assert_equal expected, User.dashboard_owner
    assert_equal expected, User.dashboard_owner_record
  end

  test "password rotation increments the authentication version" do
    user = User.create!(name: "Owner", currency: "TRY", time_zone: "Europe/Istanbul")

    assert_difference -> { user.reload.authentication_version }, 1 do
      user.rotate_dashboard_password!("rotated-dashboard-password")
    end
    assert user.authenticate("rotated-dashboard-password")
  end

  test "roles separate finance write access" do
    owner = User.new(name: "Owner", currency: "TRY", time_zone: "Europe/Istanbul", role: "owner")
    editor = User.new(name: "Editor", email: "editor@example.test", currency: "TRY", time_zone: "Europe/Istanbul", role: "editor")
    viewer = User.new(name: "Viewer", email: "viewer@example.test", currency: "TRY", time_zone: "Europe/Istanbul", role: "viewer")

    assert owner.can_manage_finances?
    assert editor.can_manage_finances?
    assert_not viewer.can_manage_finances?
  end

  test "mfa secret requires a current TOTP code to enable" do
    user = User.create!(name: "Owner", currency: "TRY", time_zone: "Europe/Istanbul")
    user.prepare_mfa!

    assert_not user.enable_mfa!("000000")
    assert user.enable_mfa!(Totp.code_for(user.mfa_secret))
    user.reload
    assert Totp.valid?(user.mfa_secret, Totp.code_for(user.mfa_secret))
    assert user.mfa_enabled?
  end
end
