# Insights review: Panarivu 1.11.0 against analytics, visualization and Indian finance practice

Date: 2026-12-26. Research only, nothing built. Sources: two research agents, one reading
the code and one reading the web (findings checked against code where marked).

## Sources used as the yardstick

* **nimrodfisher/data-analytics-skills** (25 skills; used: data-storytelling, visualization-builder,
  recurring-report, time-series-analysis, metric-movement-explainer, dashboard-specification,
  semantic-model-builder, data-quality-audit, segmentation-analysis).
  https://github.com/nimrodfisher/data-analytics-skills
* **langchain-ai data-visualization skill** (page: https://www.getclaudeskills.com/skills/data-visualization-langchain-ai,
  source: https://github.com/langchain-ai/deepagents/blob/main/examples/nvidia_deep_agent/skills/data-visualization/SKILL.md).
  Mostly matplotlib plumbing; design rules are thinner than visualization-builder's.
* **Indian finance**: no agent skill covers household budgeting. Two tax skills
  (`ujjwalsittu/master-claude` indian-finance, `csiddhant796-blip` tax-regime-optimizer) plus a
  norms checklist from NISM, RBI, lender FOIR pages, World Gold Council coverage (links in §5).
  Web-summary level: verify any figure before it ships in the app.

Core ideas the skills agree on:
1. A **finding** says what happened; an **insight** says so what and now what, with a number.
2. **No KPI without a comparison** (last month, trailing average, same month last year, target).
3. **Say "within normal range"** unless a move is real (outside ±1.5σ of the last 4–8 periods).
4. **Chart titles state the finding**; one point per chart; bars from zero; ≤6 colours; never colour alone.
5. **Define every metric once** (sum/sum, what is included); flag data gaps before analysing.
6. **Seasonality**: compare festival months with the same months last year, not with last month.

## Scorecard (1 = weak, 5 = strong)

| # | Criterion | Score | Why (evidence) |
|---|---|---|---|
| 1 | Actionability | **3** | Headline "Safe to spend ₹X/day" and InsightCards with Why? + action are strong. Many plain rules restate a number with no ₹ next step. |
| 2 | Correctness & definitions | **2.5** | Mindset metrics are well defined (spec, basis-point rounding). But: savings rate counts investment as kept (see Bugs), wrong income-concentration title, two emergency-fund measures that can disagree. |
| 3 | Chart fitness | **3.5** | No pies, table view on every chart, dashed pace line, controlled palette. Titles are labels ("Where the money went") not findings; Trends category card ignores the 1/3/6-month chip. |
| 4 | Trend & comparison | **2** | Only fixed 6-month bars and period averages. No change vs last month on any tile, no same-month-last-year, no per-category trend. |
| 5 | Anomaly detection | **3** | A7 impulse days (median + 3·MAD) is good statistics; pace alerts. No category-level "this moved, driver X, share Y%". |
| 6 | Seasonality / India calendar | **1** | Nothing. Diwali or a wedding month reads as overspending. |
| 7 | Personal benchmarks | **4** | Savings rate, runway, FOIR 40/50%, 50/30/20, debt months, all with thresholds and sources. |
| 8 | India relevance | **3** | FOIR, grams for gold/silver, NISM citations, ₹ lakh format. No inflation, tax-regime, UPI small-spend, chit or gold-value insight. |
| 9 | Goal linkage | **2** | Goals live on their own screen; Insights never mentions them; no ahead/behind or projected finish date. |
| 10 | Explainability & confidence | **4** | Why?, principle, method, "your numbers", provisional labels, data minimums. |
| 11 | Data-quality signals | **2** | Logged/missed days are shown (good). Bank-mail "Unknown" entries and pending UPI payments flow silently into spend. |
| 12 | Prioritisation & accessibility | **4** | Max 5 cards, risk first, de-duplicated, text with every colour. |

**Overall ≈ 2.8 / 5.** Strong on *rules and explanations* (benchmarks, mindset, explainability).
Weak on *time* (comparisons, seasonality, trends) and on *trust in the base numbers* (definitions,
data quality). The app explains well but compares poorly.

## Bugs found (checked in code)

1. **Savings rate counts investment as "kept".** `keptRatio = (income − spent) / income`
   (`lib/controllers/view_models.dart:54`), also Budgets 50/30/20 (`budgets_view.dart:227`) and the
   kept-target win (`lib/models/insights.dart:266`). This is the exact "Kept 26% with ₹151 cash left"
   problem the spec's Part 4b was written to stop. Fix: show **Invested %** and **Cash left %** separately.
2. **Income-concentration title is wrong.** Title says "One income carries X%" but X is the
   *second* source's share (`insights.dart:74-81`). Fix: use the top source's share in the title.
3. **Two emergency-fund numbers.** Invest card = category named "Emergency fund" vs 6× total spend
   (`investment_summary.dart:50-52`); mindset A2 = liquid holdings vs Need spend. Fix: one measure
   (A2's, using liquidity class) everywhere.
4. **Untagged spend is invisible.** "Unknown" (bank mail) and pending UPI entries count as spent
   with no flag. Fix: "₹X of this month's spend is not yet tagged" line + tap to tag.

## Gaps and improvements, ranked by value ÷ effort

**P0: trust (small, do first)**
* Fix bugs 1–4 above.

**P1: comparison (the biggest missing piece)**
* **Change vs normal** on the 4 Trends tiles and each category row: "₹8,200 food, ₹1,900 above your
  3-month usual" or "within your usual range" (±1.5σ of last 4–8 months; partial month pro-rated).
* **Category card follows the period chip** and gets a 6-month mini trend per category.
* **"What moved" insight**: when spend is outside normal, name the top 1–2 categories and their share
  of the change (metric-movement-explainer).
* **Finding titles**: "Food took 31% of spend" instead of "Where the money went".

**P1: goals into Insights**
* Ahead/behind per goal ("₹4,000 behind pace"), projected finish date as a range, and one line:
  "Your goals need ₹18,900/month; your usual cash left is ₹12,000" (nearest fix: move date or amount).

**P2: India calendar and habits**
* **Festival / wedding aware comparison**: Oct–Nov compared with last Oct–Nov; a sinking-fund nudge
  6–8 weeks before Diwali or a marked family event.
* **UPI small-spend view**: count and total of small payments (e.g., under ₹200) per category per month.
* **SIP continuity**: flag a regular investment type missing this month.

**P3: valuations and awareness (needs dated, editable assumptions first)**
* **Gold/silver value** from a manual rate (design D1/S3) → gold share of holdings vs the common
  5–15% rule of thumb.
* **Idle cash vs inflation**: "₹X idle lost about ₹Y of buying power this year" (CPI with date + source).
* **Tax-regime-aware hint**: only "check if your regime allows 80C/80D (Section 123 from FY26-27)";
  never advise ELSS without the regime. Awareness, not advice.
* **Monthly digest** (alerts run only when entries change today).

**Don't do**
* Automatic gold-rate fetch (site terms forbid; D1 already decided manual).
* More cards: keep the 5-card cap; new insights must replace weaker ones.
* Tax or investment advice beyond awareness lines with sources.

## Indian norms checklist (for later slices; F = fact with source, R = rule of thumb)

| Norm | Type | Source |
|---|---|---|
| Emergency fund 3–6 months of expenses | R | https://www.nism.ac.in/investor-education/save-for-emergencies |
| CPI target 4% ±2% (to Mar 2031); FY27 projection 4.6% | F | https://www.businesstoday.in/latest/economy/story/rbi-mpc-meeting-2026-central-bank-sets-fy27-inflation-forecast-at-46-amidst-conflict-in-west-asia-524563-2026-04-08 |
| FOIR under 30–40% preferred, ~50% outer limit | R (lender practice) | https://bankofbaroda.in/banking-mantra/loans-borrowings/articles/what-is-foir-and-how-is-it-calculated |
| Term cover 10–15× annual income | R | https://www.policybazaar.com/term-insurance/articles/how-much-term-insurance-do-i-need/ |
| Gold 5–15% of holdings | R | https://www.business-standard.com/finance/personal-finance/protect-volatile-equity-market-gains-with-10-15-investment-in-gold-124021501361_1.html |
| New regime default; 80C/80D only in old regime; Income-tax Act 2025 from 1 Apr 2026 (80C → Sec 123) | F | https://www.incometaxindia.gov.in/documents/d/guest/press-release-income-tax-act-2025-comes-into-force-from-01-april-2026-pdf |
| Festive card spend +14.5% MoM (Oct 2024) | F | https://www.outlookbusiness.com/spotlight/pr-wire/over-70-of-credit-card-users-report-higher-festive-spending-in-2026-paisabazaar-survey |
| Chit funds: only registered ones have protection (Chit Funds Act 1982) | F | https://www.indiacode.nic.in/handle/123456789/1797 |
| 50/30/20 | R (US origin, no Indian regulator) | n/a |
