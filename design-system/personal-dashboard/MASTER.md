# Design system

The dashboard answers one question first: **how much can I still spend this month?** Its signature
element is the *month strip* on the overview (one column per day: spending, known payments ahead as outlined
columns, income as a marker on top, saffron on today). Everything else stays quiet.

## Tokens (`app/assets/stylesheets/application.css`)

| Role | Light | Dark | Variable |
|---|---|---|---|
| Page | `#EAF0F1` | `#0D232A` | `--bg` |
| Surface | `#FFFFFF` | `#143039` | `--surface` |
| Sunken / hover | `#F3F7F7` | `#1B3B45` | `--surface-2` |
| Ink | `#12303A` | `#E6F0F2` | `--ink` |
| Muted ink | `#4A6670` | `#9DB7BF` | `--muted` |
| Hairline | `#D3DEE0` | `#26474F` | `--line` |
| Control border (3:1) | `#7C959D` | `#5F7F89` | `--control` |
| Primary / on primary | `#0B5563` / `#FFFFFF` | `#7CC7D6` / `#0D232A` | `--primary`, `--on-primary` |
| Income text / mark | `#0B6A7F` / `#0A7FA0` | `#6CCBDF` / `#3AA6BE` | `--income`, `--income-mark` |
| Spending text / mark | `#B0354E` / `#C8463F` | `#F08A9E` / `#E2685A` | `--expense`, `--expense-mark` |
| Warning text | `#8A5A00` | `#F2C14E` | `--warning` |
| Today marker only | `#F2B705` | `#F2B705` | `--today` |

Income is petrol blue, not green: green/red fails the colour-blindness check. Never use colour alone; pair it
with a sign, an icon or a word.

Type: **Red Hat Display** (`--font-display`) for headings and large figures, **Red Hat Text** (`--font-text`)
for everything else. Amounts always get `.num` (tabular figures). Radii: `--r-control` 8px, `--r-panel` 14px.
Spacing: `--s1` 4, `--s2` 8, `--s3` 12, `--s4` 16, `--s5` 24, `--s6` 32, `--s7` 48.

## Hard rules

1. **No `style="..."` in any view or helper.** The CSP blocks it, so it silently does nothing. Use a class, or for
   dynamic values the helpers below (SVG attributes are not blocked).
2. Content is visible without JavaScript. No entrance animations. Motion only answers a user action, at most 200 ms.
3. Sentence case. No all-caps labels, no eyebrow line above headings, no emoji as icons, no gradients, no glow.
4. Every string goes through `t(...)` with keys in both `tr` and `en`. Turkish copy addresses the user as "sen".
5. One primary button per page. Buttons say what happens ("Kaydet", "İşlem ekle"). Same verb in the flash message.
6. Empty states say what to do next and offer the button. Errors say what is wrong and how to fix it.
7. Visible focus, 44px touch targets on mobile, no horizontal scroll at 375px. Tables become lists on mobile.
8. Both themes must work: use variables only, never raw hex in views or page CSS.

## Helpers (`app/helpers/application_helper.rb`)

- `color_dot(hex)`: category colour dot.
- `progress_bar(percent, label:, tone: nil, color: nil)`: `tone` is `:over` or `:warning`.
- `compact_number(value)`: "21,5 B", only next to the exact figure.
- `dashboard_currency(value)`, `account_currency(value, account)`, `finance_svg_icon(name, class:)`.

## Page skeleton

```erb
<header class="page-header">
  <div><h1>Title</h1><p class="page-subtitle">One useful sentence, or nothing.</p></div>
  <div class="page-actions"><%= link_to ..., class: "button button-primary" %></div>
</header>
<section class="panel">
  <div class="panel-header"><h2>Heading</h2><%= link_to ..., class: "text-link" %></div>
  ...
</section>
```

Section tabs (siblings of the current page) come from the layout; do not add your own.

## Shared classes

Layout `.stack` `.cluster` `.split` `.grid-2` `.grid-3` `.card-grid` · Surfaces `.panel` `.panel-header` `.panel-flush`
· Lists `.list` `.list-row` (`.list-main` `.list-title` `.list-meta` `.list-side`) · Table `.table-wrap` `.table` `.num-col`
· Buttons `.button` + `.button-primary|secondary|ghost|danger` `.button-sm` `.icon-button`
· Forms `.form-panel` `.form-grid` `.form-group` `.form-control` `.field-hint` `.form-errors` `.form-actions` `.filter-bar`
· Status `.badge-pill` + `.is-good|is-warning|is-bad` · Figures `.stat-row` `.stat` `.stat-label` `.stat-value` `.value-positive` `.value-negative`
· `.empty-state` `.flash` `.visually-hidden` `.text-link` `.text-muted`

Page-specific CSS lives in the file of the area that owns the page: `finance.css` (overview), `activity.css` (transactions,
recurring, subscriptions, debts, accounts, rates, categories, tags), `plan.css` (budgets, goals, purchases, reports, notifications),
`documents.css` (PDF, assistant, learning), `account.css` (sign-in, onboarding, profile, settings). JavaScript is split the same way. Shared CSS changes go through the lead session.
