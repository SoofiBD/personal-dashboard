module PersonalFinance
  module ActivityHelper
    IMPORT_COLUMN_NAMES = {
      "date" => %w[date tarih], "amount" => %w[amount tutar miktar], "type" => %w[type tür tur], "category" => %w[category kategori],
      "note" => %w[note not açıklama aciklama description]
    }.freeze

    # [[label, path without that filter], ...] for the filters that are switched on.
    def transaction_filter_chips(filters, accounts:, categories:, tags:)
      active = filters.compact_blank
      single = lambda { |key, label| [label, finance_transactions_path(active.except(key))] if active.key?(key) && label }
      chips = [
        single.call(:q, "“#{active[:q]}”"),
        single.call(:kind, t("transactions.kinds").stringify_keys[active[:kind]]),
        single.call(:account_id, accounts.find { |account| account.id.to_s == active[:account_id] }&.name),
        single.call(:from, "#{t("transactions.filters.from")}: #{filter_date(active[:from])}"),
        single.call(:to, "#{t("transactions.filters.to")}: #{filter_date(active[:to])}"),
        single.call(:tag_id, tags.find { |tag| tag.id.to_s == active[:tag_id] }&.name)
      ].compact
      selected = Array(active[:category_id])
      chips + categories.select { |category| selected.include?(category.id.to_s) }.map { |category|
        [category.name, finance_transactions_path(active.merge(category_id: selected - [category.id.to_s]).compact_blank)]
      }
    end

    def day_heading(date)
      return t("transactions.today") if date == Date.current
      return t("transactions.yesterday") if date == Date.yesterday

      l(date, format: t("transactions.day_format#{"_with_year" if date.year != Date.current.year}"))
    end

    def filter_date(value)
      value && l(Date.iso8601(value))
    rescue Date::Error
      value
    end

    def days_until(date)
      days = (date - Date.current).to_i
      days.negative? ? t("activity.days_late", count: -days) : t("activity.days_until", count: days)
    end

    def sparkline(values, label:, **options)
      low, high = values.minmax
      points = values.each_with_index.map do |value, index|
        "#{(index * 100.0 / [values.size - 1, 1].max).round(1)},#{(high == low) ? 15 : (28 - (value - low) / (high - low) * 26).to_f.round(1)}"
      end
      tag.svg(tag.polyline(points: points.join(" ")), viewBox: "0 0 100 30", preserveAspectRatio: "none", role: "img", "aria-label": label, class: token_list("sparkline", options[:class]))
    end

    def import_column(import, headers, field)
      import.column_mapping.to_h[field] || headers.find { |header| IMPORT_COLUMN_NAMES.fetch(field).include?(header.to_s.strip.downcase) }
    end

    # Account choices that carry their currency, so that the amount field can show it.
    def account_options(accounts, selected)
      options_for_select(accounts.map { |account| ["#{account.name} (#{account.currency})", account.id, {data: {currency: account.currency}}] }, selected)
    end

    # Grouped by kind for use without JavaScript; activity.js keeps only the group of the chosen kind.
    def category_options(categories, selected, kinds: %w[expense income])
      grouped = categories.group_by(&:kind)
      safe_join(kinds.filter_map { |kind|
        next unless grouped[kind]
        tag.optgroup(options_for_select(grouped[kind].map { |category| [category.full_name, category.id] }, selected), label: t("transactions.kinds.#{kind}"), data: {kind: kind})
      })
    end
  end
end
