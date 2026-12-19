# Insights v2, slice S1: a calmer "This month" screen

*   **Author:** Kavi-13 (Kaviraj P R)
*   **Status:** Draft (EGM draft step, section 1 of 4)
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

*   **Given**: income ₹29,850, spent ₹22,198, invested ₹7,500, day 19 of 31, no category budgets,
    auto limit on.
*   **When**: the owner opens Insights → This month.
*   **Then**: the auto limit is ₹19,365 and spending is ₹22,198, so limit left is ₹0 and the lower
    of the two numbers is ₹0. The first line reads "Spending has passed your auto limit by ₹2,833"
    and a second short line "₹151 cash left for 12 days", in red (cash left is under 5% of income).
    The next row shows Income ₹29,850 · Spent ₹22,198 · Invested ₹7,500 · Left ₹151; then the top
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
*   **Then**: the five suggestions appear as one-line rows with their level; tapping a row shows
    the full text, "Why?" and its action button; the 14 checks and the score are on the same
    expanded view.

### CUJ 4: A past month

*   **Given**: the owner moves to November with the month arrows.
*   **When**: the tab shows November.
*   **Then**: there is no "per day" headline (the month is over); the first line reads "₹X was
    left in cash at month end" or "Spending and investing ran past income by ₹X", then the four
    numbers and categories.
