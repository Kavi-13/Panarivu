# Research notes: goal planning (Sonnet agent, 2026-12-19). Search summaries only; [U]=unverified
Goal fields: name, type (emergency/gold/land/education/wedding/retirement/custom), target_kind AMOUNT|QUANTITY (unit g, qty, price_per_unit, price_as_of, price_source), target_date, priority 1-3, current_saved, linked_categories, inflation_class, monthly_contribution.
Offline price: user types price + date; "Price as of 3 Nov" always shown; stale nudge after 30 days; show ±15-20% band; never fake live price; link IBJA.
Maths: FV_target = T(1+i)^t; PMT = FV*r/((1+r)^n - 1), r = annual/12; step-up loop; subtract S(1+r)^n.
Returns (conservative editable defaults): FD/RD 5-6.5 [U]; liquid/debt 6.5 (repo 6.00% after 4 Dec 2026 hike, summary only); PPF 7.1; EPF 8.25; equity index 10 (Nifty 50 TRI 10y 11.4-12.5, 15y ~10.7-10.9; bad decade 6); gold 6-8 (recent run-up ~70% since early 2024; long-run 9-15% conflicting).
Inflation: CPI 5 default (reported 6.1% Oct 2026, summary); education 8-10 [U]; health 10-12 (Aon 10.1% 2027); wedding 7-8 [U]; land 5-7 [U].
Horizon: <1y no equity; 1-3 RD/FD/short debt; 3-5 mostly debt (<=20% equity); 5-10 40-60% equity; 10+ 60-80%. Glide: from 3 years out, shift 1/36 of equity per month (reminder only).
Status: ratio = projected/target; >= 0.95 on track; 0.75-0.95 behind (show ₹ short or N extra months); < 0.75 or < 6 months with > 10% shortfall = at risk.
Gold: SGB no new tranche since Feb 2024 (FM "Yes, in a way"); Oct 2026 SGB redemption ~₹14,425/g; digital gold SEBI caution Nov 2025. Rank ETF/fund > jewellery > digital. Grams first, rupees second, ±20%.
Land (TN): stamp 7% + registration 4% = 11% on higher of guideline/sale; LTV 80% (90% < ₹20L) older circulars [U]. Show price + ~12% costs, 20% down payment, liquidity + title (EC, lawyer) warnings, range.
Prioritisation: surplus = income - expenses - EMIs; EF up to 50% of surplus until funded; insurance fixed; >12% debt; rest to goals weighted priority/months_remaining, capped at each PMT; "Goals exceed surplus by ₹X" + 3 fixes (extend date, lower target, raise income).
Worked: ₹1L in 11 months @6% ≈ ₹8,860/m (₹9,091 at 0%). 20 g gold 3y @ ₹14,500/g, +6%/yr -> ₹3.45L -> ≈ ₹8,780/m (band ₹7,000-10,500). ₹10L land 7y TN -> ₹15.04L +12% = ₹16.8L @7% ≈ ₹15,600/m.
