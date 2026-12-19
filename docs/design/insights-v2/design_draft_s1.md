# Insights v2, slice S1: a calmer "This month" screen

*   **Author:** Kavi-13 (Kaviraj P R)
*   **Status:** Approved by owner; Goldfish-reviewed 2026-12-19 (see "Review Resolutions", which supersede earlier text where they differ)
*   **Date:** 2026-12-19
*   **Predecessor:** [`concepts_brief.md`](./concepts_brief.md) (decisions D1–D5)

--------------------------------------------------------------------------------

## Overview

S1 rebuilds only the **Insights → This month** tab of Panarivu so that it answers two questions
in a few seconds: *How much can I spend each day for the rest of the month?* and *Where did this
month's money go?* Everything else the tab shows today moves behind one "More" row with a count.

S1 adds no tables, no settings and no new money rules except one: choosing the headline number
(the lower of two existing numbers, D2). Goals (S2–S3), the month plan question (S4), the four
viewpoints (S5) and the gold rate (S3, manual) come in later slices and get a reserved place on
the screen, not code.

## The Problem

The current tab (`lib/views/insights_view.dart`, `_ThisMonthTab`) stacks, top to bottom: a
money-flow card, a category card, a "5 things" summary card, up to five full insight cards (each
with a coloured tag, a paragraph, a "Why?" expander and a button), a score card, a "See all 14
checks" link and a payday chip. On the owner's December data that is about 10 blocks of equal
visual weight. The same fact appears more than once: cash left is in the money-flow card, in the
one-line summary and in a risk card. The owner's words: "the things in insights looks messy".

Two numbers in the code are both called "safe to spend" in conversation but mean different
things:

*   **Limit left per day** = (month limit − spent) ÷ days after today
    (`MonthSummary.safePerDay`, `lib/models/month_summary.dart`). It uses the category budgets, or
    the v1.9 auto limit when no budgets are set.
*   **Cash left per day** = (income − spent − invested) ÷ days after today
    (`leftPerDay` in `lib/controllers/view_models.dart`).

In December (day 19 of 31) the owner had ₹151 of cash left while the auto limit could still
show room, because the auto limit is built from expected income. A headline that picks one of
them blindly can tell the owner they have money they don't have.

**Proposed solution:** one headline sentence using the lower of the two numbers and saying which
one it is; one compact row of four numbers; the existing category breakdown trimmed to the top
five; and one "More (N)" row that holds the suggestions, the 14 checks and the score. Red is used
only when cash left cannot cover the remaining days.

## Goals

*   **G1. One answer at the top.** The first line of the tab reads "About ₹X a day for N days"
    with a short label of where X comes from ("from your cash left" or "from your limit"). When the
    lower number is zero, it says by how much the limit or income was passed, in calm wording,
    plus one short line with the cash left (for example "Spending has passed your auto limit by
    ₹2,833 · ₹151 cash left for 12 days").
*   **G2. Every fact once.** Cash left, spent, invested and income each appear exactly once on the
    tab's first screen. The duplicate cash-left suggestion card is not shown on this tab.
*   **G3. A hard screen budget.** Before the "More" row, the tab shows at most four blocks:
    headline, four-number row, where the money went (top five categories), and one reserved slot
    for goals (empty until S2, hidden while empty).
*   **G4. Nothing is lost.** Every suggestion, "Why?" explanation, action button, the 14 checks and
    the score stay reachable in one tap from "More (N)", where N is the number of suggestions.
*   **G5. Red means a real shortfall.** Red appears on the tab only when cash left is less than zero
    or less than 5% of planned income (the v1.9 M3 risk threshold). Watch-level states use amber;
    everything else uses neutral colours.
*   **G6. No regressions.** All existing tests still pass after updating the ones that assert the
    old layout; Home, Trends and Mindset tabs are unchanged in behaviour.

## Non-Goals

*   No database, backup or schema change (stays at version 6).
*   No new insight rules and no change to the ranking in `MindsetInsights.feed`, except that the
    This month tab stops rendering the full cards inline.
*   No goals, month plan question, viewpoints or gold rate (later slices).
*   No change to the Home screen's hero card in S1 (see Open Questions).
*   No change to the Trends or Mindset tabs.
*   No Tamil or Hindi copy in S1.

## Open Questions

*   **Q1. Should Home use the same headline rule?** Home's "Safe to spend" card uses limit left
    per day only. If Insights shows the lower of the two and Home shows limit left, the two screens
    can disagree on the same day. Options: change Home in S1 too, or leave Home and accept the
    difference until S1 ships and is tried.
*   **Q2. What does the headline say when there is no limit and no income?** For example on the 1st
    before salary is logged. Proposal: hide the headline and show "Add this month's income to see
    what you can spend".
*   **Q3. Where does the payday chip go?** It already exists in Settings. Proposal: remove it from
    this tab.

## Critical User Journeys (CUJs)

### CUJ 1: A tight month (the owner's December)

*   **Given**: income ₹29,850, spent ₹22,198.57, invested ₹7,500 (cash left ₹151.43), day 19 of 31, no category budgets,
    auto limit on.
*   **When**: the owner opens Insights → This month.
*   **Then**: the auto limit is ₹19,365 and spending is ₹22,198, so limit left is ₹0 and the lower
    of the two numbers is ₹0. The first line reads "Spending has passed your auto limit by ₹2,833"
    and a second short line "About ₹12 a day of cash for 12 days", in red (cash left is under 5% of income).
    The next row shows Income ₹29,850 · Spent ₹22,198.57 · Invested ₹7,500 · Left ₹151.43; then the top
    five categories; then "More (5)". No card repeats the ₹151.

### CUJ 2: A comfortable month

*   **Given**: income ₹43,350, spent ₹20,390, invested ₹8,500, budgets of ₹24,500, day 24 of 30.
*   **When**: the owner opens the tab.
*   **Then**: limit left per day (₹4,110 ÷ 6 = ₹685) is lower than cash left per day
    (₹14,460 ÷ 6 = ₹2,410), so the first line reads "About ₹685 a day for 6 days · from your
    limit", in neutral colour.

### CUJ 3: Looking for a suggestion's reason

*   **Given**: the feed has five suggestions.
*   **When**: the owner taps "More (5)".
*   **Then**: a "This month in detail" page opens with the five suggestions as full cards (tag,
    text, "Why?", action button), then the score and "See all 14 checks"; back returns to the tab
    at the same scroll position.

### CUJ 4: A past month

*   **Given**: the owner moves to November with the month arrows.
*   **When**: the tab shows November.
*   **Then**: there is no "per day" headline (the month is over); the first line reads "₹X was
    left in cash at month end" or "Spending and investing ran past income by ₹X", then the four
    numbers and categories.

## Technical Plan (Architecture)

### Data flow

```
 SQLite entries ─► AppController._derive() ─► MonthSummary (existing)
                                              │  limitTotal, budgetLeft, daysLeft,
                                              │  income, spent, invested, left, plannedIncome
                                              ▼
                               MonthHeadline.of(summary)   ◄── NEW pure model (lib/models/)
                                              │  kind, amount, source, tone, cashLine
                                              ▼
                        view_models.dart: app.headline      (getter, no maths in views)
                                              ▼
   Insights → This month:  [Headline] [Four numbers] [Top 5 categories] [Goals slot*] [More (N)]
                                                                   * hidden until S2
   More (N) ─► "This month in detail" page: full suggestion cards (app.insights minus
              cash_left: tag, title, body, Why?, action) · score card · "See all 14 checks"
```

### The headline rule (new spec section M7, written before the code)

A pure function of the existing `MonthSummary`. Amounts in paise; "per day" uses
`daysLeft` (days after today, at least 1), as `safePerDay` already does.

1.  **Current month.**
    *   `limitPerDay` = `max(budgetLeft, 0) ÷ daysLeft` when a limit exists (budgets or auto limit),
        else none.
    *   `cashPerDay` = `max(left, 0) ÷ daysLeft` when income is logged, else none.
    *   If both are none: no headline; the tab shows "Add this month's income to see what you can
        spend" (Q2).
    *   Otherwise take the **lower** of the two (on a tie, cash, because it is real money) and record
        its source.
    *   If the chosen value is above zero: "About ₹X a day for N days · from your cash left" (or
        "from your limit").
    *   If it is zero and the source is the limit: "Spending has passed your auto limit (or budget)
        by ₹(spent − limit)", plus the cash line "₹left cash left for N days" when income is logged.
    *   If it is zero and the source is cash: "Spending and investing passed income by ₹(−left)" (or
        "No cash left from this month's income" when left is exactly zero).
2.  **Past month.** No per-day figure. "₹left was left in cash at month end", or "Spending and
    investing ran past income by ₹(−left)".
3.  **Tone** (reuses the v1.9 M3 thresholds; no new numbers):
    *   **Risk (red):** income logged and cash left < 5% of planned income (zero or negative included).
    *   **Watch (amber):** cash left < 10% of planned income, or the chosen value is zero because the
        limit was passed.
    *   **Neutral:** everything else.

### Screen changes (Insights → This month only)

| Block | Built from | Change |
|---|---|---|
| Headline | `MonthHeadline` via `app.headline` | New widget |
| Four numbers | `MonthSummary` income, spent, invested, left | Replaces `_IncomeSplitCard`; the split bar stays as a thin strip under the numbers |
| Where the money went | `CategoryCard` (existing, `insight_tabs.dart`) | Shows the top 5; "Show all N" expands in place |
| Goals slot | nothing in S1 | Reserved position, not rendered |
| More (N) | `app.insights` minus `cash_left`, `MindsetScoreCard(compact)`, link to Mindset tab | One row; opens the "This month in detail" page (T1) |

**Removed from this tab:** the "N things for {month}" summary card with `monthInOneLine`, the five
inline insight cards, and the payday chip (Q3; Payday stays in Settings).

**Unchanged:** `MindsetInsights.feed` ranking and its cap of 5, the Trends and Mindset tabs, Home
(pending Q1), all models other than the new `MonthHeadline`, storage and backups.

### Decision T1 (decided: separate screen)

"More (N)" opens a new page, **"This month in detail"**, pushed with the normal back
navigation. It shows the suggestions as full cards in their current design (tag, title, body,
"Why?", action button), then the compact score card, then "See all 14 checks" (switches to the
Mindset tab). The This month tab itself never grows. Rejected by author: expand in place (the tab
gets long, which is the clutter S1 removes) and bottom sheet (long sheets are awkward on small
phones).

### Failure cases

*   No entries at all: headline hidden, four numbers show ₹0, categories show the existing empty
    note, More shows "Add a few days of entries to see suggestions" (existing text).
*   Very long category or suggestion titles: one line with ellipsis, full text on tap.
*   Dark mode: tones use the existing `InsightLevel.color` palette getters (theme-safe per
    `CLAUDE.md`).

## Alternatives Considered

*   **Headline from the limit only** (what Home shows today). Rejected by author (D2): on a month
    like December the auto limit, built from expected income, can show room while cash left is
    ₹151, so the headline would point to money the owner doesn't have.
*   **Headline from cash left only.** Rejected by author (D2): it ignores the owner's budgets and
    the 10% cash buffer in the auto limit, so on a normal month it overstates what is safe.
*   **Keep the five suggestion cards inline, just shorter.** Rejected: five equal-weight items with
    tags and buttons still compete for attention; the screen budget (G3) is the fix, not smaller
    cards.
*   **Drop the suggestions from Insights entirely.** Rejected: the suggestions and their "Why?"
    explanations carry the research-backed rules (spec A1–A14, M3–M5); they move one tap away
    (G4) instead of disappearing.
*   **"More (N)" expanded in place.** Rejected by author (T1): the tab gets long when opened, which
    is the clutter S1 removes.
*   **"More (N)" as a bottom sheet.** Rejected by author (T1): long scrolling sheets are awkward on
    small phones.
*   **Ship goals, viewpoints and the month plan in the same release as the layout.** Rejected in
    the brainstorm (all seven reviewers): goals need a database and backup change (schema v7) and
    viewpoints have the weakest evidence; the layout fix needs neither and solves the owner's top
    complaint, so it ships first and alone.
*   **Four separate advisor engines** (relevant to the reserved screen space, built in S5).
    Rejected in the brainstorm: they mostly repeat checks A1–A14; viewpoints will regroup existing
    results and appear only when they change the action.

## Review Resolutions (2026-12-19)

From the Goldfish review (`review_s1/consolidated_review_report.md`). Where these differ from
the sections above, these win.

1.  **Q1 decided: Home uses the same headline.** Home's "Safe to spend" card reads
    `MonthHeadline` too, so both screens show the same number on the same day. Q2 and Q3 are
    closed as proposed (income prompt; payday chip removed, it is in Settings).
2.  **Colour follows cash only.** `MonthHeadline.cashTone`: risk when cash left is under 5% of
    planned income (zero or negative included), watch under 10%, neutral otherwise. The same
    rule for past months. Neutral with no income or partial income. A passed limit changes the
    words, not the colour. The Home "Left" tile uses the same function.
3.  **Partial income.** While this month's income is under half the usual (spec M1), the
    headline ignores cash and plans on the limit alone, in neutral colour.
4.  **Every fact once applies to the tab's first screen.** The detail page shows the whole feed,
    the cash-left suggestion included; "More (N)" counts the whole feed.
5.  **More row always shows.** With no suggestions it reads "More" with "Score and 14 checks";
    the detail page then shows "Add a few days of entries to see what to act on." The detail page
    has no "See all 14 checks" link (Mindset is on the tab bar).
6.  **No goals slot in S1.** G3's blocks: headline, four numbers, top five categories, More row.
7.  **Numbers and words.** Per-day amounts round down (as `safePerDay`). Sentences:
    *   per day: "About ₹X a day for N days" (+ "1 day"), label "from your cash left" / "from
        your budget" / "from your auto limit";
    *   limit passed: "Spending has passed your budget (auto limit) by ₹X", or "has used all of
        your …" when exactly at it; second line "About ₹Y a day of cash for N days" when income
        is logged and not partial;
    *   income passed: "Spending and investing passed income by ₹X"; no cash: "No cash left from
        this month's income";
    *   past month: "₹X was left in cash at month end" / "Spending and investing ran past income
        by ₹X";
    *   no limit and no income: "Add this month's income to see what you can spend".
8.  **Tests named.** Model tests in `test/month_headline_test.dart` (CUJ 1, CUJ 2, tie, partial
    income, no income, no limit, cash exactly zero, past month above/at/below zero, tone at 5% and
    10%); a widget test for "Show all" with six categories; the smoke test checks the headline, no
    payday chip, and that More opens the detail page; goldens: December Insights, Home, and the new
    detail page.

## Risks & Limits

*   **Home's number changes.** On a month like December the Home card moves from the limit figure
    to the lower cash figure. Intended (Q1), but visible to the owner.
*   **Last day of the month.** `daysLeft` is at least 1, so the last day reads "for 1 day".
*   **The cash-left suggestion card** still has its own 5% / 10% check in `insights.dart`
    (current-month card, different wording); it matches `cashTone` but is a second copy to keep
    in step.
*   **Rollback.** No data change; reverting the commit restores the old screens.

## Detailed Implementation

All amounts stay integer paise. No schema, backup or settings change. Order: spec first, then
model and tests, then views, then screenshots and version.

1.  **`docs/money_mindset_algorithms.md`** (change). Add section **M7. Insights headline** under
    Part 4b with the rule in "The headline rule" above (current month, past month, tone), and one
    line in Part 4 saying the This month tab renders the feed on a separate detail page. Why:
    `CLAUDE.md` requires the spec to change before the code.

2.  **`lib/models/month_headline.dart`** (new). Pure class, no Flutter imports:
    ```
    enum HeadlineKind { perDay, limitPassed, incomePassed, noCash, monthEndLeft, monthEndOver, needIncome }
    enum HeadlineSource { cash, limit }
    class MonthHeadline {
      final HeadlineKind kind;
      final HeadlineSource? source;   // perDay only
      final int perDayPaise;          // perDay only
      final int days;                 // daysLeft for the current month, 0 for a past month
      final int overByPaise;          // limitPassed / incomePassed / monthEndOver
      final int? cashLeftPaise;       // the cash line, when income is logged
      final bool limitIsAuto;         // "auto limit" vs "budget" wording
      final InsightLevel? tone;       // risk / watch / null = neutral
      static MonthHeadline of(MonthSummary s);
    }
    ```
    Why: the M7 rule needs one tested home; views must not compute money.

3.  **`lib/controllers/view_models.dart`** (change).
    *   `MonthHeadline get headline => MonthHeadline.of(summary);`
    *   `String get headlineText` and `String? get headlineSubline`: the exact sentences from M7,
        formatted with `inr` (formatting lives in `core/format.dart`; the sentences live here, as
        `monthInOneLine` already does).
    *   `List<Insight> get detailInsights`: `insights` without `InsightIds.cashLeft` (the headline
        says it, G2).
    Why: ready-to-render values for the views.

4.  **`lib/views/widgets/insight_card.dart`** (new). Move the full suggestion card (level tag,
    title, body, `WhyExpander`, action button) out of `insights_view.dart` into an `InsightCard`
    widget. Why: the detail page reuses it; DRY rule in `CLAUDE.md`.

5.  **`lib/views/insight_detail_view.dart`** (new). Page "This month in detail" with a back
    arrow: the "N things for {month}" line (`monthInOneLine` and the level counts, moved here),
    one `InsightCard` per `detailInsights` item, `MindsetScoreCard(compact: true)`, and "See all
    14 checks" (pops the page, then sets `InsightsView.section` to 2). Why: decision T1.

6.  **`lib/views/insights_view.dart`** (change). Rewrite `_ThisMonthTab` to the screen budget:
    *   `_Headline`: `headlineText` (large) and `headlineSubline` (small); tone colour from
        `headline.tone?.color`, neutral otherwise; hidden text "Add this month's income to see what
        you can spend" for `needIncome` (Q2).
    *   `_MoneyRow`: four numbers (income, spent, invested, left) with the existing thin split bar
        under them; replaces `_IncomeSplitCard`.
    *   `CategoryCard(maxRows: 5)`.
    *   `_MoreRow`: "More (N)" with N = `detailInsights.length` (hidden when 0, plus the score link
        still reachable from Trends/Mindset), pushes `insight_detail_view.dart`.
    *   Remove: the summary card, inline insight cards, payday chip (Q3), `_countLabel` (moves to
        the detail page).
    Why: G1–G5.

7.  **`lib/views/insight_tabs.dart`** (change). `CategoryCard` becomes a `StatefulWidget` with an
    optional `maxRows`; beyond it, a "Show all N" text button expands in place. Trends keeps the
    full list (no `maxRows`). Why: G3, top five on This month.

8.  **`test/month_headline_test.dart`** (new). Cases: CUJ 1 (December, limit passed by ₹2,833,
    cash line ₹151, risk tone); CUJ 2 (₹685 from limit, neutral); tie goes to cash; no limit and no
    income → `needIncome`; income but no limit → cash per day; limit but no income → limit per day;
    cash exactly zero → `noCash`; past month left > 0 and left < 0; tone boundaries at exactly 5%
    and 10%; `daysLeft` on the last day of the month is 1.

9.  **`test/app_smoke_test.dart`** (change). Update "Insights has This month, Trends and Mindset
    tabs": the headline text is present, there is no payday chip on the tab, tapping "More (N)"
    opens "This month in detail" with N cards, back returns. Add a check that "Show all" expands the
    category card when there are more than five categories.

10. **`tool/screenshots/screens_test.dart`** (change). Re-render the existing Insights goldens and
    the December scenario; add `light_13_december_insights_detail.png` for the new page.

11. **`pubspec.yaml`** (change). Version `1.10.0+13`. Why: a visible UI change, no data change.

12. **`docs/screenshots/3-insights.png`** and **`README.md`** (optional, after S1 ships). Replace
    the Insights screenshot so the README shows the new screen.

**Open after this plan:** Q1 (does Home's hero adopt the M7 headline?). If yes, add
`lib/views/home_view.dart` (`_Hero` reads `app.headline`) and its smoke test to this list.

**Done when:** `flutter analyze` is clean, all tests pass, the December golden matches CUJ 1, and
the owner approves the screens on a phone.
