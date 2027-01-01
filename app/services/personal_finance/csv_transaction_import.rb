require "csv"

module PersonalFinance
  class CsvTransactionImport
    MAX_ROWS = 10_000
    MAX_COLUMNS = 100
    MAX_AMOUNT = 99_999_999
    MAX_NOTE_LENGTH = 500
    SEPARATORS = [",", ";", "\t"].freeze
    DAY_FIRST = "%d/%m/%Y"
    MONTH_FIRST = "%m/%d/%Y"
    TYPE_ALIASES = {"income" => "income", "gelir" => "income", "expense" => "expense", "gider" => "expense", "transfer" => "transfer"}.freeze

    attr_reader :import, :errors, :rows

    # Turkish Excel saves CSV files as Windows-1254 unless UTF-8 is chosen.
    def self.decode(bytes)
      text = bytes.dup.force_encoding(Encoding::UTF_8)
      text = text.encode(Encoding::UTF_8, Encoding::Windows_1254, invalid: :replace, undef: :replace, replace: "") unless text.valid_encoding?
      text.delete("\0")
    end

    # It also separates columns with semicolons, because the comma is the decimal sign.
    def self.parse(source)
      source = source.delete_prefix("\uFEFF")
      header = source.each_line.first.to_s
      CSV.parse(source, headers: true, col_sep: SEPARATORS.max_by { |separator| header.count(separator) })
    end

    def initialize(import, mapping = import.column_mapping)
      @import = import
      @mapping = mapping.to_h.stringify_keys
      @errors = []
      @rows = []
    end

    def preview
      validate_mapping
      return self if errors.any?

      parsed = self.class.parse(import.source_csv)
      if parsed.headers.compact.length > MAX_COLUMNS
        errors << message("too_many_columns", count: MAX_COLUMNS)
        return self
      end
      if parsed.length > MAX_ROWS
        errors << message("too_many_rows", count: MAX_ROWS)
        return self
      end

      @date_formats = date_formats_for(parsed)
      @signed = @mapping["type"].blank? && parsed.any? { |csv_row| parse_amount(value_for(csv_row, "amount"))&.negative? }
      parsed.each_with_index { |csv_row, index| rows << parse_row(csv_row, index + 2) }
      failed, valid = rows.partition { |row| row["error"].present? }
      failed.each { |row| row["status"] = "error" }
      mark_duplicates(valid)
      self
    rescue CSV::MalformedCSVError => error
      errors << message("unreadable", error: error.message)
      self
    end

    def confirm!
      return import if import.imported?

      import.with_lock do
        return import if import.imported?

        confirm_rows!
      end
      import
    end

    private

    def confirm_rows!
      # Checked again because transactions may have been added or categories deleted since the preview.
      failed, valid = import.preview_rows.partition { |row| row["status"] == "error" }
      mark_duplicates(valid)
      category_ids = Category.where(user_id: import.user_id).ids.to_set
      insert_rows = valid.select { |row| row["status"] == "ready" }.map do |row|
        {
          user_id: import.user_id,
          financial_account_id: import.financial_account_id,
          category_id: (row["category_id"] if category_ids.include?(row["category_id"])),
          kind: row["kind"],
          amount: row["amount"],
          occurred_on: row["occurred_on"],
          note: row["note"].presence,
          created_at: Time.current,
          updated_at: Time.current
        }
      end
      Transaction.insert_all!(insert_rows) unless insert_rows.empty?

      import.update!(created_count: insert_rows.length, skipped_count: valid.length - insert_rows.length, error_count: failed.length, imported_at: Time.current)
    end

    def validate_mapping
      %w[date amount].each { |field| errors << message("unmapped_#{field}") if @mapping[field].blank? }
    end

    def parse_row(csv_row, line_number)
      occurred_on = parse_date(value_for(csv_row, "date"))
      amount = parse_amount(value_for(csv_row, "amount"))
      kind = parse_kind(value_for(csv_row, "type"))
      # Bank statements without a type column mark spending with a minus sign.
      if @signed && amount
        kind = amount.negative? ? "expense" : "income"
        amount = amount.abs
      end
      category = category_for(value_for(csv_row, "category"), kind)
      error = if occurred_on.nil?
        "invalid_date"
      elsif amount.nil? || amount <= 0 || amount > MAX_AMOUNT
        "invalid_amount"
      elsif kind.nil?
        "invalid_type"
      elsif kind == "transfer"
        "transfer" # one row names one account, so the other side would be missing
      elsif value_for(csv_row, "category").present? && category.nil?
        "unknown_category"
      end

      {
        "line" => line_number,
        "date" => occurred_on&.iso8601 || value_for(csv_row, "date"),
        "occurred_on" => occurred_on&.iso8601,
        "amount" => amount&.to_s("F"),
        "kind" => kind,
        "category" => category&.name || value_for(csv_row, "category"),
        "category_id" => category&.id,
        "note" => value_for(csv_row, "note").first(MAX_NOTE_LENGTH),
        "error" => error && message(error)
      }
    end

    def value_for(csv_row, field)
      header = @mapping[field]
      header.present? ? csv_row[header].to_s.strip : ""
    end

    # 08/07/2026 can be read both ways, so the whole file decides: day first unless month first fits more rows.
    def date_formats_for(parsed)
      values = parsed.map { |csv_row| value_for(csv_row, "date") }
      slashes = [DAY_FIRST, MONTH_FIRST].max_by { |format| values.count { |value| strict_date(value, format) } }
      ["%Y-%m-%d", "%d.%m.%Y", slashes]
    end

    def parse_date(value)
      @date_formats.each do |format|
        date = strict_date(value, format)
        return date if date
      end
      nil
    end

    def strict_date(value, format)
      date = Date.strptime(value.split.first.to_s, format) # banks often add the time
      (date.year < 100) ? date.next_year(2000) : date
    rescue ArgumentError
      nil
    end

    def parse_amount(value)
      normalized = value.gsub(/[^0-9,.-]/, "")
      if normalized.match?(/\A-?[1-9]\d{0,2}(?:\.\d{3})+\z|\A-?[1-9]\d{0,2}(?:,\d{3})+\z/)
        normalized = normalized.delete(",.") # 1.234 is a thousand, money has no third decimal
      elsif normalized.include?(",") && normalized.include?(".")
        normalized = (normalized.rindex(",") > normalized.rindex(".")) ? normalized.delete(".").sub(",", ".") : normalized.delete(",")
      elsif normalized.include?(",")
        normalized = normalized.sub(",", ".")
      end
      BigDecimal(normalized).round(2)
    rescue ArgumentError
      nil
    end

    def parse_kind(value)
      TYPE_ALIASES[normalized_name(value).presence || "expense"]
    end

    def category_for(name, kind)
      return if name.blank? || kind.nil?
      categories_by_key[[kind, normalized_name(name)]]
    end

    def categories_by_key
      @categories_by_key ||= Category.where(user: import.user).to_a.index_by do |category|
        [category.kind, normalized_name(category.name)]
      end
    end

    # "GİDER".downcase keeps the dot of İ as a separate character.
    def normalized_name(value)
      value.to_s.downcase.delete("\u0307")
    end

    # Each recorded transaction cancels one equal row, so two equal purchases in a new file are both kept.
    def mark_duplicates(candidates)
      recorded = recorded_keys(candidates)
      candidates.each do |row|
        key = duplicate_key(row)
        duplicate = recorded.fetch(key, 0).positive?
        recorded[key] -= 1 if duplicate
        row["status"] = duplicate ? "duplicate" : "ready"
      end
    end

    def duplicate_key(row)
      [row["occurred_on"], row["kind"], row["amount"], row["note"].to_s].join("|")
    end

    def recorded_keys(candidates)
      dates = candidates.map { |row| Date.iso8601(row["occurred_on"]) }
      return {} if dates.empty?

      Transaction.where(user_id: import.user_id, financial_account_id: import.financial_account_id, occurred_on: dates.min..dates.max)
        .pluck(:occurred_on, :kind, :amount, :note)
        .map { |date, kind, amount, note| [date.iso8601, kind, amount.to_s("F"), note.to_s].join("|") }
        .tally
    end

    def message(key, **options)
      I18n.t("backend.personal_finance.csv_import.#{key}", locale: import.user.locale, **options)
    end
  end
end
