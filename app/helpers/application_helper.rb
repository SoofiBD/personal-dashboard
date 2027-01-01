module ApplicationHelper
  ICONS = {
    "overview" => '<path d="M4 20V10M10 20V4M16 20v-7M22 20H2"/>',
    "transactions" => '<path d="m3 16 4 4 4-4M7 20V4M21 8l-4-4-4 4M17 4v16"/>',
    "recurring" => '<path d="m17 2 4 4-4 4M3 11V9a3 3 0 0 1 3-3h15M7 22l-4-4 4-4M21 13v2a3 3 0 0 1-3 3H3"/>',
    "subscription" => '<rect x="3" y="4" width="18" height="17" rx="2"/><path d="M3 10h18M8 2v4M16 2v4M9 15l2 2 4-4"/>',
    "debt" => '<path d="M6 2h12v20l-3-2-3 2-3-2-3 2ZM9 7h6M9 11h6M9 15h3"/>',
    "accounts" => '<rect x="2" y="5" width="20" height="14" rx="2"/><path d="M2 10h20M6 15h4"/>',
    "exchange" => '<circle cx="12" cy="12" r="10"/><path d="M8 10h8l-2.5-2.5M16 14H8l2.5 2.5"/>',
    "categories" => '<path d="M12 2H2v10l9.3 9.3a2.4 2.4 0 0 0 3.4 0l6.6-6.6a2.4 2.4 0 0 0 0-3.4L12 2ZM7 7h.01"/>',
    "budget" => '<path d="M21.2 15.9A10 10 0 1 1 8 2.8M22 12A10 10 0 0 0 12 2v10z"/>',
    "target" => '<circle cx="12" cy="12" r="10"/><circle cx="12" cy="12" r="6"/><circle cx="12" cy="12" r="2"/>',
    "shopping" => '<path d="M6 2 3 6v14a2 2 0 0 0 2 2h14a2 2 0 0 0 2-2V6l-3-4ZM3 6h18M16 10a4 4 0 0 1-8 0"/>',
    "sparkles" => '<path d="m12 3-1.9 5.8a2 2 0 0 1-1.3 1.3L3 12l5.8 1.9a2 2 0 0 1 1.3 1.3L12 21l1.9-5.8a2 2 0 0 1 1.3-1.3L21 12l-5.8-1.9a2 2 0 0 1-1.3-1.3Z"/>',
    "document" => '<path d="M14 2H6a2 2 0 0 0-2 2v16a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2V8ZM14 2v6h6M8 13h8M8 17h8"/>',
    "notes" => '<path d="M2 4h6a4 4 0 0 1 4 4v13a3 3 0 0 0-3-3H2ZM22 4h-6a4 4 0 0 0-4 4v13a3 3 0 0 1 3-3h7Z"/>',
    "income" => '<path d="M17 7 7 17M17 17H7V7"/>',
    "expense" => '<path d="M7 17 17 7M7 7h10v10"/>',
    "transfer" => '<path d="M4 8h16l-4-4M20 16H4l4 4"/>',
    "plus" => '<path d="M12 5v14M5 12h14"/>',
    "close" => '<path d="M18 6 6 18M6 6l12 12"/>',
    "menu" => '<path d="M4 6h16M4 12h16M4 18h16"/>',
    "check" => '<path d="m4 12 5 5L20 6"/>',
    "alert" => '<path d="M12 9v4M12 17h.01M10.3 3.9 1.8 18a2 2 0 0 0 1.7 3h17a2 2 0 0 0 1.7-3L13.7 3.9a2 2 0 0 0-3.4 0Z"/>',
    "bell" => '<path d="M6 8a6 6 0 0 1 12 0c0 7 3 9 3 9H3s3-2 3-9M10.3 21a2 2 0 0 0 3.4 0"/>',
    "chevron" => '<path d="m6 9 6 6 6-6"/>',
    "edit" => '<path d="M17 3a2.8 2.8 0 1 1 4 4L7.5 20.5 2 22l1.5-5.5ZM15 5l4 4"/>',
    "trash" => '<path d="M3 6h18M19 6v14a2 2 0 0 1-2 2H7a2 2 0 0 1-2-2V6M8 6V4a2 2 0 0 1 2-2h4a2 2 0 0 1 2 2v2"/>',
    "upload" => '<path d="M21 15v4a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2v-4M17 8l-5-5-5 5M12 3v12"/>',
    "download" => '<path d="M21 15v4a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2v-4M7 10l5 5 5-5M12 15V3"/>',
    "logout" => '<path d="M9 21H5a2 2 0 0 1-2-2V5a2 2 0 0 1 2-2h4M16 17l5-5-5-5M21 12H9"/>',
    "settings" => '<path d="M12.22 2h-.44a2 2 0 0 0-2 2v.18a2 2 0 0 1-1 1.73l-.43.25a2 2 0 0 1-2 0l-.15-.08a2 2 0 0 0-2.73.73l-.22.38a2 2 0 0 0 .73 2.73l.15.1a2 2 0 0 1 1 1.72v.51a2 2 0 0 1-1 1.74l-.15.09a2 2 0 0 0-.73 2.73l.22.38a2 2 0 0 0 2.73.73l.15-.08a2 2 0 0 1 2 0l.43.25a2 2 0 0 1 1 1.73V20a2 2 0 0 0 2 2h.44a2 2 0 0 0 2-2v-.18a2 2 0 0 1 1-1.73l.43-.25a2 2 0 0 1 2 0l.15.08a2 2 0 0 0 2.73-.73l.22-.39a2 2 0 0 0-.73-2.73l-.15-.08a2 2 0 0 1-1-1.74v-.5a2 2 0 0 1 1-1.74l.15-.09a2 2 0 0 0 .73-2.73l-.22-.38a2 2 0 0 0-2.73-.73l-.15.08a2 2 0 0 1-2 0l-.43-.25a2 2 0 0 1-1-1.73V4a2 2 0 0 0-2-2z"/><circle cx="12" cy="12" r="3"/>',
    "shield" => '<path d="M12 22s8-4 8-10V5l-8-3-8 3v7c0 6 8 10 8 10z"/>',
    "merge" => '<path d="m8 6 4-4 4 4M12 2v10.3a4 4 0 0 1-1.2 2.9L4 22M20 22l-5-5"/>',
    "compress" => '<path d="M4 14h6v6M10 14l-7 7M20 10h-6V4M14 10l7-7"/>'
  }.freeze
  ICON_ALIASES = {
    "dashboard" => "overview", "activity" => "transactions", "repeat" => "recurring", "wallet" => "accounts",
    "tags" => "categories", "chart" => "overview", "savings_goals" => "target", "piggy" => "target",
    "purchase_plans" => "shopping", "file-text" => "document", "notebook" => "notes", "vault" => "accounts", "logo" => "accounts",
    "gear" => "settings", "security" => "shield", "arrow-up-right" => "expense", "arrow-down-right" => "income"
  }.freeze

  def finance_svg_icon(name, options = {})
    key = name.to_s
    shapes = ICONS[key] || ICONS[ICON_ALIASES[key]] || ICONS.fetch("overview")
    tag.svg(shapes.html_safe, viewBox: "0 0 24 24", fill: "none", stroke: "currentColor", "stroke-width": 2,
      "stroke-linecap": "round", "stroke-linejoin": "round", class: options[:class] || "icon", "aria-hidden": true)
  end

  # The CSP blocks style attributes, so dynamic colours and widths are SVG attributes.
  def color_dot(color)
    tag.svg(tag.circle(cx: 5, cy: 5, r: 5, fill: color.presence || "#7C959D"), viewBox: "0 0 10 10", class: "color-dot", "aria-hidden": true)
  end

  def progress_bar(percent, label:, tone: nil, color: nil)
    value = percent.to_f.clamp(0, 100).round
    tag.div(class: ["progress", ("is-#{tone}" if tone)], role: "progressbar", "aria-valuenow": value, "aria-valuemin": 0, "aria-valuemax": 100, "aria-label": label) do
      tag.svg(tag.rect(width: "#{value}%", height: "100%", rx: 4, fill: color), width: "100%", height: 8, "aria-hidden": true)
    end
  end

  def dashboard_currency(value)
    format_money(value, current_panel_user&.currency || "TRY")
  end

  def account_currency(value, account)
    format_money(value, account.currency)
  end

  def format_money(value, currency)
    english = I18n.locale == :en
    number_to_currency(value || 0, unit: currency, format: "%n %u", delimiter: english ? "," : ".", separator: english ? "." : ",")
  end

  # 2500.0 => 2500 and 41814.333 => 41814.33, for the value of a number field.
  def amount_input_value(value)
    return if value.blank?

    value = value.to_d.round(2)
    value.frac.zero? ? value.to_i : value
  end

  # 21500 => "21,5 B" (tr) or "21.5K" (en), for tight spaces next to the exact figure.
  def compact_number(value)
    return number_with_precision(value, precision: 0) if value.abs < 1000

    divisor, unit = (value.abs < 1_000_000) ? [1000, t("app.units.thousand")] : [1_000_000, t("app.units.million")]
    "#{number_with_precision(value / divisor.to_d, precision: 1, strip_insignificant_zeros: true, separator: (I18n.locale == :en) ? "." : ",")}#{unit}"
  end

  # Main navigation. Each section lists its pages; the layout shows them as tabs.
  def nav_sections
    month = Date.current.strftime("%Y-%m")
    [
      {key: :overview, icon: "overview", pages: [
        [:overview, finance_root_path, %w[personal_finance/dashboard]],
        [:spending_report, finance_spending_report_path, %w[personal_finance/spending_reports]],
        [:cash_flow_forecast, finance_cash_flow_forecast_path, %w[personal_finance/cash_flow_forecasts]],
        [:notifications, finance_notifications_path, %w[personal_finance/notifications]]
      ]},
      {key: :activity, icon: "transactions", pages: [
        [:transactions, finance_transactions_path, %w[personal_finance/transactions]],
        [:recurring_rules, finance_recurring_rules_path, %w[personal_finance/recurring_rules]],
        [:subscriptions, finance_subscriptions_path, %w[personal_finance/subscriptions]],
        [:debts, finance_debts_path, %w[personal_finance/debts]]
      ]},
      {key: :plan, icon: "budget", pages: [
        [:budget, finance_budget_path(month), %w[personal_finance/budgets]],
        [:yearly_budget, finance_year_budget_path(Date.current.year), %w[personal_finance/budgets#year]],
        [:budget_templates, finance_budget_templates_path, %w[personal_finance/budget_templates]],
        [:savings_goals, finance_savings_goals_path, %w[personal_finance/savings_goals]],
        [:purchase_plans, finance_purchase_plans_path, %w[personal_finance/purchase_plans]]
      ]},
      {key: :assets, icon: "accounts", pages: [
        [:accounts, finance_accounts_path, %w[personal_finance/accounts]],
        [:exchange_rates, finance_exchange_rates_path, %w[personal_finance/exchange_rates]],
        [:categories, finance_categories_path, %w[personal_finance/categories]],
        [:tags, finance_tags_path, %w[personal_finance/tags]]
      ]},
      {key: :documents, icon: "document", pages: [
        [:pdf_markdown, finance_document_conversions_path, %w[personal_finance/document_conversions]],
        [:pdf_tools, finance_pdf_tools_path, %w[personal_finance/pdf_tools]]
      ]},
      {key: :learning, icon: "notes", pages: [[:learning, learning_root_path, %w[learning/workspace]]]},
      {key: :assistant, icon: "sparkles", pages: [
        [:assistant, ai_assistant_path, %w[ai_chats]],
        [:assistant_settings, ai_settings_path, %w[ai_settings]]
      ]},
      {key: :settings, icon: "settings", pages: [
        [:profile, profile_path, %w[profiles mfa]],
        ([:users, users_path, %w[users]] if current_panel_user.owner?),
        [:data, finance_data_path, %w[personal_finance/data]]
      ].compact}
    ]
  end

  def current_nav_page?(matchers)
    (matchers.include?(controller_path) && !(controller_path == "personal_finance/budgets" && action_name == "year")) ||
      matchers.include?("#{controller_path}##{action_name}")
  end

  def current_nav_section
    nav_sections.find { |section| section[:pages].any? { |_, _, matchers| current_nav_page?(matchers) } }
  end

  def unread_notifications_count
    @unread_notifications_count ||= current_panel_user.finance_notifications.unread.count
  end

  def language_switcher
    tag.div(class: "segmented", role: "group", "aria-label": t("app.sidebar.language")) do
      safe_join([[:tr, "Türkçe"], [:en, "English"]].map { |locale, name|
        link_to(name, change_locale_path(locale), lang: locale, class: ("is-active" if I18n.locale == locale), "aria-current": ((I18n.locale == locale) ? "true" : nil))
      })
    end
  end

  def quick_add_categories
    categories = PersonalFinance::Category.where(user_id: current_panel_user.id, kind: "expense").order(:name).to_a
    recent_ids = PersonalFinance::Transaction.where(user_id: current_panel_user.id).where.not(category_id: nil)
      .order(occurred_on: :desc, created_at: :desc).limit(24).pluck(:category_id).uniq

    (categories.sort_by { |category| recent_ids.index(category.id) || recent_ids.length } + categories).uniq.first(8)
  end

  def quick_add_categories_for(kind)
    return quick_add_categories if kind == "expense"

    PersonalFinance::Category.where(user_id: current_panel_user.id, kind: kind).order(:name).limit(8)
  end

  def quick_add_accounts
    PersonalFinance::Account.where(user_id: current_panel_user.id, is_active: true).order(:name)
  end
end
