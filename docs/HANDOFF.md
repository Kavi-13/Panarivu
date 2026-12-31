# Panarivu: handoff for a new chat session

Read this first, then `CLAUDE.md`. Last updated 2026-12-30, version 1.13.1.

## Owner's standing rules (always)

* **Commits:** author `Kavi-13 <prkaviraj25@gmail.com>`. **No** `Co-Authored-By`, Claude or
  session trailers in commits or PRs ("not even as co-author").
* **Never commit** `android/key.properties`, `android/keys/`, `*.jks`, `*.keystore`,
  `release/signing-key-backup.zip`. Release cert SHA-256 starts `7786bf0e…`; every APK must be
  signed with it so installs update in place.
* **No PR unless asked.** APKs (`*.apk`, gitignored) are copied to the repo root as
  `Panarivu-<version>-arm64.apk` and sent to the owner.
* Be brutally honest, research before claiming, end each task with Completed / Changes /
  Verification / Pending / Next steps.
* **Token budget:** batch edits, read line ranges, few subagents. Full Goldfish (EGM) review only
  for risky slices; one combined reviewer otherwise. Prefer starting a fresh chat per slice.

## Build and test

```bash
export PATH=/opt/flutter/bin:$PATH ANDROID_HOME=/opt/android-sdk
flutter analyze && flutter test            # 933 tests at 1.13.1
flutter build apk --release --split-per-abi --split-debug-info=build/debug-info
```

**APK versionCode trap:** split-per-ABI APKs get `1000 × ABI + build` (arm64 = 2000 + build, e.g.
1.13.1+20 → 2020); a universal APK gets just the build (20). A phone that has a split build
refuses a universal one as a downgrade ("You cannot install the app on your device"). For the
owner's phone send the **arm64-v8a split** APK; the universal APK is only for fresh installs.

Screenshots: `flutter test tool/screenshots/screens_test.dart --update-goldens` (out/ is gitignored;
`--plain-name december` renders the owner's real December month).

## What shipped (branch `feature/month-money`)

| Version | What |
|---|---|
| 1.9.0 | Home "Left" tile; Insights This month tab; auto limit from income (spec M1–M2); cash-left, pace, spend-share rules (M3–M5); spend alerts 50/75/90/100% + pace (M6); Excel export; review fixes |
| 1.10.0 | S1 calmer This month: headline = lower of limit/cash per day (M7, `lib/models/month_headline.dart`), More (N) → detail page, Home uses the same headline |
| 1.10.1 | Paytm, PhonePe and other known UPI apps listed by package (`MainActivity.KNOWN_UPI_APPS` + `<queries>`) |
| 1.10.2 | Step-by-step box before opening a gallery-route app (Paytm refuses shared QR images) |
| 1.11.0 | **Goals** (schema **v8**): name, start and target date, any number of targets (investment type + amount). A type is counted in ₹ or **grams** (`BudgetCategory.unit`; Gold, Silver and Digital gold suggest grams; grams stored as integer mg). Add investment asks for grams and offers goal chips (only goal fitting: picked; 2+: choose; none: hidden; No goal allowed). Track on Home: up to 3, nearest date first. Past the date: "Date passed", keeps counting. One goal per investment entry. Code: `models/goals.dart`, `controllers/goal_edit_controller.dart`, `views/goals_view.dart`, `views/widgets/goal_card.dart`. Design: claude.ai artifact "Goals" (design canvas) |
| 1.13.1 | PR review fixes: a failed silent Gmail restore is retried before each sync; Home card "Gmail is not connected" + Reconnect, and a dot on ☰ when anything waits; Home card "Paid you back?"; shop/company/refund names and long names for a one-word saved person never match; each card's "After this" counts the cards above. Bug: the Bank mail sync **Connect** button broke the row's layout (theme filled buttons are full width) — now `AppButtons.compactFilled`. |
| 1.13.0 | **Gmail stays connected + Paid you back + ☰ menu** (design: claude.ai artifact "Menu, Paid you back, Gmail fixes"; spec: `docs/design/reconcile-notes.md` § 1.13.0). Fix: reopening no longer shows Google's sheet (restore asks only for the Gmail grant, silently, for the saved address `MailList.account`; disconnect revokes it). Sync also runs on app open when a payment is pending. Paid you back: a money-in mail from someone who owes you is offered in To confirm; Yes records a repayment (never income); offers never exceed what they owe. ☰ menu on Home: Reconcile payments (count), Goals, Bank mail sync, Settings (Settings left Home's top bar). Users connected on 1.12 must tap Connect once. |
| 1.12.1 | Invest emergency card shows whole rupees (usual needs and 6-month target were showing paise). Marketing screenshot group `light_15_marketing_*` (goal in gold grams + rupees). Shareable universal APK `build/share/Panarivu-1.12.1.apk`. |
| 1.12.0 | **Insights P0+P1** (spec Part 4c; no schema change). P0: invested % and cash left % shown apart everywhere (the 20% win needs invested ≥ 20% and cash ≥ 10%); income title names the second source's own share; one emergency number (liquid buffer vs 6 × usual needs, from the runway) on Invest; untagged strip (bank-mail Unknown + pending UPI) with Tag now. P1: "vs usual" chips (median of last 6 months with entries, like for like to today, MAD swing, ₹500 / 10% floors) on Trends tiles and This month categories; What moved card; Trends 3/6 months vs the months before, category mini bars, "Rising N months in a row"; finding titles. Goal pace: on-track tick, ahead/behind, likely finish and range, Goals card on This month and a Goal pace page with need vs linked. Code: `models/usual.dart`, `views/goal_pace_view.dart`, `views/widgets/compare_chip.dart`. Research: `docs/research/insights_review_2026-12.md`. Design: claude.ai artifact "Insights P0 + P1" |

Also on the branch: CI release workflow (`.github/workflows/android.yml`, needs 4 signing
secrets), README with marketing, team brief (`docs/marketing/team-brief/`), product context
(`.agents/product-marketing.md`).

## Design work in progress (`docs/design/insights-v2/`)

* `concepts_brief.md`: decisions D1–D5. Gold rate is **manual** (Goodreturns terms forbid
  copying; open the page + type the rate). Viewpoint names: Kaaval, Valarchi, Mathippu,
  Paarambariyam. One category may fund several goals with shares. *(1.11.0 shipped the simpler
  owner-approved rule instead: one goal per investment entry; shares can come later.)*
* `design_draft_s1.md`: S1 design (shipped); "Review Resolutions" section wins.
* `HANDOFF.md` there: next slices S2 goals (rupees, schema v7, backup tables optional on decode),
  S3 gold/land, S4 month plan + month-end question, S5 viewpoints, S6 gold fetch (needs permission).

## Open with the owner

* Merge the PR for this branch; add CI signing secrets.
* Payment confirmation: **Gmail Reconcile v2** (owner-approved design, 2026-12-20): two tabs
  (To confirm / Unknown), no duplicate knock-off via used-mail ids, 3-month rule, schema **v7**
  (`used_mails`, `mail_lists`). Settings → Bank mail sync (on/off, senders, self transfers,
  Sync from, last sync); unmatched mails older than 1 hour are saved as **Unknown** entries. Needs Google Cloud setup
  + real mail samples: `docs/design/reconcile-notes.md`.
* SMS research: `docs/research_sms_and_statement_import.md`.
