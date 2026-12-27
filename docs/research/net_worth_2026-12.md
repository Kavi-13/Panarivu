# Net worth on a double-entry journal: research (2026-12)

Owner's idea: every entry says which account money is paid from or received into (Axis, HDFC,
Appa fund, mutual fund…), so balances and net worth follow by themselves. Two research agents,
27 Dec 2026. Facts carry a source; the rest is opinion. *[secondary]* = news or search summary.

## 1. Double-entry apps: what works

| Fact | Source |
|---|---|
| Firefly III: asset, expense, revenue, liability accounts. Withdrawal asset→expense, deposit revenue→asset, transfer asset↔asset. Opening balance and reconciliation are system types. | docs.firefly-iii.org/references/firefly-iii/account-types/ · …/transaction-types/ |
| Actual Budget: a transfer between own accounts has no category and cancels out; reconcile = type the bank balance, difference becomes an adjustment. | actualbudget.org/docs/transactions/transfers · …/accounts/reconciliation |
| YNAB: tracking accounts count in net worth, not in the budget; starting balance stands for all earlier history; a balance adjustment every time is "a warning sign"; card purchase = spend, card bill = transfer; loan payments split interest and principal. | support.ynab.com (starting balance, balance adjustments, credit card payments, loan interest guides) |
| hledger: opening balances against `equity:opening balances`; balance assertions check, balance assignments post the difference. | man.archlinux.org/man/hledger.1.en |
| GnuCash: investment accounts hold quantity; value from a price database; unrealised gain is computed, not posted. | gnucash guide invest-stockprice1 |
| Monarch: manual balance-only accounts, daily net worth snapshot. Copilot: exclude accounts from net worth. | help.monarch.com · help.copilot.money |
| INDmoney: net worth via depositories and Account Aggregators; an app must be a registered FIU to receive AA data. | indmoney.com/networth · sahamati.org.in/faq |
| Walnut/axio built on bank SMS parsing (account last digits, balance). | getfinny.app/blog/sms-expense-tracking-app |

Why people abandon double-entry apps: debit/credit columns and bookkeeping effort (GnuCash
user threads, anecdotal).

## 2. Indian assets and liabilities

| Item | Value rule | From entries? | Update | Liquidity |
|---|---|---|---|---|
| Savings / cash | Balance | Yes + monthly balance check | Monthly | Now |
| FD, RD | Principal + accrued interest; early break pays less (SBI −0.5%/−1%) | Principal yes | Yearly / maturity | Locked with penalty |
| EPF (+VPF) | Employee 12% + employer 3.67% (8.33% goes to EPS, no balance); 8.25% FY25-26, credited ~15 Jul 2026 *[secondary]* | Contributions if gross salary entered | Yearly from passbook | Locked |
| PPF | 7.1% (Oct–Dec 2026); interest on lowest balance 5th–month end, credited 31 Mar | Deposits yes | Yearly | Locked |
| NPS Tier I | Units × NAV; exit 80% lump sum / ≥20% annuity (full if ≤ ₹8L) *[secondary]* | No | Monthly–quarterly (CAS) | Locked |
| Mutual funds, stocks | Units × NAV / price; show cost and value apart | Cost yes | Monthly (CAS) | Within a week / growth |
| SGB | Gold price (IBJA 999, 3-day average) + 2.5% coupon to bank | Grams yes | When gold rate changes | Locked |
| Physical gold/silver | Grams × rate for that purity; making charges excluded (RBI gold-loan rule) | Grams yes | Rate when it moves | Growth (can be pledged) |
| Real estate | Manual | No | Yearly | Separate line |
| Money lent | Outstanding | Yes (People) | — | Separate |
| Chit fund | Before prize: instalments − commission (asset); after prize: a loan | Instalments yes | Each auction | Locked |
| Term insurance / endowment | 0 / surrender value | No | Yearly | Locked |
| Home, car, personal, education loan | Outstanding principal; EMI = principal + interest | EMIs yes | Yearly statement | — |
| Gold loan | Principal + accrued interest; LTV 85/80/75%; bullet ≤ 12 months (RBI master direction id=12859) | Partly | Monthly | — |
| Credit card | Statement outstanding | Yes (card spends) | Monthly | — |

Bank alert mails (samples in this repo's tests and SMS research): HDFC "account ending 9354",
"card ending 9876"; ICICI "Acct XX901" (3 digits); Axis "A/c no. XX3456"; IOB "a/c no. XXXXX4455".
SBI, Kotak, AU: unknown. From 1 Jan 2027 banks must email every transaction when an email is
registered (angelone.in *[secondary]*), so mail is the reliable source.

Planners differ: freefincal leaves out own home, jewellery and the emergency fund
(freefincal.com/four-assets-you-should-not-add-to-your-net-worth/).
HUF is a separate taxable person (incometaxindia.gov.in/en/huf): not the user's net worth.

## 3. Recommendations (opinion, ranked)

1. Double entry under the hood; the user still picks Spent / Got / Kept, plus **Move**. No debit/credit columns.
2. One new field, the **account**, filled in this order: bank mail (sender + last 3–4 digits) → last account used for that category → default account. Cash is created automatically.
3. **Move** for transfers, card bills, redeeming investments; a self-transfer mail offers a Move.
4. Investment = move into a holding. Net worth shows **Invested** (from entries), **Market change**, **Current value** (dated manual value). Show the age of each value; grey out stale ones.
5. **Balance check** ("bank app says ₹X") with a one-tap adjustment kept out of spending; nudge when adjustments repeat.
6. Each account starts from **balance today** (opening entry); old entries stay without an account; optional backfill.
7. Credit card and loans are **liabilities**; EMI = principal (a move) + interest (an expense).
8. Gold in grams with purity and a dated manual rate per purity; pledged gold flagged.
9. **Appa fund**: if it is Appa's money, it is held for family, outside "my net worth". If it is your money set aside inside Axis/HDFC, it is an earmark that lowers free-to-spend only.
10. Emergency fund = liquid now + within a week, less card dues; FDs after penalty; never EPF/PPF/NPS.
11. 3–6 accounts suggested; archive, exclude from net worth; monthly snapshot for the chart.
12. No Account Aggregator (needs a registered FIU and servers).

## 4. Risks

* New kinds (move, redeem, adjustment, opening) leaking into spend/income, mindset and FOIR calculators.
* Drift when cash is not tracked; stale manual values looking precise.
* Double counting (SGB as gold and bond; EPF as income and investment).
* Current liquidity defaults: FD/RD marked liquid but really locked with penalty.
* Market value on the net worth screen relaxes the "put in only" rule: owner's decision.
* ICICI's 3-digit account tails can be ambiguous.

## 5. Open questions for the owner

1. Appa fund: Appa's money you hold, or yours set aside? Inside a bank account or separate?
2. Credit cards, loans (home, gold), EPF/PPF/NPS, chits: which do you have?
3. Count home and jewellery in net worth by default?
4. Manual current value for MF/NPS/gold on this screen: acceptable?
5. Old entries: backfill to accounts, or start from today's balances?
6. Self-transfer mails: Move automatically or after confirming?
