# Budget Tracker (Flutter) — project rules

These are standing requirements from the owner. Follow them in every change.

## Stack
- **Flutter / Dart** (Android first). Not native Kotlin.
- Local storage: SQLite (`sqflite`). MVP is offline-only; Google Sheets sync comes later
  behind the `BudgetRepository` interface (add a sync implementation, don't touch views).

## Architecture: MVC
- `lib/models/` — **Model**: plain Dart data classes + pure calculators
  (`MonthSummary`, `InsightEngine`, `InvestmentSummary`). No Flutter imports, no I/O.
- `lib/data/` — persistence behind the abstract `BudgetRepository`
  (`SqfliteRepository` for the app, `MemoryRepository` for tests).
- `lib/controllers/` — **Controller**: `ChangeNotifier`s that own state, call the repository
  and expose ready-to-render values. No widgets here.
- `lib/views/` — **View**: widgets only. Views read controllers and call controller methods;
  they never touch the repository or compute money totals themselves.

## DRY rules
- Colours, radii, spacing, text styles: only in `lib/core/theme.dart` (`AppColors`, `AppSpace`).
- Money/date formatting: only `lib/core/format.dart` (`inr`, `inrShort`, `parsePaise`).
- Categories and their Need/Want tag: only `lib/models/categories.dart`.
- Repeated UI pieces live in `lib/views/widgets/` (AppCard, StatTile, ProgressRow,
  BarChart, CollapsibleSection, AmountField, LinkField, MindsetScoreCard…). Reuse before writing new.
- Colours are palette **getters** (light/dark follow the phone). Never capture them in a
  top-level/static `final` or a `const` — use a getter so the value follows the theme.
- Amounts are stored as integer **paise** — never doubles for money.

## Master data & link fields (Frappe-style)
- Expense categories, income sources and investment types are user-created master records
  (`BudgetCategory` with `MasterType`); people are the 4th link target. No hard-coded pick lists.
- Every record picker is the shared `LinkField` (search, description line, "+ Create a new …",
  open record). Search/order/description logic lives in `controllers/link_options.dart`.

## Product rules (from the design canvas)
- Repayment of a receivable is NOT real income; investment is "kept", not "spent".
- A day is "missed" (red) if it is past/today, has no entries and is not marked "no spend".
- Insights show what was put in, not daily market prices.
- Money-mindset algorithms follow `docs/money_mindset_algorithms.md` (the spec); pure code in
  `lib/models/mindset/`. Change the spec first, then the code.
- Brand: TechInsight AI palette (techinsight-ai.com CSS tokens) + Geist font, in theme.dart only.

## Flutter version notes
- Flutter 3.50 (SDK at /opt/flutter). Material widgets come from
  `import 'package:material_ui/material_ui.dart';` — `package:flutter/material.dart` is deprecated.
- Run tools with `export PATH=/opt/flutter/bin:$PATH ANDROID_HOME=/opt/android-sdk`.

## Session handoff
- New chat? Read `docs/HANDOFF.md` first: owner's standing rules (Kavi-13 authorship with no
  Claude trailers, never commit signing keys, no PR unless asked), current version, open work.
