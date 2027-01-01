/* Overview, budget, purchase and report pages: calculators and charts. */
(() => {
  const userCurrency = document.documentElement.dataset.currency || "TRY";
  const numberLocale = document.documentElement.lang === "en" ? "en-US" : "tr-TR";
  const formatCurrency = (value, digits = 2) => `${(Number(value) || 0).toLocaleString(numberLocale, { minimumFractionDigits: digits, maximumFractionDigits: digits })} ${userCurrency}`;

  // Chart.js draws on canvas, so CSS variables must be resolved to colours first.
  const token = (name) => {
    const probe = document.createElement("span");
    probe.style.color = `var(--${name})`;
    document.body.append(probe);
    const color = getComputedStyle(probe).color;
    probe.remove();
    return color;
  };

  const readJson = (id) => {
    try {
      const rows = JSON.parse(document.getElementById(id)?.textContent || "[]");
      return Array.isArray(rows) ? rows : [];
    } catch {
      return [];
    }
  };

  // Charts are redrawn when the theme changes because their colours are resolved once.
  const drawChart = (canvas, config) => {
    if (!canvas || typeof window.Chart === "undefined") return;
    const draw = () => {
      window.Chart.getChart(canvas)?.destroy();
      window.Chart.defaults.font.family = getComputedStyle(document.body).fontFamily;
      new window.Chart(canvas, config());
    };
    draw();
    window.matchMedia("(prefers-color-scheme: dark)").addEventListener("change", draw);
  };

  const tooltip = () => ({
    backgroundColor: token("ink"), titleColor: token("surface"), bodyColor: token("surface"), padding: 12, cornerRadius: 8, usePointStyle: true,
    callbacks: { label: (ctx) => ` ${ctx.dataset.label || ctx.label}: ${formatCurrency(ctx.parsed.y ?? ctx.parsed)}` },
  });

  const axisOptions = () => ({
    responsive: true,
    maintainAspectRatio: false,
    animation: false,
    interaction: { mode: "index", intersect: false },
    plugins: { legend: { position: "bottom", labels: { color: token("ink"), usePointStyle: true, boxWidth: 8, boxHeight: 8, padding: 16 } }, tooltip: tooltip() },
    scales: {
      x: { grid: { display: false }, border: { color: token("line") }, ticks: { color: token("muted") } },
      y: { grid: { color: token("line") }, border: { display: false }, ticks: { color: token("muted"), maxTicksLimit: 5, callback: (value) => Number(value).toLocaleString(numberLocale, { notation: "compact" }) } },
    },
  });

  // Running total of the limits against the planned income. The server renders the saved totals.
  const initBudgetCalculator = () => {
    const form = document.getElementById("budget-edit-form");
    const limits = Array.from(form?.querySelectorAll("[data-budget-limit]") || []);
    if (!limits.length) return;

    const income = form.querySelector("[name='planned_income']");
    const total = form.querySelector("[data-budget-total]");
    const free = form.querySelector("[data-budget-free]");
    const freeLabel = form.querySelector("[data-budget-free-label]");
    const update = () => {
      // Repeats BudgetAllocation.combine: subcategory limits are part of the parent's limit.
      const roots = {};
      limits.forEach((input) => {
        const root = (roots[input.dataset.root] ||= { parent: 0, children: 0 });
        root[input.dataset.child === "true" ? "children" : "parent"] += Number(input.value) || 0;
      });
      const planned = Object.values(roots).reduce((sum, { parent, children }) => sum + Math.max(parent, children), 0);
      const expected = Number(income.value) || 0;
      const left = expected ? expected - planned : 0;
      total.textContent = formatCurrency(planned);
      free.textContent = expected ? formatCurrency(Math.abs(left)) : "–";
      free.classList.toggle("value-negative", left < 0);
      freeLabel.textContent = left < 0 ? freeLabel.dataset.labelOver : freeLabel.dataset.labelFree;
    };
    form.addEventListener("input", update);

    const fill = form.querySelector("[data-fill-previous]");
    if (!fill) return;
    fill.hidden = false;
    fill.addEventListener("click", () => {
      // A parent's spending already contains its subcategories.
      limits.filter((input) => !input.value && input.dataset.previous && input.dataset.child !== "true").forEach((input) => { input.value = input.dataset.previous; });
      update();
    });
  };

  // Repeats PersonalFinance::PurchaseAssessment for edited amounts; change both together.
  const initPurchaseScenario = () => {
    const root = document.getElementById("purchase-assessment");
    if (!root) return;

    const [freeCash, availableCash, expenses, goalSaved] = ["monthlyFreeCash", "availableCash", "monthlyExpenses", "savingsGoalApplied"].map((key) => Number(root.dataset[key]) || 0);
    const texts = JSON.parse(root.dataset.texts);
    const fill = (text, values) => text.replace(/\{(\w+)\}/g, (_match, key) => values[key]);
    const rows = Array.from(root.querySelectorAll("[data-scenario]"));
    const input = (name) => root.querySelector(`[data-scenario-input="${name}"]`);

    const assess = (row, price, downPayment) => {
      const key = row.dataset.scenario;
      const goalMoney = key === "savings_goal" ? Math.min(goalSaved, price) : 0;
      const rest = price - goalMoney;
      const down = key === "cash" ? price : Math.min(downPayment, rest);
      const months = key === "savings_goal" ? 12 : Number(row.dataset.months);
      const monthly = months ? (rest - down) / months : 0;
      const buffer = availableCash - down - goalMoney - expenses;
      const free = freeCash - monthly;
      let status = "comfortable";
      if (free < 0 || buffer < 0) status = "defer";
      else if (monthly > 0 || goalMoney > 0) status = "plan";
      return { key, months, goalMoney, down, monthly, buffer, free, status };
    };

    const showRow = (row, result, recommended) => {
      const set = (name, value, signed) => {
        const cell = row.querySelector(`[data-field="${name}"]`);
        cell.textContent = formatCurrency(value);
        if (signed) cell.classList.toggle("value-negative", value < 0);
      };
      set("down_payment", result.down);
      set("monthly_cost", result.monthly);
      set("safety_buffer", result.buffer, true);
      set("monthly_free_cash_after", result.free, true);
      const goalNote = row.querySelector('[data-field="goal_money"]');
      if (goalNote) goalNote.textContent = fill(texts.uses_goal, { amount: formatCurrency(result.goalMoney) });
      const status = row.querySelector("[data-status]");
      status.textContent = texts.status[result.status];
      status.classList.toggle("is-good", result.status === "comfortable");
      status.classList.toggle("is-bad", result.status === "defer");
      row.classList.toggle("is-recommended", recommended);
      row.querySelector("[data-recommended]").hidden = !recommended;
    };

    const waitReason = (price) => {
      if (freeCash <= 0) return texts.reason.no_surplus;
      const months = Math.max(Math.ceil((price + expenses - availableCash) / freeCash), 1);
      return months === 1 ? texts.reason.wait_one : fill(texts.reason.wait_other, { count: months });
    };

    const update = () => {
      const price = Number(input("price").value) || 0;
      if (price <= 0) return;
      const results = rows.map((row) => assess(row, price, Number(input("down_payment").value) || 0));
      const best = ["cash", "savings_goal", "installment_3", "installment_6", "installment_12"]
        .map((key) => results.find((result) => result.key === key)).find((result) => result && result.status !== "defer");
      rows.forEach((row, index) => showRow(row, results[index], results[index] === best));

      const kind = best ? best.key.replace(/_\d+$/, "") : "defer";
      let reason = `${texts.reason.defer} ${waitReason(price)}`;
      if (best) reason = fill(best.monthly > 0 ? texts.reason.installment : texts.reason.cash, { monthly: formatCurrency(best.monthly), free: formatCurrency(best.free), buffer: formatCurrency(best.buffer) });
      root.querySelector("[data-verdict]").classList.toggle("is-defer", !best);
      root.querySelector("[data-verdict-title]").textContent = fill(texts.verdict[kind], { count: best?.months });
      root.querySelector("[data-verdict-reason]").textContent = reason;
    };
    root.querySelectorAll("[data-scenario-input]").forEach((field) => field.addEventListener("input", update));
  };

  // A linked transfer and its contribution must have the same amount.
  const initLinkedTransfer = () => {
    const select = document.querySelector("[data-linked-transfer]");
    select?.addEventListener("change", () => {
      const amount = select.selectedOptions[0].dataset.amount;
      if (amount) select.form.querySelector("[name$='[amount]']").value = Number(amount);
    });
  };

  const initCashFlowChart = () => {
    const canvas = document.getElementById("cashflow-chart");
    const rows = readJson("cashflow-chart-data");
    if (!canvas || !rows.length) return;

    drawChart(canvas, () => ({
      type: "bar",
      data: {
        labels: rows.map((row) => row.label),
        datasets: [
          { label: canvas.dataset.labelIncome, data: rows.map((row) => Number(row.income) || 0), backgroundColor: token("income-mark"), borderRadius: 4, maxBarThickness: 22 },
          { label: canvas.dataset.labelExpense, data: rows.map((row) => Number(row.expenses) || 0), backgroundColor: token("expense-mark"), borderRadius: 4, maxBarThickness: 22 },
        ],
      },
      options: axisOptions(),
    }));
  };

  const initCashFlowForecast = () => {
    const canvas = document.getElementById("cash-flow-forecast-chart");
    const rows = readJson("cash-flow-forecast-data");
    if (!canvas || !rows.length) return;

    const balances = [Number(canvas.dataset.startingBalance) || 0, ...rows.map((row) => Number(row.balance) || 0)];
    const lowest = balances.indexOf(Math.min(...balances.slice(1)), 1);
    drawChart(canvas, () => ({
      type: "line",
      data: {
        labels: [canvas.dataset.labelToday, ...rows.map((row) => row.label)],
        datasets: [{
          label: canvas.dataset.labelBalance, data: balances, borderColor: token("income-mark"), borderWidth: 2, pointHoverRadius: 7,
          // The lowest month is also named in the text and the table, so the marker is only a pointer.
          pointBackgroundColor: balances.map((_, index) => token(index === lowest ? "warning" : "income-mark")),
          pointRadius: balances.map((_, index) => (index === lowest ? 7 : 4)),
        }],
      },
      options: { ...axisOptions(), plugins: { legend: { display: false }, tooltip: tooltip() } },
    }));
  };

  const initMonthStrip = () => {
    const strip = document.querySelector("[data-month-strip]");
    const readout = strip?.querySelector("[data-day-readout]");
    if (!readout) return;
    const hint = readout.textContent;
    const show = (event) => { readout.textContent = event.target.closest("[data-day-summary]")?.dataset.daySummary || hint; };
    strip.addEventListener("pointerover", show);
    strip.addEventListener("focusin", show);
    strip.addEventListener("pointerleave", () => { readout.textContent = hint; });
  };

  const init = () => {
    initMonthStrip();
    initBudgetCalculator();
    initPurchaseScenario();
    initCashFlowChart();
    initLinkedTransfer();
    initCashFlowForecast();
  };
  if (document.readyState === "loading") document.addEventListener("DOMContentLoaded", init);
  else init();
})();
