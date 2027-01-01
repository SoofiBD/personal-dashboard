module PersonalFinance
  class FinancialBackupRestorer
    TABLES = DataController::TABLES.freeze
    USER_OWNED_TABLES = (TABLES.keys - %i[budget_allocations goal_contributions debt_payments transaction_tags]).freeze
    RESTORE_ORDER = %i[
      accounts categories tags budget_templates exchange_rates budget_periods savings_goals
      purchase_plans debts recurring_rules transactions subscriptions budget_allocations
      goal_contributions debt_payments transaction_tags notifications
    ].freeze

    # A new installation already has its own categories, rates and so on; those rows are updated
    # and the ids in the backup are pointed at them.
    NATURAL_KEYS = {
      Category => %w[name], BudgetTemplate => %w[name], ExchangeRate => %w[base_currency quote_currency],
      BudgetPeriod => %w[starts_on], BudgetAllocation => %w[budget_period_id category_id], TransactionTag => %w[transaction_id tag_id]
    }.freeze

    class InvalidBackup < StandardError; end

    def initialize(user, payload)
      refuse(:malformed) unless payload.is_a?(Hash) && payload.key?("data")

      @user = user
      @payload = payload
      @data = payload["data"]
      @current_ids = {}
    end

    def call
      validate_payload!
      ActiveRecord::Base.transaction do
        RESTORE_ORDER.each { |table| restore_table(table) }
      end
    rescue ActiveModel::UnknownAttributeError, ArgumentError, ActiveRecord::NotNullViolation, ActiveRecord::InvalidForeignKey => error
      Rails.logger.warn(event: "backup_restore_failed", error_class: error.class.name)
      refuse(:malformed)
    end

    private

    def refuse(reason)
      raise InvalidBackup, I18n.t("backend.personal_finance.backup.#{reason}")
    end

    def validate_payload!
      refuse(:version) unless @payload["metadata"].is_a?(Hash) && [1, 2].include?(@payload.dig("metadata", "version"))
      refuse(:malformed) unless @data.is_a?(Hash)

      rows.each do |row|
        refuse(:malformed) unless row.is_a?(Hash)
        refuse(:malformed) if row["id"].blank?
      end
      source_user_rows = USER_OWNED_TABLES.flat_map { |table| table_rows(table) }
      refuse(:malformed) if source_user_rows.any? { |row| row["user_id"].blank? }

      source_user_ids = source_user_rows.filter_map { |row| row["user_id"] }.uniq
      refuse(:several_users) unless source_user_ids.one?
    end

    def restore_table(table)
      model = TABLES.fetch(table)
      if table == :categories
        restore_categories(model)
      elsif table == :debt_payments
        restore_debt_payments(model)
      else
        table_rows(table).each { |attributes| restore_record(model, attributes) }
      end
    end

    def restore_categories(model)
      pending = table_rows(:categories).dup
      until pending.empty?
        ready, pending = pending.partition { |attributes| attributes["parent_id"].blank? || model.exists?(user: @user, id: current_id(attributes["parent_id"])) }
        refuse(:broken_links) if ready.empty?

        ready.each { |attributes| restore_record(model, attributes) }
      end
    end

    def restore_record(model, attributes)
      attributes = with_current_ids(model, attributes)
      validate_dependent_ownership!(model, attributes)
      id = attributes.fetch("id")
      record = scoped_records(model).find_by(id: id) || matching_record(model, attributes) || model.new(id: id)
      @current_ids[id] = record.id
      record.assign_attributes(attributes.except("id", "user_id", "created_at", "updated_at"))
      record.user = @user if record.has_attribute?(:user_id)
      record.save!
    end

    def matching_record(model, attributes)
      return scoped_records(model).find_by("LOWER(name) = ?", attributes["name"].to_s.downcase) if model == Tag

      keys = NATURAL_KEYS[model]
      scoped_records(model).find_by(attributes.slice(*keys)) if keys
    end

    def with_current_ids(model, attributes)
      foreign_keys = model.reflect_on_all_associations(:belongs_to).map { |association| association.foreign_key.to_s }
      attributes.merge(attributes.slice(*foreign_keys).transform_values { |id| current_id(id) })
    end

    def current_id(id)
      @current_ids.fetch(id, id)
    end

    def restore_debt_payments(model)
      new_rows = []
      table_rows(:debt_payments).each do |attributes|
        validate_dependent_ownership!(model, attributes)
        existing = scoped_records(model).find_by(id: attributes.fetch("id"))
        if existing
          existing.assign_attributes(attributes.except("id", "user_id", "created_at", "updated_at"))
          existing.save!
        else
          new_rows << attributes.slice(*model.column_names)
        end
      end
      model.insert_all!(new_rows) unless new_rows.empty?
    end

    def rows
      RESTORE_ORDER.flat_map { |table| table_rows(table) }
    end

    def table_rows(table)
      value = @data[table.to_s] || @data[table]
      return [] if value.nil?

      refuse(:malformed) unless value.is_a?(Array)

      value
    end

    def validate_dependent_ownership!(model, attributes)
      model.reflect_on_all_associations(:belongs_to).each do |association|
        parent_model = association.klass
        next unless parent_model.column_names.include?("user_id")

        parent_id = attributes[association.foreign_key.to_s]
        next if parent_id.blank? && association.options[:optional]

        unless parent_id.present? && parent_model.exists?(id: parent_id, user_id: @user.id)
          refuse(:broken_links)
        end
      end
    end

    def scoped_records(model)
      case model.name
      when "PersonalFinance::BudgetAllocation"
        model.joins(:budget_period).where(finance_budget_periods: {user_id: @user.id})
      when "PersonalFinance::GoalContribution"
        model.joins(:savings_goal).where(finance_savings_goals: {user_id: @user.id})
      when "PersonalFinance::DebtPayment"
        model.joins(:debt).where(finance_debts: {user_id: @user.id})
      when "PersonalFinance::TransactionTag"
        model.joins(:financial_transaction).where(finance_transactions: {user_id: @user.id})
      else
        model.where(user: @user)
      end
    end
  end
end
