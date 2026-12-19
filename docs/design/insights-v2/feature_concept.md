# Feature concept: Insights v2, goals, four advisors, holistic month plan

* **Author:** Kavi-13 (Kaviraj P R)
* **Date:** 2026-12-19
* **Status:** concept for brainstorm review. Nothing is built yet.
* **App:** Panarivu, a Flutter Android money tracker at the root of this repository. Read
  `CLAUDE.md` (project rules) and `docs/money_mindset_algorithms.md` (the rules spec) first.

## The problem

1. **Insights looks messy.** The Insights tab (`lib/views/insights_view.dart`,
   `lib/views/insight_tabs.dart`) shows a stack of up to 5 long cards, each with a coloured tag
   (risk / watch / tip / win), a paragraph, a "Why?" expander and a button, plus a score card and
   charts. The same fact can appear three times (cash left in the income card, the one-line
   summary and a risk card). Time frames are mixed (this month, last 60 days, loans older than 30
   days). The owner cannot tell what to do first.
2. **The owner spent the whole salary without noticing.** Real month (December 2026, day 19 of
   31): income ₹29,850, spent ₹22,198 (74%), invested ₹7,500 (25%), cash left ₹151 (0.5%).
   Version 1.9 added a "Left" tile, an auto spending limit and spend alerts; this concept goes
   further.
3. **No goals.** The owner wants to save for real events, for example "Appa Amma 60th marriage":
   **8 grams of gold and ₹1,00,000 in 11 months**. There can be many goals at once.
4. **No plan when there are no category budgets.** The owner wants a holistic plan: for example
   income ₹30k, spend ₹28k, keep ₹2k; at month end the app asks what happened to the ₹2k.

## Decisions the owner already made (in chat, multiple choice)

* **Insights order:** top answers "Can I spend today?" (safe to spend per day), then this
  month's money flow (income, spent, invested, left, where it went), then goal progress.
* **Advisors:** four rule-based "advisors" look at the same month. The main screen shows one
  combined verdict plus the strongest disagreement; all four side by side are one tap away.
* **Holistic plan:** investments are separate from the plan (spend plan = income − investments
  − cash to keep), and the app suggests the numbers, which the owner can edit. Version 1.9
  already has an auto limit: income − max(investing, 20%) − 10% cash buffer (spec Part 4b, M2).
* **Goals in version 1:** emergency fund, gold in grams, land or house, any custom amount. One
  goal can have **more than one target** (grams and rupees together). Many goals at once.
* **Goal money:** money for a goal is logged into its **own investment category** (for example a
  short-term RD for the 60th), separate from the long-term SIP. The app already lets the user
  create several investment categories (`BudgetCategory` with `MasterType.investment` in
  `lib/models/categories.dart`).
* **Gold type:** for each gold goal the app asks "jewellery (22K) or coin/bar (24K)?" and
  calculates rupees accordingly (jewellery adds making charges and 3% GST).
* **Gold rate:** an **optional online fetch** of the daily gold rate (a Settings switch, off by
  default), with manual entry as the fallback and a "rate as of <date>" label.

## Hard constraints

* Offline-first. Today the app makes no network calls of its own (the APK does carry the
  INTERNET permission from a plugin). The gold-rate fetch would be the first network call and must
  send no user data.
* No AI at runtime. Every suggestion and every advisor is a deterministic rule over the user's
  own entries, documented in `docs/money_mindset_algorithms.md` before it is coded.
* MVC as in `CLAUDE.md`: models pure, data behind `BudgetRepository`, controllers are
  ChangeNotifiers, views never compute money. Amounts are integer paise.
* Not a SEBI-registered adviser: never name funds or stocks, never say buy / sell / switch,
  never promise returns. Wording pattern: "Your records show X; many people in this situation
  consider Y."
* The app records money moving (entries), not account balances or market values. Investment
  entries are contributions, not current worth.

## Research available (source material, read these)

* `docs/design/insights-v2/research/research-india.md`: Indian money practices, 2026 facts (SGB
  no new tranche since Feb 2024; digital gold unregulated per SEBI Nov 2025; tax; F&O losses),
  12 rules ranked by impact, the SEBI line.
* `docs/design/insights-v2/research/research-goals.md`: goal model, SIP maths, conservative
  return and inflation defaults, horizon rules, status rule, gold and land specifics, worked
  examples (₹1L in 11 months ≈ ₹8,860/month; 20 g gold in 3 years ≈ ₹8,780/month).
* `docs/design/insights-v2/research/research-personas-ux.md`: four personas (Guardian,
  Builder, Conscious Spender, Traditional Indian) with rules and blind spots, insights layout
  recommendation, month-end ritual (fresh-start effect, implementation intentions).

## Working hypothesis (what we think we will build)

1. **Insights v2 layout (one month).** Top: "About ₹X a day is safe for N days" (or a calm
   overspent line). Then a four-number month strip (income, spent, invested, left) and where the
   money went. Then goal progress cards. Then the advisors' verdict line with the strongest
   dissent. Everything else (remaining suggestions, Why?, 14 mindset checks, trends) behind taps
   with counts. Red only for a real cash shortfall.
2. **Goals.** A goal = name, date, one or more targets (rupees; grams of 22K or 24K gold; land
   price with Tamil Nadu ~11% stamp duty and registration), linked investment categories, and
   optional user-editable return/inflation. Shows: needed per month, progress from linked
   contributions, status (on track ≥ 95% of target projected, behind 75–95%, at risk < 75%), and
   "what would fix it" (extend the date, lower the target, cut spending, add income). When all
   goals together need more than the month's surplus, a "goals need ₹X more than you have"
   screen.
3. **Four advisors.** Guardian (safety first), Builder (pay yourself first), Conscious Spender
   (Ramit Sethi bands), Traditional Indian (gold, land, family, festivals). Each is a small rule
   set with a stated blind spot; no per-advisor score.
4. **Holistic month plan.** Suggested spend / keep numbers (investments separate), editable. At
   month end, one question: "You finished with ₹X left. What did you do with it?" (moved to
   savings / invested / spent / still in account). Under ~2% of income left, a neutral "the month
   ran past the plan" flow instead. The answer shapes next month's suggestion.
5. **Gold rate.** Manual price with date and a stale nudge; optional daily fetch.

## Open questions we know about

* Which public source can supply a daily Indian gold rate without a paid key, and what happens
  when it changes or fails?
* How does goal progress stay honest when the app only knows contributions, not market value?
* How do four advisors avoid adding clutter to a screen the owner already finds messy?
* What exactly replaces the current 5-card feed, and what is removed?
