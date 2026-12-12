# Product Marketing Context

**Document version:** v1
**Last updated:** 2026-12-12

Auto-drafted from the codebase (README, `docs/money_mindset_algorithms.md`, the app's own
copy). Lines marked `[NEED: …]` need real evidence from users before any copy may use them.

## Product Overview
**One-liner:** A private money app for people who pay everything by UPI: pay from any UPI app,
log it in the same step, and see where the money went.
**What it does:** Panarivu (பணறிவு, "money sense") logs daily spending, income, investments and
money lent or borrowed. It pays through whichever UPI app the user picks and records the expense
at the same time. It turns the entries into a daily safe-to-spend number and a Wealth mindset
score built from 14 behavioural-finance checks.
**Product category:** Expense tracker / budget app / personal finance (Google Play: Finance).
**Product type:** Android app, offline, Flutter.
**Business model:** Free APK today. `[NEED: pricing decision before any "free forever" claim]`

## Target Audience
**Primary user:** Salaried people in India, 22–40, who pay almost everything by UPI and lose
track of small spends. Often the person in the friend group who pays first and gets paid back later.
**Primary use case:** Know where the month's money went, without handing a bank or SMS inbox to an app.
**Jobs to be done:**
- "When my salary runs out before the month does, help me see where it went."
- "When I pay for the group, help me get my money back without feeling cheap."
- "When I'm trying to save, tell me honestly whether my habits are working."
**Use cases:** UPI payment at a shop with a split; daily 30-second log at night; chasing a
friend's ₹1,500; monthly look at Needs vs Wants; choosing the UPI app with this week's cashback.

## Problems & Pain Points
**Core problem:** UPI removed the pain of paying. ₹40 tea, ₹120 delivery, ₹299 recharge: each
is too small to notice and together they eat the month (pain of paying, Prelec & Loewenstein 1998).
**Why alternatives fall short:**
- SMS-reading trackers need permission to read every message, and miss cash and split shares.
- Bank apps show transactions, not categories, people or habits.
- Spreadsheets and notebooks need discipline and give no feedback.
- Budget apps report last month's damage after it is done.
**What it costs them:** Money with no memory; loans to friends that quietly become gifts;
cashback missed because the "default" UPI app was used.
**Emotional tension:** Guilt at month end; awkwardness asking a friend for money; distrust of
apps that ask for SMS or bank access.

## Competitive Landscape
**Direct:** SMS-based expense trackers. Falls short: needs SMS access, guesses categories, no cash or splits.
**Secondary:** Bank and UPI apps' spend summaries. Falls short: one app's payments only, no people ledger, no coaching.
**Indirect:** Spreadsheets, notebooks, memory. Falls short: high effort, no prompt, no feedback.

## Differentiation
**Key differentiators:**
- Pays through any UPI app on the phone and logs the expense in the same step.
- People ledger with WhatsApp reminders and a "Got paid" flow that handles overpayment.
- Coaching grounded in published behavioural finance, each check showing its own maths.
- Everything stays on the phone; no account, no server, no SMS access.
**Why that's better:** Logging happens at the moment of paying, when the user is already there,
so it survives past week one.

## Objections
| Objection | Response |
|-----------|----------|
| "Typing every spend is too much work." | Paying through Panarivu logs it; the rest is one sheet a day, and notes are suggested. |
| "Is my money data safe?" | It never leaves the phone. App lock with PIN or fingerprint; backup is a file you keep. |
| "Will it read my SMS?" | No. It has no SMS permission. |
| "Is this investment advice?" | No. Habit coaching only; not a SEBI-registered adviser. |
| "iPhone?" | Android only for now. |

**Anti-persona:** People who want automatic bank sync with zero input; people who want stock tips.

## Switching Dynamics
**Push:** Month-end "where did it go?"; friends who never pay back.
**Pull:** Pay and log in one go; honest score; privacy.
**Habit:** Paying from the same UPI app without thinking.
**Anxiety:** Another app to remember; data privacy.

## Customer Language
**How they describe the problem:** `[NEED: verbatim quotes from 5+ users]`
Working phrases (unverified): "Where did my salary go?", "I'll ask him later", "GPay-la pay pannitten".
**Words to use:** kept, safe to spend, who owes you, money sense, UPI, salary.
**Words to avoid:** "smart", "AI-powered" (no AI in the app), "advisor" (SEBI), "guaranteed savings".
**Glossary:**
| Term | Meaning |
|------|---------|
| Kept | Income not spent this month (includes investments) |
| Safe to spend | What's left this month ÷ days left |
| Receivable / Payable | Money others owe you / you owe others |

## Brand Values
**1. Your money stays on your phone.** No account, no server, no SMS reading.
*Costs us:* No cloud sync, no automatic bank import, no usage analytics.
**2. Numbers, not verdicts.** Every insight shows the number and the formula; never "bad" or "you should".
*Costs us:* Less dramatic copy; no shame-based nudges.
**3. Repayments aren't income.** The maths stays honest even when a prettier number is available.
*Costs us:* Lower headline "income" figures than other apps show.

**Where each one is enforced:**
1. No network code in `lib/`; `BudgetRepository` is SQLite only; no SMS permission in the
   release APK (checked with `aapt dump permissions`). Note: the merged manifest does carry
   INTERNET (added by a plugin), so copy must never say "no internet access".
2. Tone rules in `docs/money_mindset_algorithms.md` §2.4.
3. `CLAUDE.md` product rule; `MonthSummary` excludes repayments.

## Brand Voice
| Attribute | Means | Doesn't mean | Example line |
|-----------|-------|--------------|--------------|
| Calm | States facts, one suggestion | Cold or clinical | "₹4,110 left of ₹24,500" |
| Honest | Shows the maths, admits limits | Hedging everything | "Habits only. Market prices are never used." |
| Local | Rupees, UPI, WhatsApp, Tamil name | Slang everywhere | "பணறிவு" |

## Proof Points
**Metrics:** `[NEED: active users, retention, rating]`
**Testimonials:** `[NEED: real user quotes]`
**Value themes:**
| Theme | Proof |
|-------|-------|
| Grounded in research | 14 checks with citations in `docs/money_mindset_algorithms.md` |
| Private | No SMS permission; offline SQLite |
| Reliable | 680+ automated tests |

## Goals
**Business goal:** Grow Panarivu as TechInsight AI's first consumer product.
**Conversion action:** Download the APK (later: install from Google Play).

## Learnings
| Date | Learning | Evidence | Applies to | Status |
|------|----------|----------|------------|--------|
| 2026-12-12 | Never call the coach an "advisor"; use "money coach" + SEBI line | Owner decision, Indian regulation | All copy | active |
| 2026-12-12 | UPI offers belong to the UPI apps; say "pick the app with the offer", never "claim offers in Panarivu" | App does not show or apply offers | All copy | active |

## Changelog
- v1 (2026-12-12) — Initial context, auto-drafted from the codebase.
