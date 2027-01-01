# frozen_string_literal: true

class User < ApplicationRecord
  has_secure_password validations: false
  encrypts :mfa_secret

  ROLES = %w[owner editor viewer].freeze
  LOCALES = %w[tr en].freeze

  # The profile form only looks upper case; rates and sums compare the stored code.
  normalizes :currency, with: ->(currency) { currency.strip.upcase }

  validates :name, presence: true, length: {maximum: 80}
  validates :currency, presence: true, length: {is: 3}
  validates :time_zone, presence: true
  validates :role, inclusion: {in: ROLES}
  validates :locale, inclusion: {in: LOCALES}
  validates :ai_model, length: {maximum: 200}, allow_blank: true
  validates :email, presence: true, format: {with: URI::MailTo::EMAIL_REGEXP}, unless: :owner?
  validates :email, uniqueness: {case_sensitive: false}, allow_blank: true
  validate :password_security_requirements
  before_save :clear_recovery_code_when_password_changes, if: :will_save_change_to_password_digest?

  has_many :financial_accounts, class_name: "PersonalFinance::Account", dependent: :destroy
  has_many :finance_categories, class_name: "PersonalFinance::Category", dependent: :destroy
  has_many :finance_transactions, class_name: "PersonalFinance::Transaction", dependent: :destroy
  has_many :finance_budget_periods, class_name: "PersonalFinance::BudgetPeriod", dependent: :destroy
  has_many :finance_budget_templates, class_name: "PersonalFinance::BudgetTemplate", dependent: :destroy
  has_many :finance_notifications, class_name: "PersonalFinance::Notification", dependent: :destroy
  has_many :finance_subscriptions, class_name: "PersonalFinance::Subscription", dependent: :destroy
  has_many :finance_debts, class_name: "PersonalFinance::Debt", dependent: :destroy
  has_many :finance_savings_goals, class_name: "PersonalFinance::SavingsGoal", dependent: :destroy
  has_many :finance_purchase_plans, class_name: "PersonalFinance::PurchasePlan", dependent: :destroy
  has_many :document_conversions, class_name: "PersonalFinance::DocumentConversion", dependent: :destroy
  has_many :learning_items, class_name: "Learning::Item", dependent: :destroy
  has_many :learning_attempts, class_name: "Learning::Attempt", dependent: :destroy
  has_many :ai_memories, dependent: :destroy
  has_many :ai_conversations, dependent: :destroy
  has_many :ai_actions, dependent: :destroy

  def onboarded?
    onboarded_at.present? || financial_accounts.exists? || finance_categories.exists? || finance_transactions.exists?
  end

  def self.dashboard_owner
    where(role: "owner").order(:created_at, :id).first_or_create! do |user|
      user.name = ENV.fetch("DASHBOARD_OWNER_NAME", "Personal Dashboard")
      user.currency = ENV.fetch("DASHBOARD_CURRENCY", "TRY")
      user.time_zone = ENV.fetch("DASHBOARD_TIME_ZONE", "Europe/Istanbul")
      user.email = ENV["DASHBOARD_OWNER_EMAIL"]
    end
  end

  def self.dashboard_owner_record
    where(role: "owner").order(:created_at, :id).first
  end

  def rotate_dashboard_password!(new_password)
    self.password = new_password
    self.password_confirmation = new_password
    self.authentication_version += 1
    save!
  end

  def owner?
    role == "owner"
  end

  def editor?
    role == "editor"
  end

  def can_manage_finances?
    owner? || editor?
  end

  def can_manage_workspace?
    owner? || editor?
  end

  def login_identifier
    email.presence || name
  end

  def mfa_pending_setup?
    mfa_secret.present? && !mfa_enabled?
  end

  def prepare_mfa!
    update!(mfa_secret: Totp.generate_secret, mfa_enabled: false, mfa_confirmed_at: nil)
  end

  def enable_mfa!(code)
    return false unless Totp.valid?(mfa_secret, code)

    update!(mfa_enabled: true, mfa_confirmed_at: Time.current)
  end

  def disable_mfa!
    update!(mfa_secret: nil, mfa_enabled: false, mfa_confirmed_at: nil)
  end

  def generate_password_reset_token!
    token = SecureRandom.urlsafe_base64(32)
    self.password_reset_digest = Digest::SHA256.hexdigest(token)
    self.password_reset_sent_at = Time.current
    save!
    token
  end

  def generate_recovery_code!
    code = SecureRandom.urlsafe_base64(32)
    update!(recovery_code_digest: Digest::SHA256.hexdigest(code))
    code
  end

  def clear_password_reset_token!
    update!(password_reset_digest: nil, password_reset_sent_at: nil)
  end

  def password_reset_token_expired?
    password_reset_sent_at.nil? || password_reset_sent_at < 2.hours.ago
  end

  private

  def clear_recovery_code_when_password_changes
    self.recovery_code_digest = nil
  end

  def password_security_requirements
    return if password.nil?

    errors.add(:password, :password_too_short) if password.length < 16
    errors.add(:password, :password_too_long) if password.bytesize > 72
    errors.add(:password_confirmation, :confirmation, attribute: self.class.human_attribute_name(:password)) unless password == password_confirmation
  end
end
