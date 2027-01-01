namespace :dashboard do
  desc "Load sample data for local development (login: DEMO_PASSWORD below)"
  task demo: :environment do
    abort "dashboard:demo only runs in development" unless Rails.env.development?
    abort "Users already exist; the demo only loads into an empty database" if User.exists?

    demo_password = "demo-dashboard-local"
    random = Random.new(42)
    today = Date.current
    pf = PersonalFinance

    ActiveRecord::Base.transaction do
      user = User.create!(name: "Demo", email: "demo@example.test", currency: "TRY", role: "owner",
        password: demo_password, password_confirmation: demo_password, onboarded_at: Time.current,
        daily_spending_limit: 2500, weekly_spending_limit: 9000)
      categories = pf::SeedDefaultCategories.call(user).index_by(&:name)
      categories["Market"] = user.finance_categories.create!(name: "Market", kind: "expense", color: "#10B981", parent: categories["Market & Yemek"])

      bank = user.financial_accounts.create!(name: "Vadesiz Hesap", kind: "bank", opening_balance: 42_000)
      card = user.financial_accounts.create!(name: "Kredi Kartı", kind: "card", opening_balance: -6_500)
      savings = user.financial_accounts.create!(name: "Birikim", kind: "savings", opening_balance: 85_000)
      dollars = user.financial_accounts.create!(name: "Dolar Hesabı", kind: "savings", opening_balance: 1_200, currency: "USD")
      pf::ExchangeRate.create!(user: user, base_currency: "USD", quote_currency: "TRY", rate: 43.5)
      work = pf::Tag.create!(user: user, name: "iş")

      add = lambda do |account, category, amount, date, note|
        next if date > today
        pf::Transaction.create!(user: user, account: account, category: categories.fetch(category),
          kind: categories.fetch(category).kind, amount: amount, occurred_on: date, note: note)
      end

      5.downto(0) do |ago|
        month = today.beginning_of_month.advance(months: -ago)
        add.call(bank, "Maaş", 68_000, month, "Maaş ödemesi")
        add.call(bank, "Serbest İş", random.rand(4_000..14_000), month + 11, "Danışmanlık faturası")&.tags&.push(work)
        add.call(bank, "Ev & Faturalar", 21_500, month, "Kira")
        add.call(bank, "Ev & Faturalar", random.rand(1_400..2_900), month + 8, "Elektrik ve doğalgaz")
        8.times { |i| add.call(card, "Market", random.rand(350..1_900), month + (i * 3), "Haftalık market") }
        6.times { |i| add.call(card, "Ulaşım", random.rand(90..620), month + (i * 4) + 1, "Ulaşım") }
        add.call(card, "Eğlence", random.rand(600..2_400), month + 13, "Konser ve sinema")
        add.call(card, "Alışveriş", random.rand(900..5_200), month + 17, "Giyim")
        add.call(card, "Sağlık", random.rand(300..1_800), month + 20, "Eczane")
        add.call(dollars, "Abonelikler", 24, month + 2, "Yazılım aboneliği (USD)")
        pf::TransferRecorder.call(user: user, source_account: bank, destination_account: savings, amount: 8_000, occurred_on: month, note: "Aylık birikim")

        budget = user.finance_budget_periods.create!(starts_on: month, ends_on: month.end_of_month, planned_income: 78_000)
        {"Ev & Faturalar" => 25_000, "Market & Yemek" => 9_000, "Ulaşım" => 1_500, "Eğlence" => 2_000, "Alışveriş" => 3_500, "Sağlık" => 1_500}.each do |name, amount|
          budget.allocations.create!(category: categories.fetch(name), planned_amount: amount)
        end
      end

      holiday = user.finance_savings_goals.create!(name: "Japonya gezisi", target_amount: 180_000, starting_amount: 40_000, monthly_contribution: 8_000, target_date: today + 14.months)
      holiday.contributions.create!(amount: 24_000, contributed_on: today - 20)
      laptop = user.finance_savings_goals.create!(name: "Yeni bilgisayar", target_amount: 75_000, starting_amount: 61_000, monthly_contribution: 3_500, target_date: today + 4.months)
      user.finance_purchase_plans.create!(name: "MacBook", price: 75_000, down_payment: 15_000, planned_on: today + 3.months, savings_goal: laptop)
      user.finance_debts.create!(name: "İhtiyaç kredisi", total_amount: 60_000, remaining_amount: 35_000, interest_rate: 3.2, monthly_payment: 5_000, remaining_installments: 7, next_payment_on: today + 9)
      user.finance_subscriptions.create!(name: "Müzik", amount: 99, renewal_on: today + 6, last_used_on: today - 1)
      user.finance_subscriptions.create!(name: "Spor salonu", amount: 1_450, renewal_on: today + 12, last_used_on: today - 75)
      pf::RecurringRule.create!(user: user, account: bank, category: categories.fetch("Ev & Faturalar"), kind: "expense", amount: 640,
        note: "İnternet", starts_on: today - 10, last_generated_on: today - 10, recurrence_interval: "monthly")
      user.finance_notifications.create!(kind: "demo_budget", title: "Ulaşım bütçesi aşıldı", body: "Bu ay ulaşım için ayırdığın 1.500 TRY geçildi.")
    end

    puts "Demo data loaded. Sign in as demo@example.test / #{demo_password}"
  end
end
