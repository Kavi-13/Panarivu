# Goldfish review: design_draft_s1.md (S1, calmer This month)

* **Date:** 2026-12-19
* **Mode:** consolidated (uninterrupted), Stages 5, 6, 7, 9 run in parallel on the same text
* **Target:** `../design_draft_s1.md` (FeatureRange 1–231, DetailedRange 232–318)
* **Context:** `concepts_brief.md`, `CLAUDE.md`, `docs/money_mindset_algorithms.md`

## Reviewer status

| Stage | Reviewers | Status |
|---|---|---|
| 5 Zoom out | zoom-out, inventive catalyst | completed |
| 6 Comprehension | comprehension | completed |
| 7 Critic | design critic, structural, style | completed (resumed after a usage limit) |
| 8 Intermediate zoom out | zoom-out | **not run**: no edits happened between stages; the resolutions below are its input next time |
| 9 Implementation readiness | implementation readiness, codebase details, style | completed (resumed after a usage limit) |

## Findings and resolutions (Blocker → Major → Nit)

| # | Finding | Lenses | Severity | Resolution |
|---|---|---|---|---|
| 1 | "More (N)" hidden at N = 0 (Detailed Implementation step 6) contradicts "Failure cases" (More shows a message); the score card becomes unreachable | readiness | Blocker | **Fixed.** The More row always shows; at N = 0 it reads "More" with "Score and 14 checks"; the detail page shows the existing note "Add a few days of entries to see what to act on." |
| 2 | Q1 left open: Home (limit only) and Insights (lower of two) show different numbers the same day | zoom-out, catalyst, critic | Major | **Decided:** Home's hero reads the same `MonthHeadline` in S1 |
| 3 | Tone: amber from a passed limit vs "red only for a real shortfall"; tone with no income and in past months undefined | catalyst, comprehension, critic, readiness | Major | **Fixed:** colour follows cash only (`MonthHeadline.cashTone`), same rule for past months; no income or partial income → neutral; a passed limit changes words only |
| 4 | Dropping `cash_left` from the detail page breaks "nothing is lost"; More count N inconsistent with CUJs | catalyst, comprehension, critic | Major | **Fixed:** the detail page shows the whole feed (cash_left included); N = feed size; "every fact once" applies to the tab's first screen only |
| 5 | M3 thresholds copied a third time (`leftLevel`, `cash_left`, headline) | zoom-out | Major | **Fixed:** one function `MonthHeadline.cashTone`; `leftLevel` calls it. `cash_left` in `insights.dart` keeps its own check (current-month card with different wording), noted as a known duplicate |
| 6 | Partial income (salary under half the usual, spec M1) would put a false red "passed income" on top | critic | Major | **Fixed:** while income is partial the headline ignores cash, uses the limit, neutral colour |
| 7 | ₹151 repeated in headline subline and the four-number row | critic | Major | **Fixed:** the subline gives cash per day ("about ₹12 a day of cash for 12 days"), the row gives the total |
| 8 | Rounding, exact sentences, singular "1 day", field meanings undefined | readiness | Major | **Fixed:** floor (as `safePerDay`); sentences listed in M7; `overByPaise` = spent − limit (limit passed) or −left (income passed, month over); `monthEndLeft` uses `cashLeftPaise` |
| 9 | Smoke test and goldens under-specified (no >5-category fixture, which goldens) | readiness | Major | **Fixed in plan:** smoke test checks headline, no payday chip, More opens detail; "Show all" checked in a widget test with 6 categories; goldens: December insights + new detail page |
| 10 | Wrong "existing text" quoted for the empty note | codebase | Major | **Fixed:** quote the real string |
| 11 | ₹151 vs ₹152 arithmetic | comprehension, critic | Nit | **Fixed:** spent is ₹22,198.57, so cash left is ₹151.43 |
| 12 | Goals slot is speculative; G3 counts five blocks | zoom-out | Nit | **Fixed:** slot dropped from S1; G3 = headline, four numbers, categories, More row |
| 13 | "See all 14 checks" pop-and-switch-tab coupling | zoom-out | Nit | **Fixed:** link dropped; Mindset is one tap away on the tab bar |
| 14 | Q2/Q3 already decided in the text | zoom-out, critic | Nit | **Closed:** Q2 shows "Add this month's income to see what you can spend"; Q3 removes the payday chip (it is in Settings) |
| 15 | "Show all N" expands in place while T1 rejected in-place for More | zoom-out | Nit | **Kept, reason stated:** a few extra one-line rows, not full cards |
| 16 | Risks section missing; Open Questions before the plan; style nits (calm, "in a few seconds", repeated "Rejected by author") | structural, style | Nit | **Partly fixed:** Risks & Limits added; other style nits accepted as is |

## Contested / declined

* **Replace `MonthHeadline` with getters on `MonthSummary`** (zoom-out #1). Declined: the headline has seven outcomes and a tone that must be unit-tested as one rule; a small pure class is easier to test than seven getters. The thresholds are no longer duplicated (finding 5).
