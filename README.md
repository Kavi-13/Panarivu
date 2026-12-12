# Panarivu (பணறிவு)

A private, offline-first Android app for daily money tracking, built with Flutter by **TechInsight AI**.
Log spends in seconds, see what is safe to spend today, track who owes whom, and get
calm, evidence-based coaching drawn from *The Psychology of Money* and investor mindsets.

> Your data stays on your phone. No account, no server, no SMS reading.

## Features
- **Home** — "Safe to spend ₹X per day", month tiles (income, spent, invested, kept), a daily
  calendar where missed days turn red, budget-wise progress, receivables / payables.
- **Quick entry** — one sheet per day with five sections: Expenses, Income (or repayment of a
  loan), Investment, Receivable, Payable. Add any number of rows, each with an optional note
  ("Breakfast", "Amma's recharge") and one-tap chips for notes used before.
- **People** — who owes whom, per person. *Got paid* / *I paid* asks the date, amount, method
  and note. If someone pays more than they owe, it asks whether the extra was an earlier
  unrecorded loan, an advance, or a typo. Lent and borrowed with the same person net out.
  WhatsApp reminders with the full due statement.
- **Contacts in the person field** — search your phone contacts inside the dropdown (no jump to
  the contacts app); only the contact you pick is saved.
- **Pay & log** — pay with any UPI app (Paytm, GPay, PhonePe…) by sharing a QR image, or via the
  gallery for apps that don't take a shared image; logs the expense and any split in one go.
  The app you pick is remembered; the QR image is deleted afterwards.
- **Bulk entry** — spread a monthly amount (e.g. salary ÷ 30 days) across the month.
- **Budgets** — your own categories (Need / Want, EMI flag), limits set per month,
  "copy from last month", 50/30/20 check, pay-yourself-first goal.
- **Frappe-style link fields** — every picker (category, income source, investment type, person)
  searches as you type, shows a description, and offers "+ Create a new …".
- **Dashboard** — *Overview* charts (income vs expense, where the money went, daily pace) and a
  *Mindset analysis* tab: a 0–100 Wealth Mindset Score and 13 checks, each explaining what it
  found, why (Housel, Naval, Buffett & Munger, Bogle, Taleb), and how it is calculated.
- **Insights** — the top 5 things to act on, risks first.
- **Investments** — what you put in (not daily prices), streak, emergency-fund progress.
- **Daily reminder**, **app lock** (PIN + fingerprint) and **backup & restore** to a file (not encrypted; keep it private).
- **Light / Dark / System** appearance, TechInsight AI brand theme (Geist font).

## Architecture
Flutter (Material via `material_ui`), **MVC** with strict DRY rules — see [`CLAUDE.md`](CLAUDE.md).

```
lib/
  models/       pure Dart: entries, master data, month summary, ledger, mindset algorithms
  data/         BudgetRepository interface → SQLite (sqflite) + in-memory (tests)
  controllers/  ChangeNotifiers: AppController, QuickEntry, BulkEntry, link options, view models
  views/        screens + shared widgets (AppCard, LinkField, BarChart, MindsetScoreCard…)
docs/money_mindset_algorithms.md   research spec for the 14 algorithms (with citations)
tool/screenshots/                  renders every screen (light/dark) with sample data
```

Storage: SQLite on the device (schema v6, automatic migrations). Amounts are integer paise.

## Build & test
```bash
flutter pub get
flutter analyze
flutter test                       # 680+ unit/widget tests
flutter build apk --release --split-per-abi
```
Requires Flutter 3.50+. APKs are attached to each GitHub Release.

## Copyright

© 2026 Kaviraj P R and TechInsight AI. All rights reserved. Made by TechInsight AI.
This is proprietary software; see [LICENSE](LICENSE). No licence is granted by viewing this repository.
