<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="assets/brand/logo_h_dark.png">
    <img src="assets/brand/logo_h.png" alt="Panarivu (பணறிவு) – Intelligent Finance Tracker by TechInsight AI" width="420">
  </picture>
</p>

<p align="center"><b>Pay with any UPI app. Every rupee logged. Know who owes you.</b><br>
A private money app for Android, made for how India pays.</p>

<p align="center">
  <img src="docs/screenshots/1-home.png" width="19%" alt="Home: safe to spend per day and a daily calendar">
  <img src="docs/screenshots/2-pay-any-upi-app.png" width="19%" alt="Pay with Paytm or any other UPI app, with split">
  <img src="docs/screenshots/3-insights.png" width="19%" alt="Insights: month, 3 and 6 month views">
  <img src="docs/screenshots/4-mindset-score.png" width="19%" alt="Wealth mindset score from 14 checks">
  <img src="docs/screenshots/5-people.png" width="19%" alt="People: who owes you, WhatsApp reminder">
</p>

## Why Panarivu

### Pay with the app that has today's offer
Paytm may have cashback this week and Google Pay a scratch card next week. Panarivu lists every UPI app on your phone, so you pick the one with the better deal for each
payment, and the expense is logged the moment you pay. Split the bill while you're at it and
your friends' shares go straight to *Receivable*.
<sub>The offers belong to the UPI apps. Panarivu doesn't show, apply or guarantee them.</sub>

### Track every rupee in under a minute a day
Home tells you what you can safely spend per day for the rest of the month. A calendar marks the
days you forgot to log in red. Add a note to any entry ("Breakfast", "Amma's recharge") and
Panarivu offers it again next time with one tap.

### See the same money from different angles
Flip between this month, the last 3 months and the last 6. Split spending into Needs and Wants,
category by category, against your own budgets. Investments count as money *kept*, not spent,
and loan repayments never inflate your income.

### Advice on your habits, like a money coach
A **Wealth mindset score** (0–100) built from 14 checks drawn from Morgan Housel, Naval, Buffett
and Munger, Bogle, Taleb and behavioural finance. Each check says what it found in your entries,
why it matters and exactly how it was calculated. The *Notes* tab lists what to act on this
month, most urgent first.
<sub>Coaching on saving and spending habits only. Panarivu is not a SEBI-registered investment
adviser and never recommends specific investments.</sub>

### Lend to friends without the awkward follow-up
See who owes you and since when. Send a polite WhatsApp reminder with the full statement.
Tap *Got paid* to record a repayment on the right date. If someone pays ₹100 against a ₹50 due,
Panarivu asks whether the extra was an earlier cash loan, an advance or a typo, so your books
stay right.

### Your data stays on your phone
No account and no server. Panarivu never reads your SMS. Lock the app with a PIN or fingerprint,
and back up to a file you control.

## Download
Get the latest APK from [Releases](../../releases/latest). Most phones need the
`arm64-v8a` file. Updates install over the old version and keep your data.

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
  *Mindset analysis* tab: a 0–100 Wealth Mindset Score and 14 checks, each explaining what it
  found, why (Housel, Naval, Buffett & Munger, Bogle, Taleb), and how it is calculated.
- **Insights → Notes** — what to act on for the month, most urgent first.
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
Requires Flutter 3.50+.

## CI and releases
[`.github/workflows/android.yml`](.github/workflows/android.yml) runs on every pull request and
push to `main`: analyze, test, build the APKs and attach them to the run (*Actions → run →
Artifacts*).

To publish a release, bump `version:` in `pubspec.yaml`, merge, then tag it:
```bash
git tag v1.8.0
```
```bash
git push origin v1.8.0
```
The workflow checks the tag matches `pubspec.yaml`, builds, confirms the APKs are signed with
the release key and creates the GitHub Release with the APKs and `SHA256SUMS.txt`.
*Actions → Android → Run workflow → release* does the same without a tag.

Signing needs four repository secrets (*Settings → Secrets and variables → Actions*):
`ANDROID_KEYSTORE_BASE64`, `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS`,
`ANDROID_KEY_PASSWORD`. Without them, test builds use the debug key (named `-debugkey`) and
releases are refused.

## Copyright

© 2026 Kaviraj P R and TechInsight AI. All rights reserved. Made by TechInsight AI.
This is proprietary software; see [LICENSE](LICENSE). No licence is granted by viewing this repository.
