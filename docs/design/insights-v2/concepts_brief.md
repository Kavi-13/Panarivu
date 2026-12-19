# Insights v2: a clearer month, goals, viewpoints and a month plan

* **Author:** Kavi-13 (Kaviraj P R)
* **Date:** 2026-12-19
* **Stage:** EGM brainstorm, after one Goldfish round. Not approved. Nothing built.
* **Inputs:** `feature_concept.md`, `research/` (three Sonnet research reports), `goldfish/` (seven
  reviewer reports: zoom-out, design critic, comprehension, structural, inventive catalyst,
  implementation readiness, codebase details).

## Overview

Panarivu's Insights tab shows too many things at the same weight, and in December 2026 the owner
spent almost the whole salary (₹151 left on day 19) without the app making it obvious. This
brief proposes four things, in this order of value:

1. **A calmer Insights screen** that answers three questions, top to bottom: *Can I spend today?
   Where did this month's money go? Am I on track for my goals?*
2. **Goals** such as "Appa Amma 60th marriage: 8 g gold and ₹1,00,000 in 11 months", with many
   goals at once, each funded through its own investment category.
3. **A month plan without category budgets** (spend / keep, investments separate), with one
   question at month end about what happened to the money kept.
4. **Viewpoints** (the "four advisors"): four money philosophies that look at the same month,
   shown as one combined verdict plus a disagreement only when it matters.

Target user: salaried people in India who pay mostly by UPI, starting with the owner.

## Analysis

### What every reviewer agreed on

* **The concept added things and removed nothing.** The screen stays messy unless something is
  deleted (zoom-out, structural). The brief now sets a hard screen budget (see "Proposed screen").
* **Ship in slices, layout first.** The layout fix needs no new data and solves the owner's top
  complaint. Goals need a database change; the gold-rate fetch and viewpoints carry the most
  risk and the weakest evidence (zoom-out, structural, design critic).
* **Goals need real storage, designed once.** The settings table holds only `key → integer`
  (`lib/data/sqflite_repository.dart:36`), so goals, multiple targets, category links and gold
  prices need new tables, a schema move from v6 to v7, and backup changes. Today
  `BackupCodec.tables` is a fixed list and restore throws on a missing table
  (`lib/models/backup.dart:81, 135-140`). Done carelessly, either every old backup stops
  restoring or goals silently vanish on restore (design critic, implementation readiness, codebase
  details).
* **Reuse before building.** Safe-per-day, the auto limit, cash left, the money-flow card, the
  category card, insight counts, investment categories and the emergency-fund maths all exist
  already (codebase details, zoom-out).

### Contradictions found, and how to remove them

1. **More guidance vs. a quieter screen.** Viewpoints run silently. The main screen shows a
   disagreement *only when it would change what you do*; when all four agree it shows nothing
   extra ("4 of 4 agree" sits behind a tap). Most months the screen is quieter than today
   (inventive catalyst).
2. **Honest goal progress vs. no account balances.** The app records money put in, not what it
   is worth today. So progress shows facts: "₹X put in of ₹Y needed", and status compares your
   *pace of putting money in* with the pace the goal needs. Any assumed return is a separate,
   labelled band, never mixed into the status. For gold, an optional "grams bought" field on a
   goal entry gives real grams; without it, rupees convert at the latest rate (inventive
   catalyst, design critic, comprehension).
3. **An impossible goal vs. a calm, non-guilt app.** Never show an unreachable goal without the
   nearest reachable version next to it: the smallest single fix (move the date by N months, or
   6 g instead of 8 g, or ₹X less spending). Month end links to goals: "₹2,000 left. Put it in
   Appa Amma 60th?" (inventive catalyst).
4. **Original research vs. no AI at runtime and the SEBI line.** Research happens before
   release and ships as a dated table of assumptions and wording (rates, thresholds, horizons),
   reviewed yearly. The app stays deterministic; nothing names a fund or says buy or sell
   (inventive catalyst, structural).
5. **Offline privacy vs. a live gold rate.** The fetch sits behind a small interface, sends a plain
   request with no identifiers, keeps the last good rate, and never blocks goal maths. No free,
   licensed source exists; the owner's choice (Goodreturns) allows personal, non-commercial use
   only, so version 1 opens the page for the user and takes their entry (D1).

### Problems in the concept as written

* **"Safe to spend" means two different numbers in the code.** `safePerDay` is *limit left ÷ days*
  (`lib/models/month_summary.dart:131-134`); cash left is *income − spent − invested* (`:95`).
  On a bad month they differ a lot. The screen must pick one on purpose (decision D2).
* **The plan formula would duplicate the v1.9 auto limit.** One formula only: the plan *is* the
  auto limit (`MonthMoney.autoLimit`) with an editable "keep" amount (zoom-out, structural, codebase
  details).
* **"Advisors" implies licensed advice.** Use "viewpoints" on screen (comprehension).
* **Jargon on screen.** SIP, RD, ETF, 22K, making charges need one-line glosses, and none on the
  main screen (comprehension).
* **Expiring facts in code.** GST 3%, making charges, Tamil Nadu ~11% stamp duty and registration,
  return defaults: all go in one editable, dated assumptions list (design critic, structural).
* **Double counting.** One investment category linked to two goals counts twice. Rule needed
  (decision D4).
* **Month boundary undefined.** No background jobs exist, so the month-end question appears on the
  first app open in a new month, keyed to the previous month; if several months were skipped,
  ask only about the last one (implementation readiness).

### Ideal final result

One screen that tells you in one sentence what you can spend today, shows where the month went in
four numbers, shows each goal as "put in vs needed" with the nearest fix, and keeps every other
detail one tap away. Every number traces to your own entries or a dated assumption you can edit.

## Proposed screen (Insights → This month), the hard budget

| # | Block | Rule |
|---|---|---|
| 1 | One sentence: "About ₹X a day for N days" or a calm "The month ran past the plan by ₹X" | The only red on the screen, and only for a real cash shortfall |
| 2 | Four numbers: income, spent, invested, left | Existing money-flow card, trimmed |
| 3 | Where the money went | Existing category card, top 5 + "more" |
| 4 | Goal cards (one line each): "₹X of ₹Y put in · on pace / behind by ₹Z" | Tap for detail and fixes |
| 5 | One viewpoint line, only when they disagree in a way that changes the action | Four viewpoints behind a tap |
| 6 | "More (N)": remaining suggestions, Why?, 14 checks, score | Existing widgets, collapsed |

**Removed from the main screen:** the stack of 5 full cards, the duplicate cash-left card
(`lib/models/insights.dart`), the one-line summary card, the score card, the payday chip (moves to
Settings, where it already exists).

## Goals vs. Non-Goals

* **In-scope goals (version 1, across slices):**
  * Calmer Insights screen with the budget above.
  * Goals: emergency fund, gold in grams (22K jewellery or 24K coin, asked per goal), land/house,
    any custom amount. Many goals. More than one target per goal (grams and rupees). Funded by
    linked investment categories.
  * Goal maths on the phone: needed per month, progress as money put in, pace status, nearest fix,
    "goals need ₹X more than you have" as one line.
  * Month plan = auto limit with an editable keep amount; one month-end question with four
    answers.
  * Viewpoints as a regrouping of the existing 14 checks plus a few new Indian rules (festival
    fund, family support shown as a planned need).
  * One dated, editable assumptions list.
* **Out-of-scope non-goals (version 1):**
  * Bank sync, SMS reading, market values of investments.
  * Naming funds or products; buy/sell/switch advice; promised returns.
  * Glide paths, debt-insurance-goal waterfalls, education/retirement modelling.
  * Per-viewpoint scores.
  * Tamil/Hindi wording (later).

## Alternatives Weighed

* **Four advisor engines with their own rules and screens.** Rejected by reviewers: they mostly
  repeat checks A1–A14, add four test sets and four voices to a cluttered screen. Regrouping
  existing results with a "changes the action" rule gives the trade-off view at low cost.
* **Projected value as goal status.** Rejected: it rests on assumed returns the app can't check and
  reads as a promise. Pace of money put in is a fact.
* **A separate plan formula.** Rejected: it would disagree with the v1.9 auto limit.
* **Storing goals as JSON in settings.** Not possible: settings hold integers only.

## Key Decisions & Staging for Next Steps

**Staging (each slice ships on its own):**
1. S1: Calmer Insights screen (no database change).
2. S2: Goals, rupees only, with the v7 schema and backup changes.
3. S3: Gold and land targets with manual rate entry.
4. S4: Month plan keep amount + month-end question.
5. S5: Viewpoints.
6. S6: Automatic gold rate, only with written permission or a licensed feed (D1).

**Decisions made in round 2 (2026-12-19):**
* **D1. Gold rate.** The owner named Goodreturns, Coimbatore
  (`https://www.goodreturns.in/gold-rates/coimbatore.html`). Checked: the page is server-rendered
  (19 Dec 2026: 24K ₹12,748/g, 22K ₹11,685/g, 18K ₹9,560/g) and robots.txt allows it, **but**
  Greynium's terms of service allow content use "only for your own personal, non-commercial use"
  and forbid copying or exploiting it "without the prior written authorization of Greynium". An
  app that fetches it automatically for every user would break those terms. **Version 1:** a
  "Check today's rate" button opens that page in the browser, plus quick entry of the 22K/24K rate
  (stored with the date; nudge when older than 7 days). **Later:** automatic fetch only with
  written permission from Greynium or a licensed paid feed, behind a `GoldRateSource` interface.
* **D2. Headline number.** The lower of *limit left per day* and *cash left per day*, labelled
  with which one it is.
* **D3. The 60th goal** has two targets: ₹1,00,000 cash **plus** 8 g gold. At today's
  Coimbatore rate: 22K jewellery ≈ ₹93,480 gold + ~12% making charges (assumed, editable) + 3% GST
  ≈ ₹1,07,800; 24K coin ≈ ₹1,01,980 + 3% GST ≈ ₹1,05,000. Whole goal ≈ ₹2.05–2.08 lakh, about
  **₹18,900 a month for 11 months** at 0% return, before any gold price change (show ±15%).
  December's cash left after the SIP was ₹151, so the app must show the gap and the nearest fixes
  on day one.
* **D4. Shared money.** One investment category (for example "Marriage") may fund several goals
  or several targets. Rule proposed: when a category feeds more than one goal, each goal gets a
  share % the owner sets (default: in proportion to each goal's remaining rupee need); inside one
  goal with two targets, contributions fill the targets in proportion to their rupee needs. Grams
  bought (optional field) count directly toward a gram target.

* **D1 (final).** Manual entry now. The owner asked about web scraping; scraping is the copying
  Greynium's terms forbid, so it is out. Version 1: "Check today's rate" opens the Goodreturns
  Coimbatore page in the browser, the owner types the 22K/24K rate, the app stores it with the date.
* **D5. Viewpoints' names (Tamil-flavoured, English subtitle):** Kaaval (காவல், protect: safety
  first) · Valarchi (வளர்ச்சி, grow: pay yourself first) · Mathippu (மதிப்பு, value: spend on what
  matters; chosen over "Thevai", need, because the philosophy is about value) · Paarambariyam
  (பாரம்பரியம், tradition: gold, land, family, festivals).

**Decided already (carried forward):** Insights order (spend today → month flow → goals);
viewpoints as one verdict + dissent with all four behind a tap; investments separate from the
plan and the app suggests the numbers; goals of four types, many at once, multi-target; goal money
in its own investment category; gold type asked per goal.
