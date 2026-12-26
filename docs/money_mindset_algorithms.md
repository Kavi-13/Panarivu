# Money Mindset Algorithms

Design notes for on-device analysis in Budget Tracker. Every algorithm here runs on the
user's own ledger (paise integers), with no market prices and no network. Each one turns a
well-known principle of wealth building into a small, deterministic calculation and a
calm, non-judgemental message.

Fits the existing model: `InsightEngine` (`lib/models/insights.dart`) already emits
`Insight(level, title, body)` with `InsightLevel { risk, watch, tip, win }`. The specs below
are meant to become pure functions in `lib/models/` (no Flutter, no I/O). They follow
the product rules: repayments are not income, investment is "kept", not "spent", and
insights show what was put in, never market value.

---

## Part 1: Principles (with sources)

### Morgan Housel, *The Psychology of Money* (2020)
- **Savings rate beats returns and income.** "Building wealth has little to do with your
  income or investment returns, and lots to do with your savings rate." Savings is
  *income minus ego*.
- **Enough.** The hardest financial skill is getting the goalpost to stop moving. When
  income rises and spending rises in step, nothing has been gained.
- **Room for error (margin of safety).** Plan on your plan not going to plan. Housel
  assumes future returns a third lower than history. Cash and low leverage buy the
  ability to stay in the game.
- **Tail events.** A few events drive most outcomes. Survival through bad tails matters
  more than optimising the average.
- **Wealth is what you don't see.** Wealth is the car *not* bought. It shows up as unspent
  income, so the app should celebrate money kept, not money displayed.
- **Reasonable over rational.** A plan you can stick with beats one that is optimal on
  paper. So the scores reward consistency, not perfection.
- **Compounding needs time.** Most of the gain comes late. The key variable is
  uninterrupted years.
- **Freedom.** The highest dividend money pays is control over your time. Months of
  runway are a direct measure of that control.

Sources: book PDF index and chapter list,
https://archive.org/download/the-psychology-of-money-morgan-housel/The%20Psychology%20of%20Money%20%28Morgan%20Housel%29.pdf ;
chapter notes, https://grahammann.net/book-notes/the-psychology-of-money-morgan-housel ;
Housel's essays, https://collabfund.com/blog/authors/morgan/ ;
Tim Ferriss interview transcript, https://tim.blog/2022/03/05/morgan-housel-the-psychology-of-money-transcript/

### Naval Ravikant, "How to Get Rich (without getting lucky)" (2018)
- **Wealth, money and status are different things.** Wealth is assets that earn while you
  sleep. Money is how wealth moves around. Status is a zero-sum ranking game.
- **Ownership and equity.** You won't get rich renting out your time. Own a piece of
  something. For a salaried earner, regular investing is the practical form of ownership.
- **Specific knowledge plus leverage** (labour, capital, code, media). A growing side
  income is an early sign of "productizing yourself".
- **Long-term games with long-term people.** All returns in life come from compound
  interest.
- **Buy freedom, avoid lifestyle inflation.** Naval describes wanting to be rich enough
  to stop worrying about money, and treats lifestyle upgrades as a trap that resets
  the treadmill.

Sources: https://nav.al/rich ; summary of the thread and the Almanack,
https://imaddabbura.github.io/books-summaries/almanack-of-naval/ ;
https://sloww.co/how-to-get-rich-naval-ravikant

### Warren Buffett and Charlie Munger
- **Margin of safety.** Never depend on everything going right.
- **Avoid debt.** Buffett has said smart people go broke through "liquor, ladies and
  leverage". Berkshire keeps large cash buffers so it never depends on lenders.
- **Invert.** Ask what would ruin you and avoid that first. So the app flags ruin risks
  (negative runway, debt pressure) before optimisations.
- **Circle of competence.** Invest in what you understand.
- **"The first rule of compounding: never interrupt it unnecessarily."** (attributed to
  Munger).

Sources: Berkshire shareholder letters, https://www.berkshirehathaway.com/letters/letters.html ;
Munger quote, https://matt-rickard.com/on-compounding ;
https://www.betashares.com.au/insights/wit-and-wisdom-from-warren-buffetts-right-hand-man/

### John Bogle
- **Low-cost, broad index funds, held for decades. Stay the course.** Regular, automatic
  contributions matter more than timing. The app cannot see costs or prices, but it can see
  contribution *regularity*.

Source: https://www.bogleheads.org/wiki/Bogleheads%C2%AE_investment_philosophy

### Nassim Nicholas Taleb
- **Ruin is an absorbing state (non-ergodicity).** Averages lie when one bad outcome ends
  the game. Survival comes first.
- **Barbell.** Keep a large very-safe base and take small, bounded high-upside bets, and
  avoid the fragile middle.
- **Antifragility.** Slack and optionality let you benefit from shocks.

Sources: https://en.wikipedia.org/wiki/Antifragile_(book) ;
https://www.edge.org/response-detail/10199 ;
https://medium.com/nuggets-of-thought/nassim-nicholas-taleb-on-senecas-barbell-the-strategy-for-an-antifragile-life-13a6132c55ab

### Ramit Sethi and behavioural finance
- **Conscious Spending Plan.** Of take-home pay: fixed costs 50–60%, investments about 10%,
  savings goals 5–10%, guilt-free spending 20–35%. Spend extravagantly on what you
  love and cut mercilessly on what you don't. Automate first, then spend the rest
  without guilt.
  https://www.iwillteachyoutoberich.com/conscious-spending/
- **Mental accounting** (Thaler). People treat money differently by label, which is why
  Need/Want tags and budgets work as commitment devices.
  https://en.wikipedia.org/wiki/Mental_accounting
- **Pain of paying** (Prelec and Loewenstein, 1998, "The Red and the Black"). Paying hurts,
  and that pain helps self-control. Frictionless payments (UPI, cards) weaken it, which
  is why small impulse spends add up.
  https://pubsonline.informs.org/doi/10.1287/mksc.17.1.4 ; https://en.wikipedia.org/wiki/Pain_of_paying
- **Hedonic adaptation.** Pleasure from upgrades fades, so wants spending drifts upward
  without making anyone happier.
  https://en.wikipedia.org/wiki/Hedonic_treadmill
- **Present bias and pre-commitment.** Save More Tomorrow (Thaler and Benartzi, 2004)
  raised savings rates from 3.5% to 13.6% by committing future raises in advance. That
  is the case for "pay yourself first" and for saving part of each raise.
  https://www.journals.uchicago.edu/doi/10.1086/380085
- **Loss aversion** (Kahneman and Tversky). Losses feel about twice as strong as gains.
  So messages are framed as "kept" and "protected", never as shaming losses.
  https://en.wikipedia.org/wiki/Prospect_theory

### Evidence and norms used for thresholds
- **Savings rate and years to financial independence.** Assuming a 5% real return and a
  4% withdrawal rate (a 25× expenses target), years of work depend almost only on the
  savings rate. 50% gives about 17 years. Early Retirement Now shows that even with
  random returns, a 5-point change in savings rate outweighs a 3-point change in return.
  https://www.mrmoneymustache.com/2012/01/13/the-shockingly-simple-math-behind-early-retirement/ ;
  https://earlyretirementnow.com/2017/11/01/shockingly-simple-complicated-random-math-behind-early-retirement/
- **Emergency fund.** NISM (the SEBI-established institute) cites 3–6 months of household
  expenses as the common advice, with 6–12 months suggested post-COVID or for variable
  income. https://www.nism.ac.in/investor-education/save-for-emergencies
- **FOIR (Fixed Obligations to Income Ratio), India.** Lenders compare EMIs and fixed
  obligations to net monthly income. About 40–50% is the usual personal-loan ceiling,
  and above 50% approval is rare.
  https://www.bankbazaar.com/personal-loan/fixed-obligations-to-income-ratio-foir.html ;
  https://bankofbaroda.in/banking-mantra/loans-borrowings/articles/what-is-foir-and-how-is-it-calculated
- **Indian context.** EPF and PPF are long lock-in, tax-advantaged safe assets: good for
  compounding, poor for emergencies. FDs and liquid funds are the usual emergency
  parking. The 50/30/20 rule is commonly adapted in India to roughly 50 needs / 20–30
  wants / 20–30 invest, because there is no social-security safety net. Indian FIRE writers
  often use a 3–3.5% withdrawal rate (about 30×) because inflation is higher. The app
  therefore shows a conservative estimate next to the classic one.

---

## Part 2: Shared foundations (used by every algorithm)

### 2.1 Data available on device
| Symbol | Meaning | Source |
|---|---|---|
| `I[m]` | real income in month m (paise). **Excludes** `repayment` | `EntryKind.income` |
| `I_src[m][s]` | income by category or source (Salary, AU, …) | income `category` |
| `S[m]` | spent in month m | `EntryKind.expense` |
| `S_need[m]`, `S_want[m]` | spend split by the category's Need/Want tag | `categories.dart` |
| `S_cat[m][c]` | spend per category | expense `category` |
| `V[m]`, `V_cat[m][k]` | invested (principal) per month and per investment category | `EntryKind.investment` |
| `B[m][c]` | monthly budget per category | budgets |
| `d[t]` | daily spend on day t (non-bulk expense entries only) | expense entries |
| `R` | receivables: per person, open amount owed to you, `openSinceDay` | `Ledger` |
| `P` | payables: per person, open amount you owe, `openSinceDay` | `Ledger` |
| `firstInvestDay[m]` | earliest day-of-month with an investment entry in m | investment entries |

All money stays in **integer paise**. Ratios are computed as `double` only for
comparisons and display, rounded to whole basis points (`(x * 10000).round()`) before any
threshold test, so results are deterministic across devices.

### 2.2 Usable months (robust to missing data)
Logging gaps must never look like frugality. A month `m` is **usable** when:
1. it is a completed calendar month (the current month is used only where stated), **and**
2. `loggedDays[m] / daysInMonth[m] >= 0.6`, where a logged day has a non-bulk expense
   entry or is marked "no spend" (the app already tracks missed days), **and**
3. `I[m] > 0`.

Algorithms take the **last N usable months**. Missing months are skipped, never treated
as zero. When a window needs "recent vs prior", both halves must be complete or the
insight is not shown.

Helper averages:
```
avg(xs)    = sum(xs) / len(xs)           // integer division of paise, round half-up
median(xs) = middle value (mean of the two middles if even)
MAD(xs)    = median(|x - median(xs)|)
```

### 2.3 Category classification (one table in `categories.dart`, editable)
- Investment categories carry a **liquidity class**:
  - `liquid`: Emergency fund, FD, savings, liquid fund
  - `growth`: SIP / mutual fund, stocks, gold (sellable, but volatile)
  - `locked`: PPF, EPF, NPS
- Expense categories carry **Need/Want**, and an optional `isObligation` flag (EMI, loan
  repayment, rent if the user chooses). This flag drives FOIR.

### 2.4 Levels and tone
- `risk`: something that could end the game (Taleb's ruin, Munger's inversion). One
  sentence on the fact, one calm suggestion.
- `watch`: a slow drift worth noticing.
- `tip`: a neutral idea with no problem implied.
- `win`: celebrate money kept. Wealth is what you don't see.

Tone rules (Housel): state numbers, not verdicts. Never use "bad", "fail", "you should".
Prefer "kept", "protected", "steady". Every message carries the concrete number it is based
on, so the user can check it.

---

## Part 3: Algorithm specs

### A1. Savings Rate and Years-to-Freedom
**Principle:** Savings rate beats returns (Housel). The shockingly simple math (Mr Money
Mustache). Reasonable over rational: show a range, not false precision.
**Source:** https://www.mrmoneymustache.com/2012/01/13/the-shockingly-simple-math-behind-early-retirement/

**Inputs:** `I[m]`, `S[m]` for the last N = 3 usable months (min 2). `V_total` = all
investment principal ever logged (optional head start).

**Formula:**
```
inc   = sum(I[m]); spent = sum(S[m])
if inc == 0 or months < 2: hide
s = (inc - spent) / inc           // kept rate; investing counts as kept
if s <= 0:  level = risk, yearsToFI = ∞

annualSpend = spent / months * 12
annualSave  = (inc - spent) / months * 12
yearsToFI(r, mult):
    target = mult * annualSpend
    W0 = V_total                  // principal only, no market value (conservative)
    if W0 >= target: return 0
    // solve W0(1+r)^n + annualSave * ((1+r)^n - 1)/r = target for n
    n = ln((target*r + annualSave) / (W0*r + annualSave)) / ln(1+r)
classic      = yearsToFI(0.05, 25)   // MMM: 5% real, 4% withdrawal
conservative = yearsToFI(0.03, 30)   // Housel haircut + Indian ~3.3% withdrawal
```
With `W0 = 0` this reduces to `n = ln(1 + mult·r·(1−s)/s) / ln(1+r)`. Reference values:

| savings rate | classic (5%, 25×) | conservative (3%, 30×) |
|---|---|---|
| 10% | 51 y | 75 y |
| 20% | 37 y | 52 y |
| 30% | 28 y | 38 y |
| 40% | 22 y | 29 y |
| 50% | 17 y | 22 y |
| 60% | 12 y | 16 y |

**Sensitivity line:** also compute `yearsToFI` at `s + 0.05` and show the difference
("+5 points ≈ −X years"). This is the single most motivating fact in the MMM essay.

**Levels:** `s < 0` → risk. `0 ≤ s < 0.10` → watch. `0.10 ≤ s < 0.30` → tip.
`s ≥ 0.30` → win. Cap displayed years at 60 ("60+ years").

**Message templates:**
- win: "You kept {s}% of your income over the last {n} months. At this pace, freedom is
  roughly {classic}–{conservative} years away. Keeping 5 more points would bring it
  about {delta} years closer."
- watch: "{s}% of income was kept over {n} months. Small changes in this number move your
  freedom date more than any return can."
- risk: "Spending was {inr(spent−inc)} above income over {n} months. Nothing is being kept
  for later yet."

---

### A2. Freedom Runway (months of expenses covered)
**Principle:** Control over your time is money's highest dividend (Housel). Emergency fund
of 3–6 months (NISM). Ruin avoidance (Taleb).
**Source:** https://www.nism.ac.in/investor-education/save-for-emergencies

**Inputs:** investment principal by liquidity class (cumulative to date), net payables,
`S[m]` and `S_need[m]` for the last 3 usable months (min 2).

**Formula:**
```
liquid  = Σ V_cat[*][k] for k in liquid      // cumulative principal
growth  = Σ V_cat[*][k] for k in growth
netOwed = max(0, Σ P.open − Σ R.open where R.age <= 90 days)   // only recent receivables count
coreBuffer = max(0, liquid − netOwed)
needMonthly  = avg(S_need[m])                // bare-bones month
spendMonthly = avg(S[m])

coreRunway = coreBuffer / needMonthly        // the "lost my job" number
fullRunway = (coreBuffer + 0.7 * growth) / spendMonthly   // 30% haircut on volatile assets
if needMonthly == 0 or months < 2: hide
```
Locked assets (PPF/EPF) are excluded on purpose: they are for compounding, not for
emergencies.

**Levels (on coreRunway):** `< 1` → risk. `1–3` → watch. `3–6` → tip. `≥ 6` → win.
If income has a non-salary share above 30% (income from sources other than one named "Salary"),
or the top source is below 70% of income (see A8), raise the win bar to 9 months.
*(Amended after QA: a 100% "Business" income is non-salary and gets the 9-month bar.)*

**Messages:**
- win: "Your safe money covers {coreRunway} months of essentials. That is time you own:
  room to say no, change jobs, or wait out a bad patch."
- tip: "{coreRunway} months of essentials are covered. Each extra {inr(needMonthly)} in the
  emergency fund adds one more month."
- risk: "Your safe buffer covers less than a month of essentials ({inr(coreBuffer)} vs
  {inr(needMonthly)}/month). Building this first protects everything else."

---

### A3. Room-for-Error Score (0–100)
**Principle:** Margin of safety (Housel, Buffett, Graham). Avoid ruin (Taleb). Invert
(Munger).
**Sources:** https://grahammann.net/book-notes/the-psychology-of-money-morgan-housel ;
https://www.berkshirehathaway.com/letters/letters.html

**Inputs:** `coreRunway` (A2), `s` (A1), `debtLoad` (A10), `topShare` (A8).

**Formula:**
```
runwayPts  = 45 * clamp(coreRunway / 6, 0, 1)
savingsPts = 25 * clamp(s / 0.20, 0, 1)        // 20% kept = full slack
debtPts    = 20 * (1 − clamp(debtLoad / 0.5, 0, 1))   // debtLoad = payables ÷ monthly income (A10)
incomePts  = 10 * (topShare >= 0.95 ? 0.6 : 1.0)      // a single source is normal for salaried; slight discount only
score = round(runwayPts + savingsPts + debtPts + incomePts)
```
If A2 is hidden, the score is hidden (runway is the core input). Show the component bars
so the score is transparent.

**Levels:** `< 40` → risk. `40–64` → watch. `65–84` → tip. `≥ 85` → win.

**Messages:**
- "Room for error: {score}/100. Runway gives {runwayPts}, savings {savingsPts}, low debt
  {debtPts}, income {incomePts}. The weakest link is {lowest component}." (Housel:
  "the more things that must go right, the more fragile you are.")

---

### A4. Lifestyle Creep
**Principle:** Avoid lifestyle inflation (Naval). Income minus ego (Housel). Save More
Tomorrow: commit raises before they are spent (Thaler and Benartzi).
**Sources:** https://nav.al/rich ; https://www.journals.uchicago.edu/doi/10.1086/380085

**Inputs:** `I[m]`, `S[m]` for the last 6 usable months (min 4 → split 2+2; ideal 3+3).
`S[m]` here **excludes tail-event days**: a single day whose spend is ≥ 10% of that month's
income and ≥ 3× the month's median logged day, with Need spend ≥ 50% of it (a hospital bill,
an urgent repair). One-off shocks are not lifestyle. *(Amended after QA: an ₹18k hospital day
read as +12% creep and cost ~4 score points.)*

**Formula:**
```
k = floor(months / 2)
prior  = oldest k usable months; recent = newest k
Ip = avg(I over prior); Ir = avg(I over recent)
Sp = avg(S over prior); Sr = avg(S over recent)
gI = (Ir − Ip) / Ip ; gS = (Sr − Sp) / Sp      // hide if Ip==0 or Sp==0
creepGap = gS − gI                              // percentage points
absorption = (Ir > Ip) ? (Sr − Sp) / (Ir − Ip) : null  // share of a raise that was spent
```
**Levels:**
- risk: `gS ≥ 0.15` and `creepGap ≥ 0.10` (spending growing much faster than income)
- watch: `gS ≥ 0.08` and `creepGap ≥ 0.05`, or `absorption ≥ 0.8`
- win: `gI ≥ 0.05` and `absorption ≤ 0.5` (handled in A6 Enough, to avoid duplicates)
- else: hide

Minimum effect: also require `Sr − Sp ≥ ₹1,000/month` so noise in small numbers does not
trigger anything.

**Messages:**
- watch: "Monthly spending rose {gS}% over the last {k} months while income moved {gI}%.
  Nothing wrong with that by itself. Just check it was a choice, not a drift."
- risk: "Spending is growing {creepGap} points faster than income ({inr(Sp)} → {inr(Sr)}
  per month). If that continues, the gap closes your savings rate within about
  {monthsToZero} months."
  where `monthsToZero = (Ir − Sr) / ((Sr − Sp)/k)` when positive. Hide the clause otherwise.

---

### A5. Wants Drift (hedonic adaptation)
**Principle:** Hedonic treadmill: upgrades become the new normal. Conscious spending
(Ramit): spend big on what you love and cut what you don't.
**Sources:** https://en.wikipedia.org/wiki/Hedonic_treadmill ;
https://www.iwillteachyoutoberich.com/conscious-spending/

**Inputs:** `S_want[m]`, `S[m]`, `I[m]`, `S_cat[m][c]`, `B[m][c]` for the last 6 usable
months (min 4).

**Formula:**
```
wantShare[m] = S_want[m] / S[m]
baseline = median(wantShare over all but the last 2 usable months)
recent   = avg(wantShare over the last 2 usable months)
drift    = recent − baseline                    // in points
wantsOfIncome = avg(S_want over recent) / avg(I over recent)

// category-level "new normal": a Want category over budget 3 usable months in a row
newNormal = [c | c is Want and S_cat[m][c] > B[m][c] > 0 for the last 3 usable months]
```
**Levels:**
- watch: `drift ≥ 0.05`, or `newNormal` is non-empty
- risk: `drift ≥ 0.10` and `wantsOfIncome ≥ 0.35`
- win: `drift ≤ −0.05` and `s` did not fall (the user trimmed wants on purpose)
- tip: `newNormal` non-empty but `s ≥ 0.20` → suggest raising the budget consciously
  instead (Ramit: guilt-free spending is fine when it is planned)

**Messages:**
- watch: "Wants were {recent}% of spending recently, up from a usual {baseline}%. New
  comforts quickly feel normal. Worth asking which ones still feel special."
- tip: "{c} has been over budget 3 months running. If you love it, raise the limit on
  purpose. If you don't, it's an easy cut."
- win: "Wants fell from {baseline}% to {recent}% of spending, and you kept more. That's
  money quietly turning into freedom."

---

### A6. The "Enough" Check
**Principle:** "The hardest financial skill is getting the goalpost to stop moving."
(Housel)
**Source:** https://grahammann.net/book-notes/the-psychology-of-money-morgan-housel

**Inputs:** `I[m]`, `S[m]` for the last 6 usable months (min 4).

**Formula:**
```
cvSpend = stdev(S[m]) / avg(S[m])                     // spending stability
gI, gS, absorption from A4 (same split)
raiseRetained = (absorption == null) ? null : 1 − absorption

enough = gI ≥ 0.05 && gS ≤ 0.05 && cvSpend ≤ 0.20     // income rose, lifestyle held steady
stableNoRaise = gI < 0.05 && |gS| ≤ 0.05 && cvSpend ≤ 0.15
```
**Levels:** `enough` → win. `stableNoRaise` → tip (a quieter win). If `gI ≥ 0.05` and
`raiseRetained < 0.5`, A4 reports it, so A6 stays silent (no double messages).

**Messages:**
- win: "Income rose {gI}% but your spending stayed within {gS}%. You kept
  {raiseRetained}% of the increase. That's what 'enough' looks like."
- tip: "Your monthly spending has been steady (±{cvSpend}%) for {n} months. A steady
  baseline is what makes a raise powerful when it comes."

---

### A7. Impulse Days and Spending Volatility
**Principle:** Pain of paying. Frictionless payments make small spends easy (Prelec and
Loewenstein). Present bias. Tail events dominate totals (Housel).
**Sources:** https://pubsonline.informs.org/doi/10.1287/mksc.17.1.4 ;
https://en.wikipedia.org/wiki/Pain_of_paying

**Inputs:** daily series `d[t]` for the last 60 days (current month included), counting
only **logged** days and **non-bulk** expenses. Optionally exclude obligation categories
(rent, EMI), which are planned rather than impulsive.

**Formula:**
```
xs = [d[t] for logged days t]      // zero-spend logged days included
if len(xs) < 20: hide
med = median(xs)
mad = MAD(xs) * 1.4826             // robust stdev
floor = max(₹500, 0.02 * avg monthly income)   // ignore trivia
thr = (mad > 0) ? med + 3*mad : 3*med
thr = max(thr, 2*med, floor)
impulse = [t | d[t] > thr]
impulseShare = Σ d[impulse] / Σ xs
weekly = 7-day sums; cvWeek = stdev(weekly)/avg(weekly)
wantFraction(t) = Want spend on t / d[t]
```
Report impulse days where `wantFraction ≥ 0.5`. Days dominated by Needs (medical, a
repair) are treated as **tail events**, not impulses, and get a separate neutral line.

**Levels:**
- watch: `len(impulse) ≥ 3` and `impulseShare ≥ 0.25`
- tip: 1–2 impulse days, or `cvWeek ≥ 0.6`
- win: `len(impulse) == 0` and `cvWeek ≤ 0.35` over ≥ 30 logged days

**Messages:**
- watch: "{k} days in the last 60 made up {impulseShare}% of your spending, mostly on
  {top want category}. A day's pause before big wants often settles the urge."
- tip (Need-driven): "{date} was a large essentials day ({inr}). Spikes like this are why
  a buffer exists."
- win: "No outsized spending days in {n} logged days. Steady, quiet spending."

---

### A8. Income Concentration
**Principle:** Single-point-of-failure risk (Taleb). Specific knowledge, leverage and
productizing yourself (Naval). Diversification.
**Source:** https://nav.al/rich

**Inputs:** `I_src[m][s]` for the last 6 usable months (min 3). Repayments are excluded.

**Formula:**
```
tot[s] = Σ_m I_src[m][s];  T = Σ tot
share[s] = tot[s] / T
HHI = Σ share[s]^2               // 1.0 = one source; 0.5 = two equal sources
topShare = max share
effectiveSources = 1 / HHI
// trend of non-primary income (side income growth)
sideRecent = Σ non-top sources over last 3 usable months; sidePrior = previous 3
// coverage: does the primary source alone cover needs plus planned investing?
covers = avg(top-source income/month) ≥ avg(S_need) + avg(V)
// volatility of the secondary source
cvSide = stdev(monthly side income) / avg(side income)
```
**Levels:**
- risk: `topShare < 0.7` **and** the volatile part is needed, i.e. `!covers` and the
  non-salary source has `cvSide ≥ 0.5` (your essentials depend on irregular money)
- watch: `topShare < 0.7` and `!covers`
- tip: `topShare ≥ 0.95` for 6 months: a calm, optional nudge toward a second engine
- win: `sideRecent > sidePrior * 1.2` and `sideRecent ≥ 5%` of income (a growing second engine)

**Messages:**
- tip: "All your income comes from {top}. That's normal for a salaried job. A small second
  source, even ₹{x}/month, is one more leg to stand on."
- watch: "{top} alone ({inr}) doesn't cover essentials plus investing ({inr}). Part of your
  plan rests on {side}, which varies month to month."
- win: "{side} grew to {share}% of your income. Income you build yourself is the kind that
  compounds."

---

### A9. Pay-Yourself-First Consistency and Streak
**Principle:** Pay yourself first and automate (Ramit, Bogle). Present bias and
pre-commitment (Thaler and Benartzi). Housel: saving needs no goal, just a habit.
**Sources:** https://www.iwillteachyoutoberich.com/conscious-spending/ ;
https://www.journals.uchicago.edu/doi/10.1086/380085

**Inputs:** investment entries by day for the last 12 months. `investGoal` (the existing
setting; if absent use 10% of `avg(I)`). A user setting `payday` (default day 1). Because
salary is bulk-split daily in this app, income timing cannot be read from entries.

**Formula:**
```
window = payday .. payday + 6 (clamped to month length)   // first week after pay
early[m] = Σ V on days in window of month m
PYF[m]   = early[m] ≥ 0.5 * goal                          // at least half the goal, early
// current month: PYF if satisfied; "pending" if today < window end; else false
streak = consecutive PYF months ending at the latest decided month (pending does not break it)
rate6  = count(PYF over last 6 decided months) / 6         // decided months only
medianFirstDay = median(firstInvestDay[m] over last 6 months with V>0)
```
**Levels:**
- win: `streak ≥ 3`
- tip: `rate6 ≥ 0.5` but the streak was just broken ("restart this month")
- watch: `rate6 < 0.5` and median first-invest day ≥ 20 (investing from leftovers)
- hide: fewer than 2 months with any investment

**Messages:**
- win: "{streak} months in a row you invested first, within a week of payday. You're
  paying yourself before anyone else."
- watch: "Most months the investment happens around day {medianFirstDay}, from what's
  left. Moving it to payday makes it automatic and painless."
- tip: "You paid yourself first in {rate6×6} of the last 6 months. This month is a good
  one to restart the streak."

---

### A10. Debt and People-Ledger Pressure (payables, receivables, FOIR)
**Principle:** Avoid debt and leverage (Buffett). Invert: what could ruin me? (Munger).
FOIR ≤ 40–50% (Indian lending norm). Pain-of-paying debt aversion (Prelec and
Loewenstein).
**Sources:** https://www.bankbazaar.com/personal-loan/fixed-obligations-to-income-ratio-foir.html ;
https://www.berkshirehathaway.com/letters/letters.html

**Inputs:** open payables and receivables per person with `openSinceDay`. Monthly spend
in `isObligation` categories (EMI, loan). `I[m]` for the last 3 usable months.

**Formula:**
```
mInc  = avg(I over last 3 usable months)   // hide if 0
FOIR  = avg(obligation spend per month) / mInc
payTotal = Σ P.open;  debtLoad = payTotal / mInc        // months of income owed
oldestPayableDays = max(today − P.openSinceDay)
recTotal = Σ R.open;  recLoad = recTotal / mInc
recAged  = Σ R.open where age > 90 days                 // money at risk of becoming a gift
```
**Levels:**
- risk: `FOIR ≥ 0.50`, or `debtLoad ≥ 1.0`, or (`payTotal > liquid` and
  `oldestPayableDays > 60`) *(amended after QA: coreBuffer already subtracts what you owe,
  so comparing against it counted the debt twice)*
- watch: `FOIR ≥ 0.40`, or `debtLoad ≥ 0.3`, or `recLoad ≥ 0.5`, or `recAged > 0`
- win: `payTotal == 0` and `FOIR < 0.20` (show at most once a month)

The existing rule "{name} owes you for N days" (≥ 30 days) stays as the per-person detail.
A10 adds the totals view.

**Messages:**
- risk: "Fixed obligations take {FOIR}% of income. Banks treat 50% as the ceiling. Clearing
  the smallest one first frees room fastest."
- watch (payables): "You owe {inr(payTotal)}, about {debtLoad×30} days of income, oldest
  {oldestPayableDays} days. Settling it removes a quiet weight."
- watch (receivables): "{inr(recTotal)} is with friends, {inr(recAged)} of it for over 3
  months. Lend only what you'd be fine never seeing again."
- win: "No debts and low fixed obligations. Nobody else has a claim on your next salary."

---

### A11. Compounding Consistency (uninterrupted months)
**Principle:** "The first rule of compounding: never interrupt it unnecessarily."
(Munger). Compounding needs time (Housel). Stay the course (Bogle).
**Sources:** https://matt-rickard.com/on-compounding ;
https://www.bogleheads.org/wiki/Bogleheads%C2%AE_investment_philosophy

**Inputs:** `V[m]` for every calendar month since the first investment (calendar months,
**not** only usable months: investing is independent of expense logging).

**Formula:**
```
months = calendar months from first investment month to last completed month
active[m] = V[m] > 0
currentRun = consecutive active months ending at the last completed month
            (+1 if the current month already has V > 0)
longestRun = max consecutive active
interruptions = count of runs of ≥1 inactive month between active months
consistency = count(active) / len(months)
cvAmount = stdev(V[m] for active m) / avg(...)   // regularity of the amount
// effect of time (illustrative, principal only): years invested so far
yearsInvested = len(months) / 12
```
Optional Housel illustration, no prices: "at the same monthly amount, year 20 adds more
than years 1–10 combined at 8% nominal". This is shown as a fixed educational line, not
computed from market data.

**Levels:**
- win: `currentRun ≥ 6`, or `currentRun == longestRun ≥ 3`
- watch: last completed month inactive and `longestRun ≥ 3` (a run was interrupted)
- tip: `consistency ≥ 0.75` but `cvAmount ≥ 0.6` (regular, but the amount is lumpy)
- hide: fewer than 3 months since first investment

**Messages:**
- win: "{currentRun} months of uninterrupted investing. Compounding is slow at first and
  then surprisingly fast. The only job is not to stop."
- watch: "Investing paused last month after a {longestRun}-month run. One small amount this
  month keeps the chain alive."
- tip: "You invest most months, but amounts swing a lot. A fixed SIP amount, even a smaller
  one, makes it automatic."

---

### A12. Conscious Spending Split (Need / Want / Kept)
**Principle:** Ramit Sethi's Conscious Spending Plan (fixed 50–60%, invest + save
15–20%, guilt-free 20–35%), and the Indian 50/30/20 adaptation. Mental accounting used
as a tool.
**Source:** https://www.iwillteachyoutoberich.com/conscious-spending/

**Inputs:** `I`, `S_need`, `S_want`, `V` summed over the last 3 usable months (min 2).

**Formula:**
```
needPct = ΣS_need / ΣI;  wantPct = ΣS_want / ΣI;  keptPct = (ΣI − ΣS) / ΣI
investedPct = ΣV / ΣI     // the deliberate part of "kept"
idle = keptPct − investedPct    // kept but not invested (cash sitting)
checks:
  needs  ok if needPct ≤ 0.60
  wants  ok if 0.20 ≤ wantPct ≤ 0.35 (below 0.10 → tip: "allow yourself some joy")
  kept   ok if keptPct ≥ 0.20
  idle   tip if idle ≥ 0.15 and coreRunway ≥ 6 (surplus cash beyond the buffer)
```
**Levels:**
- watch: `needPct > 0.70` (fixed costs leave little room; the big wins are rent and transport)
- tip: any single check out of range
- win: all checks in range

**Messages:**
- win: "Needs {needPct}%, wants {wantPct}%, kept {keptPct}%. A balanced split, with room to
  enjoy today and build tomorrow."
- tip (idle): "{idle}% of income was kept but not invested, and your emergency fund is
  already full. That cash could join the compounding."
- tip (wants low): "Wants are only {wantPct}% of income. Saving is great, but guilt-free
  spending on what you love is part of a rich life too."
- watch: "Essentials take {needPct}% of income. Most of the room comes from the big three
  (housing, transport, food), not the small stuff."

---

### A13. Barbell Balance (safe base before bets)
**Principle:** Taleb's barbell: a big safe base plus small bounded risks. Margin of safety
(Buffett). Low-cost, steady equity (Bogle). Circle of competence (Munger).
**Sources:** https://en.wikipedia.org/wiki/Antifragile_(book) ;
https://www.bogleheads.org/wiki/Bogleheads%C2%AE_investment_philosophy

**Inputs:** cumulative investment principal by class: `liquid`, `growth`, `locked`, and
by category (for concentration). `coreRunway` from A2.

**Formula:**
```
total = liquid + growth + locked;  hide if total == 0 or fewer than 2 investment months
safeShare   = (liquid + locked) / total
growthShare = growth / total
catHHI      = Σ (principal_k / total)^2 over investment categories
topCat, topCatShare
order rule: is growth being added while coreRunway < 3?
            growthLast3 = Σ V_cat growth over the last 3 months
```
**Levels:**
- watch: `coreRunway < 3` and `growthLast3 > 0` and `liquidLast3 == 0`
  ("bets before the base": the barbell is missing its safe end)
- tip: `topCatShare ≥ 0.8` and `total ≥ 6 × needMonthly` (all eggs in one category)
- tip: `growthShare < 0.2` and `coreRunway ≥ 6` and investing for ≥ 12 months
  (an overly safe barbell; long horizons need some ownership, per Naval and Bogle)
- win: `coreRunway ≥ 6` and `0.3 ≤ growthShare ≤ 0.8`

**Messages:**
- watch: "Recent investing went into {growth cats}, while the emergency fund covers
  {coreRunway} months. A safe base first means you'll never have to sell growth at a bad
  time."
- tip: "{topCatShare}% of everything invested is in {topCat}. Spreading across a couple of
  categories lowers the chance one surprise matters too much."
- win: "A safe base of {coreRunway} months with {growthShare}% in growth: protected on
  one side, compounding on the other."

---

### A14. Wealth Mindset Score (0–100, composite)
**Principle:** Reasonable over rational (Housel). One calm, transparent number that
rewards habits, not market luck. It uses no returns and no prices.

**Sub-scores (each 0–100):**
| Component | Weight | Mapping |
|---|---|---|
| Savings rate (A1) | 20 | `100 * clamp(s / 0.30, 0, 1)` (30% kept = full marks; ≤0 → 0) |
| Room for error (A3) | 20 | A3 score directly |
| Pay-yourself-first (A9) | 10 | `100 * rate6` |
| Compounding consistency (A11) | 10 | `100 * (0.6*consistency + 0.4*clamp(currentRun/12,0,1))` |
| Lifestyle discipline (A4 + A6) | 15 | `100 * clamp(1 − max(0, creepGap)/0.15, 0, 1)`; if a raise happened, average with `100*clamp(raiseRetained,0,1)` |
| Spending awareness (A5 + A7) | 10 | `100 − 40*clamp(drift/0.10,0,1) − 60*clamp(impulseShare/0.40,0,1)` (floor 0) |
| Debt freedom (A10) | 10 | `100 * (1 − clamp(max(FOIR/0.5, debtLoad/1.0), 0, 1))` |
| Income resilience (A8) | 5 | `100` if `covers`; `60` if a single source; `40` if `!covers` and volatile |

Weights total 100. Savings rate and room for error get the most weight because Housel and
Taleb both rank survival and savings above everything else.

**Computation:**
```
avail = components whose algorithm produced a value (not hidden)
if Σ weight(avail) < 60: hide the score; show "Keep logging, score appears after {x} more months"
score = round( Σ w_i * sub_i / Σ w_i over avail )
band: 0–39 "Building the base" (risk) · 40–59 "Finding footing" (watch)
      60–79 "Steady" (tip) · 80–100 "Compounding quietly" (win)
delta = score − score computed the same way at last month-end (store one int per month)
```
Show the breakdown as bars, and **name the one component with the highest
`w_i * (100 − sub_i)`**. That is the single biggest lever, and the message points only there.

**Message:**
"Wealth mindset: {score}/100, {band}. {delta>0 ? 'Up ' + delta + ' since last month.' : ''}
Your strongest habit is {best}. The biggest lever right now is {lever}."

**Guard rails:** the score never uses portfolio value. It is recomputed only at month-end
(plus a provisional view for the current month), so it does not wobble day to day.
Missing components are renormalised and never counted as zero, which keeps it robust to
missing months.

---

## Part 4: Ordering and de-duplication in the Insights feed

1. **Risk first** (invert: avoid ruin before optimising): A2 risk, A10 risk, A1 risk.
2. Then watch, tip, win. At most **5 insights** at a time, with at most one per algorithm.
3. Suppress overlaps:
   - A4 and A6 share the raise maths. Show only one.
   - A3 subsumes A2 when both are in the same level. Show A2's concrete months and use A3
     only in the score card.
   - A10's per-person line replaces the existing "owes you" rule only when more than 3
     people qualify.
4. Hysteresis: once shown, an insight stays until its metric crosses back by a margin
   (for example, runway must rise 0.5 month above a band edge to change level). This
   prevents flicker.

---

## Part 4b: Month money signals (v1.9)

Added after a real month: income ₹29,850, spent ₹22,198, invested ₹7,500, cash left ₹151
(0.5%). The app showed "Kept 26%" (investment counted as kept) and a savings-rate win, so the
user felt fine with ₹151 for 12 days. These rules keep **invested** and **cash left** apart and
warn early. Research notes (2026-12, sources linked):
- Liquid savings is the variable most closely correlated with financial well-being (CFPB
  research, correlation only): https://www.aspeninstitute.org/blog-posts/five-lessons-about-financial-well-being/ ;
  https://files.consumerfinance.gov/f/documents/cfpb_mem_emergency-savings-financial-security_report_2022-3.pdf
- 50/30/20 (Warren and Tyagi, 2005): savings and investing together 20%.
- Alert fatigue: ~10% of users turn notifications off at 1 push a week, ~37% at 2–5
  (Localytics 2017, self-reported). Keep finance alerts to a handful a month.
- Overdraft text alerts reduced overdrafts (Grubb et al.); narrow alerts can shift costs
  elsewhere (Medina, RFS 2021). Alerts work, but only with a clear action.
- Ostrich effect: people check money less after bad news (Karlsson, Loewenstein and Seppi).
  So wording is neutral, factual and gives one action.
- About 75% of 276 Indian respondents said UPI makes them spend more (arXiv 2401.09937,
  self-reported): pain of paying.
The 10% buffer, the 1.15 pace trigger and the other cut-offs below are design choices, not
published standards.

### M1. Expected income E
`E = income logged this month`, unless it is under **50%** of the usual (median income of the
last 3 months with income > 0): then the salary is taken as not in yet and `E = usual`. No
history: E = this month. (Research suggested max(this month, median); that overstates E in a
genuinely lower month. A plain "this month" made a ₹50 cashback logged before salary set a ₹35
limit and fire a false 100% alert, found in review.) Bulk-split salary is already the full month.
No income at all: no auto limit.

### M2. Auto spending limit (only when no category budgets exist; Settings toggle, default on)
`Limit = E − max(invest goal, invested this month, 20%·E) − 10%·E`, floored at 0.
Pay yourself first, then keep a 10% cash buffer. With no investment that is 70% of E.
Example: 29,850 − 7,500 − 2,985 = ₹19,365. When category budgets exist, they are the limit
and M2 is not used.

### M3. Cash left
`Left = income − spent − invested` for the month. Shown on Home instead of "Kept %", with its
share of income. Signal (`cash_left`): current month, days left ≥ 1, income > 0:
- **risk** when Left < 5% of E (Left ≤ 0 included);
- **watch** when Left < 10% of E.
Body: rupees left, days left, rupees per day, and that the investment is separate.

### M4. Spending pace (`spend_pace`)
Day `d` = today, `D` = days in the month. Bulk-split expenses are already booked for the whole
month, so only manual spend is projected: `projected = bulkSpent + manualSpent ÷ d × D`.
`pace = spentToDate ÷ (Limit × d ÷ D)`, where `spentToDate` = manual spend + bulk splits booked
up to today (rent split over the month is not "spent" on future days). Needs a limit (M2 or budgets), d ≥ 5, current month.
- **risk** when projected > Limit + 10%·E (month ends below zero cash);
- **watch** when pace ≥ 1.15 or projected > Limit.

### M5. Spending share of income (`spend_share`)
`spent ÷ E > 70%` → **watch** (50/30/20 needs + wants, with the buffer above). Skipped when
`cash_left` already fired at risk (same message).

### M6. Spend alerts (push notifications, Settings toggle, default on)
Thresholds of `spent ÷ Limit`: **50%, 75%, 90%, 100%** (98% was asked for; 100% replaces it so
the last alert marks the limit itself and 98/100 don't fire back to back).
- Each threshold fires once per month. Crossing several at once fires only the highest.
- The limit is stored with the level. If the limit rises (salary logged, budgets added), the
  thresholds spend is now below open again.
- The 50% alert is pushed only when pace > 1.0 (early in the month it matters; on day 25 it
  doesn't). Otherwise it is marked as fired silently.
- One "ahead of pace" alert when pace ≥ 1.15 and spent is between 25% and 90% of the limit, at
  most once in 7 days (past 90% the threshold alerts already say it).
- At most one push per day. Checked when entries change (the app is offline; there is no
  background job), current month only.

### M7. Insights headline (v1.10, also Home's "Safe to spend" card)
One sentence answering "how much can I spend each day?". Pure function of the month summary
(`lib/models/month_headline.dart`). Per-day amounts round down; days = days after today, at
least 1.
- **Current month.** `limit per day` = max(limit − spent, 0) ÷ days when a limit exists (budgets,
  else the M2 auto limit). `cash per day` = max(cash left, 0) ÷ days when income is logged and
  is not partial (M1: not under half the usual). Neither: "Add this month's income to see what you
  can spend". Otherwise take the **lower** of the two (tie: cash, it is real money):
  - above zero: "About ₹X a day for N days", labelled from your cash left / budget / auto limit;
  - zero, from the limit: "Spending has passed your budget (auto limit) by ₹(spent − limit)",
    second line "About ₹Y a day of cash for N days" when cash is known;
  - zero, from cash: "Spending and investing passed income by ₹(−left)", or "No cash left from
    this month's income" when left is exactly zero.
- **Past month.** "₹X was left in cash at month end", or "Spending and investing ran past
  income by ₹X".
- **Colour (one rule, also the Home "Left" tile):** red when cash left < 5% of planned income
  (zero or negative included), amber under 10%, neutral otherwise; neutral with no or partial
  income. A passed limit changes the words, never the colour.

On the Insights "This month" tab the headline, four numbers (income, spent, invested, left) and
the top five categories come first; the ranked feed (Part 4, at most 5) moves to a "This month in
detail" page behind one "More (N)" row.

### Ordering
M3, M4, M5 rank before every other rule of the same level (liquidity first, then overspending),
then Part 4 applies (risk first, at most 5).

## Part 4c: Comparisons, base-number fixes and goal pace (v1.12)

Approved design: claude.ai artifact "Insights P0 and P1" (2026-12-26). Review that led to it:
`docs/research/insights_review_2026-12.md` (analytics skills: "no KPI without a comparison",
"say within normal range unless a move is real", "titles state the finding").

### P0. Base numbers
- **Cash and investing apart.** Nowhere shows a single "kept" or "savings rate" that adds
  investment to cash. Trends shows **Invested %** = invested ÷ income and **Cash left %** = (income −
  spent − invested) ÷ income. Budgets 50/30/20 shows four parts: Needs (aim ≤ 50%), Wants (aim
  ≤ 30%), Invested (aim ≥ 20%), Cash left (M3 tone: risk under 5%, watch under 10%). The old
  "You saved or invested X%" win now needs invested ≥ 20% **and** cash left ≥ 10%.
- **Income concentration title** names the share it measures: "{second} brings X% of your
  income" (X = second source ÷ income). Body unchanged.
- **One emergency number.** The Invest card shows A2: coreBuffer against 6 × needMonthly
  ("Liquid savings cover N months"), hidden target until A2 is available (2 usable months).
  The category named "Emergency fund" is no longer special.
- **Untagged spend.** Current-month expense in category "Unknown" (bank mail) plus pending UPI
  payments. Shown as one line with "Tag now" when > 0. Still counted as spent (conservative).

### C1. Usual and like-for-like (the "vs usual" chip)
- History = the last **6** complete months before the viewed month that have at least one entry
  (fewer than **3** → "Not enough months yet", no chip).
- Like for like: when the viewed month is the current month at day d, each history month is cut
  to its first min(d, its length) days. A past month is compared whole.
- `usual = median(history)`, `swing = 1.4826 × median(|x − usual|)` (MAD).
- Flag only when `|value − usual| > max(1.5 × swing, 10% of usual, ₹500)`. Otherwise the chip
  says "Usual". Above / below are said in words ("↑ ₹1,900 above usual"), never colour alone.
- Applied to: income, spent, invested, cash left (the This month tiles on Trends at 1 month)
  and each spending category.

C1 history = the last 6 earlier months that have any entry, looking back up to 12 months.

### C2. What moved
When spent is flagged above usual (C1), name the categories whose own increase over their usual
is largest, at most 2, each with its share of all category increases (`increase_cat ÷ Σ positive
increases`), only those ≥ 15%. (Not `÷ (spent − usual)`: when other categories fall, one rise can be
more than the whole net rise and would read as "111% of rise".) Title: "Spending is ₹X above your usual for d days" (past
month: "… for {month}").

### C3. Periods (Trends chips 3 and 6 months)
Chips here read "↑ ₹X vs the n months before" / "About the same", never "usual". An earlier total
of 0 or below still compares (bar uses |earlier|). Trends tiles show the same cut numbers the chips
compare. "Rising N months in a row" does not count a rise from 0.
Period = the n months ending at the viewed month; compared with the n months before it, where the
last month of both periods is cut to the same d days (C1). Every month of the earlier period must
have entries, else "Not enough months yet". Flag when the difference is over
max(10% of the earlier period, ₹500 × n). The category card uses the same period. Each category
shows its last 6 months as mini bars (the current month to date last) and "Rising N months in a
row" when the last N ≥ 3 complete months each rose, else "Steady" or the C1 chip.

### C4. Finding titles
Card titles state the finding instead of naming the card: "Food took 37% of spending"
(largest category ÷ spent), "Of ₹X, ₹Y is still cash".

### G1. Goal pace
- **On-track line** per target: `expected = target × elapsed ÷ total days` (start → target date,
  capped at target), rounded to ₹1 (rupees) or 0.01 g (grams) so it reads as a plain number.
  `pace = have − expected`. Behind when pace < 0 and the target is not
  reached; the goal is "Behind" when any target is behind by more than 2% of its target.
- **Likely finish** (needs ≥ 61 days since start and have > 0): at `rate = have ÷ months since
  start`. Range from the fastest and slowest of the last 3 complete months' linked amounts, using
  only months that begin on or after the start date; no upper end when the slowest month is 0.
  Kept so earliest ≤ likely ≤ latest.
- **Worst goal first**: goals are ordered by how far the furthest-behind target is, as a share
  of that target.
- **Goals need ₹X a month** = Σ per-month need (Part 2 of goals: remaining ÷ whole months left) of
  rupee targets of active goals; gram targets listed apart (no gold price yet).
  **You linked** = average of investments linked to any goal over the last 3 complete months;
  **Not linked** = average of all investments over those months − linked.
- Shown on Insights → This month as one card (worst goal first) and a "Goal pace" page.

---

## Part 5: Mapping table

| # | Algorithm | Thinker(s) | Principle | Key threshold(s) | Primary source |
|---|---|---|---|---|---|
| A1 | Savings rate and years-to-freedom | Housel; Mr Money Mustache; ERN | Savings rate > returns; shockingly simple math | 10% / 30% kept; 5%·25× and 3%·30× | mrmoneymustache.com/2012/01/13/the-shockingly-simple-math-behind-early-retirement/ |
| A2 | Freedom runway | Housel; Taleb; NISM | Freedom = control of time; ruin avoidance; 3–6 month buffer | 1 / 3 / 6 months of Needs | nism.ac.in/investor-education/save-for-emergencies |
| A3 | Room-for-error score | Housel; Buffett/Graham; Munger | Margin of safety; invert | 40 / 65 / 85 | grahammann.net/book-notes/the-psychology-of-money-morgan-housel |
| A4 | Lifestyle creep | Naval; Housel; Thaler and Benartzi | Avoid lifestyle inflation; income minus ego; commit raises | gS ≥ 8–15% and gap ≥ 5–10 pts; absorption ≥ 80% | nav.al/rich |
| A5 | Wants drift | Hedonic adaptation research; Ramit Sethi | Hedonic treadmill; conscious spending | drift ≥ 5 / 10 pts; 3 months over budget | en.wikipedia.org/wiki/Hedonic_treadmill |
| A6 | "Enough" check | Housel | Stop moving the goalpost | income +5%, spend ≤ +5%, CV ≤ 20% | grahammann.net/book-notes/the-psychology-of-money-morgan-housel |
| A7 | Impulse days and volatility | Prelec and Loewenstein; Housel | Pain of paying; present bias; tails drive outcomes | median + 3·MAD; ≥ 3 days and ≥ 25% share | pubsonline.informs.org/doi/10.1287/mksc.17.1.4 |
| A8 | Income concentration | Taleb; Naval | No single point of failure; productize yourself | top share 70% / 95%; coverage test | nav.al/rich |
| A9 | Pay-yourself-first and streak | Ramit Sethi; Bogle; Thaler and Benartzi | Automate first; pre-commitment | ≥ 50% of goal within 7 days of payday; streak ≥ 3 | journals.uchicago.edu/doi/10.1086/380085 |
| A10 | Debt and people-ledger pressure | Buffett; Munger; Indian FOIR | Avoid leverage; invert | FOIR 40% / 50%; debt ≥ 0.3 / 1.0 months of income; receivable > 90 days | bankbazaar.com/personal-loan/fixed-obligations-to-income-ratio-foir.html |
| A11 | Compounding consistency | Munger; Housel; Bogle | Never interrupt compounding; stay the course | run ≥ 6; interruption after a ≥ 3-month run | matt-rickard.com/on-compounding |
| A12 | Conscious spending split | Ramit Sethi; 50/30/20 (India) | Conscious spending; mental accounting | needs ≤ 60%, wants 20–35%, kept ≥ 20% | iwillteachyoutoberich.com/conscious-spending/ |
| A13 | Barbell balance | Taleb; Buffett; Bogle; Naval | Barbell; margin of safety; ownership | safe base ≥ 3–6 months before growth; top category ≥ 80% | en.wikipedia.org/wiki/Antifragile_(book) |
| A14 | Wealth Mindset Score | Housel (all) | Reasonable > rational; habits over returns | bands 40 / 60 / 80; ≥ 60 weight available | (composite of the above) |
| M2–M6 | Month money signals | Warren and Tyagi; CFPB; Prelec and Loewenstein | Pay yourself first, keep liquid cash, pace | buffer 10%; cash 5% / 10%; pace 1.15; spend 70%; alerts 50/75/90/100% | Part 4b |

## Part 6: Implementation notes (for later; no code changed)
- Put the pure calculators in `lib/models/` (for example `mindset_metrics.dart`) and
  feed them `MonthSummary` lists plus `Ledger`. Extend `InsightEngine.build` to take
  `List<MonthSummary> history` (last 12 months) alongside the current month.
- New settings needed: `payday` (int, default 1), the liquidity class per investment
  category, and `isObligation` per expense category. All three belong in
  `categories.dart`, per the DRY rules.
- Unit tests: one fixture per level boundary, plus a "missing months" fixture (gaps must
  not trigger creep or wins) and a "bulk salary" fixture (bulk entries never count as
  logged days or as impulse spending).
