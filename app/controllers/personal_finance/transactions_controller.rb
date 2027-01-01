require "csv"

module PersonalFinance
  class TransactionsController < ApplicationController
    before_action :set_transaction, only: %i[edit update destroy]
    before_action :set_transaction_import, only: %i[preview_import confirm_import]

    def index
      @filters = filter_params

      transactions = filtered_transactions.order(occurred_on: :desc, created_at: :desc)
      @accounts = owned(Account).order(:name)
      @categories = owned(Category).order(:name)
      @tags = owned(Tag).order(:name)
      @filters_active = @filters[:q].present? ||
        @filters[:kind].present? ||
        @filters[:account_id].present? ||
        @filters[:from].present? ||
        @filters[:to].present? ||
        @filters[:category_id].any? ||
        @filters[:tag_id].present?

      respond_to do |format|
        format.html do
          @pagy, @transactions = pagy(:offset, transactions, limit: 25)
          @day_totals = day_totals(transactions, @transactions.map(&:occurred_on).uniq)
          # Saving or deleting returns here. Sessions live in a cookie, so a very long search is not kept.
          session[:transactions_path] = request.fullpath if request.fullpath.bytesize <= 1000
        end
        format.csv do
          response.headers["Content-Disposition"] = %(attachment; filename="#{transactions_csv_filename(transactions)}")
          response.content_type = "text/csv; charset=utf-8"
          self.response_body = transactions_csv(transactions)
        end
      end
    end

    def new
      @transaction = owned(Transaction).new(occurred_on: Date.current, kind: "expense")
    end

    def category_suggestion
      render json: {category_id: CategorySuggester.call(current_panel_user, params[:note], kind: params[:kind])}
    end

    def import
      @transaction_import = owned(TransactionImport).new
      @accounts = owned(Account).where(is_active: true).order(:name)
    end

    def create_import
      upload = params[:csv_file]
      @transaction_import = owned(TransactionImport).new(financial_account_id: params[:financial_account_id])
      @accounts = owned(Account).where(is_active: true).order(:name)

      if upload.blank?
        @transaction_import.errors.add(:base, I18n.t("backend.personal_finance.csv_import.no_file"))
        return render :import, status: :unprocessable_entity
      end
      if upload.size > 2.megabytes
        @transaction_import.errors.add(:base, I18n.t("backend.personal_finance.csv_import.file_too_large"))
        return render :import, status: :unprocessable_entity
      end

      @transaction_import.source_csv = CsvTransactionImport.decode(upload.read)
      unless @transaction_import.save
        return render :import, status: :unprocessable_entity
      end

      @headers = csv_headers(@transaction_import.source_csv)
      if @headers.empty?
        @transaction_import.destroy!
        @transaction_import = owned(TransactionImport).new
        @transaction_import.errors.add(:base, I18n.t("backend.personal_finance.csv_import.no_header"))
        return render :import, status: :unprocessable_entity
      end
      render :map_import
    end

    def preview_import
      @headers = csv_headers(@transaction_import.source_csv)
      parser = CsvTransactionImport.new(@transaction_import, import_mapping_params)
      parser.preview
      if parser.errors.any?
        parser.errors.each { |error| @transaction_import.errors.add(:base, error) }
        return render :map_import, status: :unprocessable_entity
      end

      @transaction_import.update!(column_mapping: import_mapping_params, preview_rows: parser.rows)
      @preview_rows = parser.rows
      render :preview_import
    end

    def confirm_import
      return redirect_to finance_transactions_path, alert: I18n.t("backend.personal_finance.csv_import.already_completed") if @transaction_import.imported?

      CsvTransactionImport.new(@transaction_import).confirm!
      render :import_summary
    end

    def edit
    end

    def create
      return create_transfer if transaction_params[:kind] == "transfer"

      @transaction = owned(Transaction).new(transaction_params)
      @transaction.savings_goal_id = savings_goal_id
      create_transaction_and_rule
    end

    def update
      if @transaction.transfer_group_id.present?
        return redirect_to(finance_transactions_path, alert: I18n.t("backend.personal_finance.transfers.recreate"))
      end

      if transaction_params[:kind] == "transfer" && !@transaction.transfer?
        @transaction.errors.add(:base, I18n.t("backend.personal_finance.transfers.recreate"))
        return render :edit, status: :unprocessable_entity
      end

      @transaction.assign_attributes(transaction_params)
      @transaction.savings_goal_id = savings_goal_id
      save_or_render
    end

    def destroy
      group_id = @transaction.transfer_group_id
      ActiveRecord::Base.transaction do
        (group_id ? owned(Transaction).where(transfer_group_id: group_id) : [@transaction]).each(&:destroy!)
      end
      redirect_to transactions_list_path, notice: t("transactions.flash.deleted", default: "Transaction deleted.")
    end

    private

    def set_transaction
      @transaction = owned(Transaction).find(params[:id])
    end

    def transactions_list_path
      session[:transactions_path] || finance_transactions_path
    end

    # Income minus expenses per day for the whole filtered list, because a day can continue on the next page.
    def day_totals(transactions, dates)
      ids = transactions.unscope(:includes, :order).select(:id)
      totals = Transaction.where(id: ids, occurred_on: dates, kind: %w[income expense]).group(:occurred_on, :kind).converted_sum
      dates.index_with { |date| totals.fetch([date, "income"], 0) - totals.fetch([date, "expense"], 0) }
    end

    def set_transaction_import
      @transaction_import = owned(TransactionImport).find(params[:import_id])
    end

    def csv_headers(source)
      CsvTransactionImport.parse(source).headers.compact
    rescue CSV::MalformedCSVError
      []
    end

    def import_mapping_params
      params.require(:column_mapping).permit(:date, :amount, :type, :category, :note).to_h
    end

    def filter_params
      raw = params.permit(:q, :kind, :account_id, :from, :to, :tag_id, category_id: []).to_h.symbolize_keys
      raw[:category_id] = Array(raw[:category_id])
      raw
    end

    def parse_date(value)
      Date.strptime(value, "%Y-%m-%d")
    rescue ArgumentError, TypeError
      nil
    end

    def filtered_transactions
      scope = owned(Transaction).includes(:account, :category, :tags)
      scope = scope.search_notes(@filters[:q]) if @filters[:q].present?
      scope = scope.where(kind: @filters[:kind]) if @filters[:kind].present?
      scope = scope.where(financial_account_id: @filters[:account_id]) if @filters[:account_id].present?

      if @filters[:category_id].any?
        category_ids = owned(Category).where(id: @filters[:category_id]).flat_map(&:self_and_descendant_ids).uniq
        scope = scope.where(category_id: category_ids)
      end
      scope = scope.joins(:tags).where(finance_tags: {id: owned(Tag).where(id: @filters[:tag_id])}).distinct if @filters[:tag_id].present?

      from = parse_date(@filters[:from])
      to = parse_date(@filters[:to])
      if from && to
        scope.where(occurred_on: from..to)
      elsif from
        scope.where("finance_transactions.occurred_on >= ?", from)
      elsif to
        scope.where("finance_transactions.occurred_on <= ?", to)
      else
        scope
      end
    end

    def transactions_csv(transactions)
      Enumerator.new do |csv|
        csv << "\uFEFF"
        csv << CSV.generate_line(%w[date type amount category account tags note])
        transactions.reorder(nil).find_each(batch_size: 500) do |transaction|
          csv << CSV.generate_line([
            transaction.occurred_on.iso8601,
            transaction.kind,
            transaction.amount.to_s("F"),
            csv_safe(transaction.category&.name),
            csv_safe(transaction.account&.name),
            transaction.tags.sort_by(&:name).map(&:name).join(", "),
            csv_safe(transaction.note)
          ])
        end
      end
    end

    def transactions_csv_filename(transactions)
      first_date = transactions.minimum(:occurred_on)
      return "transactions_empty.csv" unless first_date

      "transactions_#{first_date.strftime("%Y-%m")}_#{transactions.maximum(:occurred_on).strftime("%Y-%m")}.csv"
    end

    def csv_safe(value)
      value = value.to_s
      value.match?(/\A[=+\-@]/) ? "'#{value}" : value
    end

    def transaction_params
      params.require(:transaction).permit(:financial_account_id, :category_id, :kind, :amount, :occurred_on, :note, :is_recurring)
    end

    def transfer_account_id
      params.dig(:transaction, :transfer_account_id)
    end

    def create_transfer
      raise TransferRecorder::Error, I18n.t("backend.personal_finance.transfers.no_destination") if transfer_account_id.blank?

      source = owned(Account).find(transaction_params[:financial_account_id])
      destination = owned(Account).find(transfer_account_id)
      ActiveRecord::Base.transaction do
        records = TransferRecorder.call(user: current_panel_user, source_account: source, destination_account: destination,
          amount: transaction_params[:amount], occurred_on: transaction_params[:occurred_on], note: transaction_params[:note])
        inbound = records.find(&:transfer_direction_inbound?)
        sync_tags(records.first)
        records.last.tags = records.first.tags
        goal = create_goal_contribution(inbound)
        SpendingNotificationGenerator.call(inbound, goal: goal)
      end
      redirect_to finance_transactions_path, notice: t("transactions.flash.saved", default: "Transaction saved.")
    rescue ActiveRecord::RecordInvalid, TransferRecorder::Error => error
      @transaction = owned(Transaction).new(transaction_params)
      @transaction.errors.add(:base, error.message)
      render :new, status: :unprocessable_entity
    end

    def recurrence_params
      params.require(:transaction).permit(:recurrence_interval, :recurrence_end_date, :recurrence_count)
    end

    def create_transaction_and_rule
      if @transaction.is_recurring?
        @transaction.assign_attributes(recurrence_params)
        ActiveRecord::Base.transaction do
          @transaction.save!
          rule = owned(RecurringRule).create!(rule_attributes_for(@transaction))
          @transaction.update!(recurring_rule: rule)
          sync_tags(@transaction)
          SpendingNotificationGenerator.call(@transaction)
        end
        redirect_to finance_transactions_path, notice: t("transactions.flash.saved", default: "Transaction saved.")
      else
        save_or_render
      end
    rescue ActiveRecord::RecordInvalid => error
      render_errors(error.record)
    end

    def render_errors(source)
      source.errors.each { |error| @transaction.errors.add(error.attribute, error.message) } unless source.equal?(@transaction)
      render((action_name == "update") ? :edit : :new, status: :unprocessable_entity)
    end

    def rule_attributes_for(transaction)
      recurrence = recurrence_params
      {
        financial_account_id: transaction.financial_account_id,
        category_id: transaction.category_id,
        kind: transaction.kind,
        amount: transaction.amount,
        note: transaction.note,
        starts_on: transaction.occurred_on,
        last_generated_on: transaction.occurred_on,
        recurrence_interval: recurrence[:recurrence_interval],
        recurrence_end_date: recurrence[:recurrence_end_date].presence,
        recurrence_count: recurrence[:recurrence_count].presence
      }
    end

    def save_or_render
      ActiveRecord::Base.transaction do
        @transaction.save!
        sync_tags(@transaction)
        goal = create_goal_contribution(@transaction) unless @transaction.goal_contribution
        SpendingNotificationGenerator.call(@transaction, goal: goal)
      end
      redirect_to((action_name == "update") ? transactions_list_path : finance_transactions_path, notice: t("transactions.flash.saved", default: "Transaction saved."))
    rescue ActiveRecord::RecordInvalid => error
      render_errors(error.record)
    end

    def sync_tags(transaction)
      names = tag_names.split(",").map { |name| name.strip.gsub(/\s+/, " ") }.reject(&:blank?).uniq.first(12)
      tags = names.map do |name|
        owned(Tag).where("LOWER(name) = ?", name.downcase).first || owned(Tag).create!(name: name)
      end
      transaction.tags = tags
    end

    def tag_names
      params.dig(:transaction, :tag_names).to_s
    end

    def create_goal_contribution(transaction)
      return if savings_goal_id.blank?

      goal = owned(SavingsGoal).find(savings_goal_id)
      goal.contributions.create!(linked_transaction: transaction, amount: transaction.amount_in_user_currency, contributed_on: transaction.occurred_on, note: transaction.note)
      goal
    end

    def savings_goal_id
      params.dig(:transaction, :savings_goal_id)
    end
  end
end
