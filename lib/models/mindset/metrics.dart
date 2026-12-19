// Money-mindset calculators. Requirements: docs/money_mindset_algorithms.md.
//
// Algorithm → spec section → function:
//   A1  Savings rate & years-to-freedom ...... Part 3 §A1  → MindsetMetrics.savingsRate
//   A2  Freedom runway ........................ Part 3 §A2  → MindsetMetrics.runway
//   A3  Room-for-error score .................. Part 3 §A3  → MindsetMetrics.roomForError
//   A4  Lifestyle creep ....................... Part 3 §A4  → MindsetMetrics.lifestyleCreep
//   A5  Wants drift ........................... Part 3 §A5  → MindsetMetrics.wantsDrift
//   A6  The "Enough" check .................... Part 3 §A6  → MindsetMetrics.enough
//   A7  Impulse days & volatility ............. Part 3 §A7  → MindsetMetrics.impulseDays
//   A8  Income concentration .................. Part 3 §A8  → MindsetMetrics.incomeConcentration
//   A9  Pay-yourself-first & streak ........... Part 3 §A9  → MindsetMetrics.payYourselfFirst
//   A10 Debt & people-ledger pressure ......... Part 3 §A10 → MindsetMetrics.debtPressure
//   A11 Compounding consistency ............... Part 3 §A11 → MindsetMetrics.compounding
//   A12 Conscious spending split .............. Part 3 §A12 → MindsetMetrics.consciousSplit
//   A13 Barbell balance ....................... Part 3 §A13 → MindsetMetrics.barbell
//   A14 Wealth Mindset Score .................. Part 3 §A14 → WealthScore.compute (score.dart)
// Shared foundations (usable months, averages, MAD) are Part 2 → month_history.dart, stats.dart.
// Feed ordering / de-duplication / hysteresis are Part 4 → mindset_insights.dart and [band] below.
//
// Rules kept throughout: money is integer paise; ratios are rounded to basis
// points (Stats.bp) before any threshold test; a metric without enough data
// returns `available: false` and is never treated as zero.
import 'dart:math' as math;

import '../../core/format.dart';
import '../categories.dart';
import '../insights.dart';
import '../month_summary.dart';
import 'month_history.dart';
import 'results.dart';
import 'stats.dart';

class MindsetMetrics {
  MindsetMetrics._();

  static const _minEffect = 100000; // ₹1,000 in paise (A4)

  static String _needMonths(int n, int have) =>
      'Needs $n finished months with most days logged and some income (have $have).';

  /// Band index (0 = risk … 3 = win) of [v] against ascending [edges], with
  /// hysteresis (spec Part 4): moving to another band needs [margin] beyond the edge.
  static int band(double v, List<double> edges, {int? previous, double margin = 0}) {
    final raw = edges.where((e) => v >= e).length;
    if (previous == null || previous == raw) return raw;
    if (raw > previous) {
      final b = edges.where((e) => v >= e + margin).length;
      return b > previous ? b : previous;
    }
    final b = edges.where((e) => v >= e - margin).length;
    return b < previous ? b : previous;
  }

  static InsightLevel _level(int band) => InsightLevel.values[band];

  /// Income shares by source over [ms] (basis points), largest first.
  static Map<String, double> _incomeShares(List<MonthSummary> ms) {
    final tot = <String, int>{};
    for (final m in ms) {
      m.incomeByCategory.forEach((s, v) => tot[s] = (tot[s] ?? 0) + v);
    }
    final t = Stats.sum(tot.values);
    if (t == 0) return {};
    final sorted = tot.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    return {for (final e in sorted) e.key: Stats.bp(e.value / t)};
  }

  /// Payables minus receivables opened in the last 90 days, never below 0 (A2).
  static int _netOwed(MindsetHistory h) {
    final recent = Stats.sum([
      for (final b in h.ledger.balances)
        if (b.owesYou > 0 && b.openSinceDay != null && h.todayKey - b.openSinceDay! <= 90) b.owesYou,
    ]);
    return math.max(0, h.ledger.totalYouOwe - recent);
  }

  static int coreBuffer(MindsetHistory h) => math.max(0, h.position.liquid - _netOwed(h));

  /// Amounts in messages are averages, so show whole rupees.
  static String _inr(int paise) => inr((paise / 100).round() * 100);

  static String _years(double? y) => y == null || y >= 60 ? '60+' : '${y.round()}';

  // ---------------------------------------------------------------- A1

  /// A1: kept rate over the last 3 usable months (min 2) and years to freedom.
  static SavingsRateResult savingsRate(MindsetHistory h, {InsightLevel? previous}) {
    final ms = h.lastUsable(3);
    if (ms.length < 2) return SavingsRateResult(available: false, note: _needMonths(2, ms.length));
    final n = ms.length;
    final inc = Stats.sum(ms.map((m) => m.income));
    final spent = Stats.sum(ms.map((m) => m.spent));
    final s = Stats.bp((inc - spent) / inc);
    final annualSpend = spent * 12 / n, annualSave = (inc - spent) * 12 / n, annualIncome = inc * 12 / n;
    final w0 = h.position.total.toDouble();

    double? years(double r, int mult, double save, double spend) {
      final target = mult * spend;
      if (w0 >= target) return 0;
      if (save <= 0) return null; // never, at this pace
      return math.log((target * r + save) / (w0 * r + save)) / math.log(1 + r);
    }

    final classic = years(0.05, 25, annualSave, annualSpend);
    final conservative = years(0.03, 30, annualSave, annualSpend);
    final shift = 0.05 * annualIncome;
    final better = years(0.05, 25, annualSave + shift, math.max(0, annualSpend - shift));
    final delta = classic == null || better == null ? null : classic - better;

    const edges = [0.0, 0.10, 0.30];
    final raw = band(s, edges);
    final lvl = _level(band(s, edges, previous: previous?.index, margin: 0.02));
    final String title, body;
    if (raw == 0) {
      title = 'Spending is above income';
      body = 'Spending was ${_inr(spent - inc)} above income over $n months. Nothing is being kept for later yet.';
    } else if (raw == 1) {
      title = 'You saved or invested ${pct(s)} of income';
      body = '${pct(s)} of income was kept over $n months. Small changes in this number move your '
          'freedom date more than any return can.';
    } else {
      title = 'You saved or invested ${pct(s)} of your income';
      final when = classic == 0
          ? 'What you have put in already covers 25 years of spending at this pace.'
          : 'At this pace, freedom is roughly ${_years(classic)}–${_years(conservative)} years away.';
      final closer = delta == null || classic == 0
          ? ''
          : delta < 1
              ? ' Keeping 5 more points would bring it a little closer.'
              : ' Keeping 5 more points would bring it about ${delta.round()} years closer.';
      body = 'You saved or invested ${pct(s)} of your income over the last $n months. $when$closer';
    }
    return SavingsRateResult(
      available: true,
      level: lvl,
      title: title,
      body: body,
      months: n,
      income: inc,
      spent: spent,
      rate: s,
      classicYears: classic,
      conservativeYears: conservative,
      yearsSavedByFivePoints: delta,
    );
  }

  // ---------------------------------------------------------------- A2

  /// A2: months of essentials covered by liquid money. [topShare] comes from A8
  /// (irregular income raises the win bar to 9 months).
  static RunwayResult runway(MindsetHistory h, {double? topShare, InsightLevel? previous}) {
    final ms = h.lastUsable(3);
    if (ms.length < 2) return RunwayResult(available: false, note: _needMonths(2, ms.length));
    final pos = h.position;
    final need = Stats.avg([for (final m in ms) m.needSpent]);
    final spend = Stats.avg([for (final m in ms) m.spent]);
    if (need == 0) {
      return const RunwayResult(available: false, note: 'Needs some spending tagged as Need to size a bare-bones month.');
    }
    final netOwed = _netOwed(h);
    final buffer = math.max(0, pos.liquid - netOwed);
    final core = Stats.bp(buffer / need);
    final full = Stats.bp((buffer + pos.growth * 7 ~/ 10) / spend);
    // Irregular income needs a bigger cushion: top source < 70% (A8) or > 30% of income
    // from sources other than "Salary" (e.g. 100% Business income).
    final inc = ms.fold<int>(0, (a, m) => a + m.income);
    final salary = ms.fold<int>(0, (a, m) => a + m.incomeByCategory.entries
        .where((e) => e.key.toLowerCase() == 'salary')
        .fold<int>(0, (b, e) => b + e.value));
    final nonSalaryShare = inc == 0 ? 0.0 : (inc - salary) / inc;
    final winBar = (topShare != null && topShare < 0.7) || nonSalaryShare > 0.3 ? 9.0 : 6.0;

    final edges = [1.0, 3.0, winBar];
    final raw = band(core, edges);
    final lvl = _level(band(core, edges, previous: previous?.index, margin: 0.5));
    final r = oneDecimal(core);
    final String title, body;
    switch (raw) {
      case 0:
        title = 'Less than a month of safety';
        body = 'Your safe buffer covers less than a month of essentials (${_inr(buffer)} vs ${_inr(need)}/month). '
            'Building this first protects everything else.';
      case 1:
        title = '$r months of essentials covered';
        body = 'Your safe money covers $r months of essentials. Three months is the usual first milestone. '
            'Each extra ${_inr(need)} in the emergency fund adds one more month.';
      case 2:
        title = '$r months of essentials covered';
        body = '$r months of essentials are covered. Each extra ${_inr(need)} in the emergency fund adds one more month.'
            '${core >= 6 ? ' With income that varies, 9 months is a calmer target.' : ''}';
      default:
        title = '$r months of runway';
        body = 'Your safe money covers $r months of essentials. That is time you own: room to say no, '
            'change jobs, or wait out a bad patch.';
    }
    return RunwayResult(
      available: true,
      level: lvl,
      title: title,
      body: body,
      liquid: pos.liquid,
      growth: pos.growth,
      locked: pos.locked,
      netOwed: netOwed,
      coreBuffer: buffer,
      needMonthly: need,
      spendMonthly: spend,
      coreRunway: core,
      fullRunway: full,
      winBar: winBar,
    );
  }

  // ---------------------------------------------------------------- A3

  /// A3: 0–100 margin of safety. Hidden when A2 is hidden.
  static RoomForErrorResult roomForError(
    MindsetHistory h, {
    required RunwayResult runway,
    required SavingsRateResult savings,
    required DebtPressureResult debt,
    required double? topShare,
    InsightLevel? previous,
  }) {
    if (!runway.available) {
      return RoomForErrorResult(available: false, note: runway.note);
    }
    final share = topShare ?? (_incomeShares(h.lastUsable(3)).values.firstOrNull ?? 1.0);
    final runwayPts = 45 * Stats.clamp01(runway.coreRunway! / 6);
    final savingsPts = 25 * Stats.clamp01((savings.rate ?? 0) / 0.20);
    final debtPts = 20 * (1 - Stats.clamp01((debt.debtLoad ?? 0) / 0.5));
    final incomePts = 10 * (share >= 0.95 ? 0.6 : 1.0);
    final score = (runwayPts + savingsPts + debtPts + incomePts).round();
    final parts = {'runway': runwayPts / 45, 'savings': savingsPts / 25, 'low debt': debtPts / 20, 'income': incomePts / 10};
    final weakest = parts.entries.reduce((a, b) => b.value < a.value ? b : a).key;

    const edges = [40.0, 65.0, 85.0];
    final lvl = _level(band(score.toDouble(), edges, previous: previous?.index, margin: 3));
    return RoomForErrorResult(
      available: true,
      level: lvl,
      title: 'Room for error: $score/100',
      body: 'Runway gives ${runwayPts.round()}, savings ${savingsPts.round()}, low debt ${debtPts.round()}, '
          'income ${incomePts.round()}. The weakest link is $weakest. '
          'The more things that must go right, the more fragile a plan is.',
      score: score,
      runwayPts: runwayPts,
      savingsPts: savingsPts,
      debtPts: debtPts,
      incomePts: incomePts,
      weakest: weakest,
    );
  }

  // ---------------------------------------------------------------- A4

  /// A4: spending growth versus income growth, last 6 usable months (min 4, split k + k).
  /// The win case is reported by A6 (no duplicate messages).
  static LifestyleCreepResult lifestyleCreep(MindsetHistory h) {
    final ms = h.lastUsable(6);
    if (ms.length < 4) return LifestyleCreepResult(available: false, note: _needMonths(4, ms.length));
    final n = ms.length, k = n ~/ 2;
    final prior = ms.sublist(0, k), recent = ms.sublist(n - k);
    final ip = Stats.avg([for (final m in prior) m.income]), ir = Stats.avg([for (final m in recent) m.income]);
    // spend without one-off shocks (spec A4 tail events)
    final sp = Stats.avg([for (final m in prior) h.spentWithoutTailEvents(m)]),
        sr = Stats.avg([for (final m in recent) h.spentWithoutTailEvents(m)]);
    if (ip == 0 || sp == 0) {
      return const LifestyleCreepResult(available: false, note: 'Needs spending in the earlier months to compare.');
    }
    final gI = Stats.bp((ir - ip) / ip), gS = Stats.bp((sr - sp) / sp);
    final gap = Stats.bp(gS - gI);
    final absorption = ir > ip ? Stats.bp((sr - sp) / (ir - ip)) : null;
    final perMonth = (sr - sp) / k;
    final toZero = ir - sr > 0 && perMonth > 0 ? ((ir - sr) / perMonth).round() : null;
    final big = sr - sp >= _minEffect;

    InsightLevel? lvl;
    var title = '', body = '';
    if (big && gS >= 0.15 && gap >= 0.10) {
      lvl = InsightLevel.risk;
      title = 'Spending is outgrowing income';
      body = 'Spending is growing ${points(gap)} points faster than income (${_inr(sp)} → ${_inr(sr)} per month).'
          '${toZero == null ? '' : ' If that continues, the gap closes your savings rate within about $toZero months.'}';
    } else if (big && ((gS >= 0.08 && gap >= 0.05) || (absorption ?? 0) >= 0.8)) {
      lvl = InsightLevel.watch;
      title = 'Spending rose ${pct(gS)}';
      body = 'Monthly spending rose ${pct(gS)} over the last $k months while income moved ${pct(gI)}. '
          'Nothing wrong with that by itself. Just check it was a choice, not a drift.';
    }
    return LifestyleCreepResult(
      available: true,
      level: lvl,
      title: title,
      body: body,
      months: n,
      k: k,
      incomePrior: ip,
      incomeRecent: ir,
      spendPrior: sp,
      spendRecent: sr,
      incomeGrowth: gI,
      spendGrowth: gS,
      creepGap: gap,
      absorption: absorption,
      monthsToZero: toZero,
    );
  }

  // ---------------------------------------------------------------- A5

  /// A5: Want share of spending, recent 2 usable months vs the usual (min 4 months),
  /// plus Want categories over budget 3 usable months running. [savingsRate] is A1's s.
  static WantsDriftResult wantsDrift(MindsetHistory h, {double? savingsRate}) {
    final ms = h.lastUsable(6);
    if (ms.length < 4) return WantsDriftResult(available: false, note: _needMonths(4, ms.length));
    final n = ms.length;
    double share(MonthSummary m) => m.spent == 0 ? 0 : m.wantSpent / m.spent;
    final base = ms.sublist(0, n - 2), rec = ms.sublist(n - 2);
    final baseline = Stats.bp(Stats.median([for (final m in base) share(m)]));
    final recent = Stats.bp(Stats.mean([for (final m in rec) share(m)]));
    final drift = Stats.bp(recent - baseline);
    final woi = Stats.ratio(Stats.avg([for (final m in rec) m.wantSpent]), Stats.avg([for (final m in rec) m.income])) ?? 0;

    final last3 = ms.sublist(n - 3);
    final names = {for (final m in last3) ...m.spentByCategory.keys};
    final newNormal = [
      for (final c in names)
        if ((h.categoryKinds[c] ?? Need.want) == Need.want &&
            last3.every((m) {
              final b = m.budgets[c] ?? 0;
              return b > 0 && (m.spentByCategory[c] ?? 0) > b;
            }))
          c,
    ]..sort();

    double kept(List<MonthSummary> xs) {
      final i = Stats.sum(xs.map((m) => m.income));
      return i == 0 ? 0 : Stats.bp((i - Stats.sum(xs.map((m) => m.spent))) / i);
    }

    InsightLevel? lvl;
    var title = '', body = '';
    final driftBody = 'Wants were ${pct(recent)} of spending recently, up from a usual ${pct(baseline)}. '
        'New comforts quickly feel normal. Worth asking which ones still feel special.';
    final cats = newNormal.join(', ');
    final verb = newNormal.length == 1 ? 'has' : 'have';
    if (drift >= 0.10 && woi >= 0.35) {
      lvl = InsightLevel.risk;
      title = 'Wants are taking ${pct(woi)} of income';
      body = driftBody;
    } else if (drift >= 0.05) {
      lvl = InsightLevel.watch;
      title = 'Wants are creeping up';
      body = driftBody;
    } else if (newNormal.isNotEmpty && (savingsRate ?? 0) >= 0.20) {
      lvl = InsightLevel.tip;
      title = '$cats over budget 3 months running';
      body = '$cats $verb been over budget 3 months running. If you love it, raise the limit on purpose. '
          'If you don\'t, it\'s an easy cut.';
    } else if (newNormal.isNotEmpty) {
      lvl = InsightLevel.watch;
      title = '$cats over budget 3 months running';
      body = '$cats $verb been over budget 3 months running. When a limit is passed every month, the new level '
          'has quietly become normal. Worth asking if it still feels special.';
    } else if (drift <= -0.05 && kept(rec) >= kept(base)) {
      lvl = InsightLevel.win;
      title = 'Wants trimmed';
      body = 'Wants fell from ${pct(baseline)} to ${pct(recent)} of spending, and you kept more. '
          'That\'s money quietly turning into freedom.';
    }
    return WantsDriftResult(
      available: true,
      level: lvl,
      title: title,
      body: body,
      baseline: baseline,
      recent: recent,
      drift: drift,
      wantsOfIncome: woi,
      newNormal: newNormal,
    );
  }

  // ---------------------------------------------------------------- A6

  /// A6: income rose while spending held steady. Reuses A4's split.
  static EnoughResult enough(MindsetHistory h, {required LifestyleCreepResult creep}) {
    if (!creep.available) return EnoughResult(available: false, note: creep.note);
    final ms = h.lastUsable(6);
    final cv = Stats.cv([for (final m in ms) m.spent]) ?? 0;
    final gI = creep.incomeGrowth!, gS = creep.spendGrowth!;
    final retained = creep.raiseRetained;
    // A raise mostly spent is A4's message, so A6 stays silent then.
    final enough = gI >= 0.05 && gS <= 0.05 && cv <= 0.20 && !(retained != null && retained < 0.5);
    final stable = gI < 0.05 && gS.abs() <= 0.05 && cv <= 0.15;
    InsightLevel? lvl;
    var title = '', body = '';
    if (enough) {
      lvl = InsightLevel.win;
      title = 'Income rose, lifestyle held';
      body = 'Income rose ${pct(gI)} but your spending stayed within ${pct(gS.abs())}. '
          'You kept ${pct(Stats.clamp01(retained ?? 1))} of the increase. That\'s what "enough" looks like.';
    } else if (stable) {
      lvl = InsightLevel.tip;
      title = 'Steady spending';
      body = 'Your monthly spending has been steady (±${pct(cv)}) for ${ms.length} months. '
          'A steady baseline is what makes a raise powerful when it comes.';
    }
    return EnoughResult(
      available: true,
      level: lvl,
      title: title,
      body: body,
      months: ms.length,
      cvSpend: cv,
      enough: enough,
      stableNoRaise: stable,
    );
  }

  // ---------------------------------------------------------------- A7

  /// A7: outsized days among the logged days of the last 60 (min 20 logged days).
  static ImpulseResult impulseDays(MindsetHistory h) {
    final days = h.loggedDays(days: 60);
    if (days.length < 20) {
      return ImpulseResult(
          available: false, loggedDays: days.length, note: 'Needs 20 logged days in the last 60 (have ${days.length}).');
    }
    final xs = [for (final d in days) d.total];
    final med = Stats.median(xs);
    final mad = Stats.mad(xs) * 1.4826;
    final floor = math.max(50000.0, 0.02 * h.recentMonthlyIncome);
    var thr = mad > 0 ? med + 3 * mad : 3 * med;
    thr = [thr, 2 * med, floor].reduce(math.max);
    final outliers = days.where((d) => d.total > thr).toList();
    final impulse = outliers.where((d) => d.wantFraction >= 0.5).toList();
    final tail = outliers.where((d) => d.wantFraction < 0.5).toList();
    final total = Stats.sum(xs);
    final impulseSum = Stats.sum(impulse.map((d) => d.total));
    final share = total == 0 ? 0.0 : Stats.bp(impulseSum / total);

    // Weekly sums over 7-day blocks ending today; a block needs ≥ 4 logged days
    // and is scaled to 7 days so unlogged days never look like frugality.
    final weekly = <double>[];
    for (var b = 0; b < 60 ~/ 7; b++) {
      final to = h.todayKey - 7 * b, from = to - 6;
      final inBlock = days.where((d) {
        final k = dayKey(d.date);
        return k >= from && k <= to;
      }).toList();
      if (inBlock.length >= 4) weekly.add(Stats.sum(inBlock.map((d) => d.total)) * 7 / inBlock.length);
    }
    final cvWeek = weekly.length >= 2 ? Stats.cv(weekly) : null;

    final wantByCat = <String, int>{};
    for (final d in impulse) {
      d.byCategory.forEach((c, v) {
        if ((h.categoryKinds[c] ?? Need.want) == Need.want) wantByCat[c] = (wantByCat[c] ?? 0) + v;
      });
    }
    final topWant = wantByCat.isEmpty ? '' : wantByCat.entries.reduce((a, b) => b.value > a.value ? b : a).key;

    InsightLevel? lvl;
    var title = '', body = '';
    if (impulse.length >= 3 && share >= 0.25) {
      lvl = InsightLevel.watch;
      title = '${impulse.length} days made up ${pct(share)} of spending';
      body = '${impulse.length} days in the last 60 made up ${pct(share)} of your spending, mostly on $topWant. '
          'A day\'s pause before big wants often settles the urge.';
    } else if (impulse.isNotEmpty) {
      lvl = InsightLevel.tip;
      final dates = impulse.map((d) => dayShort.format(d.date)).join(', ');
      title = impulse.length == 1 ? 'One big day for wants' : '${impulse.length} big days for wants';
      body = '$dates stood out (${_inr(impulseSum)} in all), mostly on $topWant. '
          'A day\'s pause before big wants often settles the urge.';
    } else if (tail.isNotEmpty) {
      lvl = InsightLevel.tip;
      final big = tail.reduce((a, b) => b.total > a.total ? b : a);
      title = 'A large essentials day';
      body = '${dayShort.format(big.date)} was a large essentials day (${_inr(big.total)}). '
          'Spikes like this are why a buffer exists.';
    } else if (cvWeek != null && cvWeek >= 0.6) {
      lvl = InsightLevel.tip;
      title = 'Spending comes in waves';
      body = 'Week-to-week spending swings by about ${pct(cvWeek)}. '
          'Planning the big weeks ahead takes the surprise out of them.';
    } else if (cvWeek != null && cvWeek <= 0.35 && days.length >= 30) {
      lvl = InsightLevel.win;
      title = 'Steady, quiet spending';
      body = 'No outsized spending days in ${days.length} logged days. Steady, quiet spending.';
    }
    return ImpulseResult(
      available: true,
      level: lvl,
      title: title,
      body: body,
      loggedDays: days.length,
      median: med.round(),
      threshold: thr,
      impulseDays: impulse,
      tailDays: tail,
      impulseShare: share,
      cvWeek: cvWeek,
      topWantCategory: topWant,
    );
  }

  // ---------------------------------------------------------------- A8

  /// A8: income concentration over the last 6 usable months (min 3). Repayments are never income.
  static IncomeConcentrationResult incomeConcentration(MindsetHistory h) {
    final ms = h.lastUsable(6);
    if (ms.length < 3) return IncomeConcentrationResult(available: false, note: _needMonths(3, ms.length));
    final n = ms.length;
    final shares = _incomeShares(ms);
    final hhi = Stats.bp(shares.values.fold<double>(0, (a, s) => a + s * s));
    final top = shares.keys.first;
    final topShare = shares[top]!;
    final side = shares.length > 1 ? shares.keys.elementAt(1) : '';
    final sideMonthly = [for (final m in ms) m.income - (m.incomeByCategory[top] ?? 0)];
    final sideRecent = Stats.sum(sideMonthly.sublist(math.max(0, n - 3)));
    final sidePrior = n >= 6 ? Stats.sum(sideMonthly.sublist(n - 6, n - 3)) : 0;
    final topAvg = Stats.avg([for (final m in ms) m.incomeByCategory[top] ?? 0]);
    final needPlusInvest = Stats.avg([for (final m in ms) m.needSpent]) + Stats.avg([for (final m in ms) m.invested]);
    final covers = topAvg >= needPlusInvest;
    final cvSide = sideMonthly.any((v) => v > 0) ? Stats.cv(sideMonthly) : null;
    final recentIncome = Stats.sum(ms.sublist(math.max(0, n - 3)).map((m) => m.income));

    InsightLevel? lvl;
    var title = '', body = '';
    if (topShare < 0.7 && !covers && (cvSide ?? 0) >= 0.5) {
      lvl = InsightLevel.risk;
      title = 'Essentials lean on irregular income';
      body = '$top alone (${_inr(topAvg)}) doesn\'t cover essentials plus investing (${_inr(needPlusInvest)}). '
          'Part of your plan rests on $side, which varies month to month. '
          'Keeping more of the good months protects the lean ones.';
    } else if (topShare < 0.7 && !covers) {
      lvl = InsightLevel.watch;
      title = '$top alone doesn\'t cover the plan';
      body = '$top alone (${_inr(topAvg)}) doesn\'t cover essentials plus investing (${_inr(needPlusInvest)}). '
          'Part of your plan rests on $side.';
    } else if (n >= 6 && side.isNotEmpty && sideRecent * 5 > sidePrior * 6 && sideRecent * 20 >= recentIncome) {
      lvl = InsightLevel.win;
      title = 'A second engine is growing';
      body = 'Income besides $top grew to ${pct(sideRecent / recentIncome)} of your income. '
          'Income you build yourself is the kind that compounds.';
    } else if (n >= 6 && topShare >= 0.95) {
      lvl = InsightLevel.tip;
      final avgIncome = Stats.avg([for (final m in ms) m.income]);
      final x = math.max(500, (avgIncome * 0.05 / 100 / 500).round() * 500) * 100;
      title = 'One income source';
      body = '${topShare >= 1 ? 'All' : 'Almost all'} your income comes from $top. That\'s normal for a salaried job. '
          'A small second source, even ${_inr(x)}/month, is one more leg to stand on.';
    }
    return IncomeConcentrationResult(
      available: true,
      level: lvl,
      title: title,
      body: body,
      months: n,
      topSource: top,
      sideSource: side,
      shares: shares,
      topShare: topShare,
      hhi: hhi,
      effectiveSources: hhi == 0 ? null : Stats.bp(1 / hhi),
      covers: covers,
      cvSide: cvSide,
      sideRecent: sideRecent,
      sidePrior: sidePrior,
    );
  }

  // ---------------------------------------------------------------- A9

  /// A9: at least half the goal invested within 7 days of payday, last 12 months.
  static PayYourselfFirstResult payYourselfFirst(MindsetHistory h) {
    final goal = h.investGoal > 0 ? h.investGoal : h.recentMonthlyIncome ~/ 10;
    if (goal <= 0) {
      return const PayYourselfFirstResult(available: false, note: 'Needs an investment goal or some logged income.');
    }
    final byKey = {for (final m in h.investMonths) monthKey(m.month): m};
    final asOfMonth = monthStart(h.asOf);
    final partial = h.current != null;
    final states = <DateTime, PyfState>{};
    final firstDays = <int>[];
    var investedMonths = 0;
    for (var i = 12; i >= 0; i--) {
      final m = addMonths(asOfMonth, -i);
      final im = byKey[monthKey(m)];
      final dim = daysInMonth(m);
      final start = math.min(h.payday, dim), end = math.min(start + 6, dim);
      var early = 0;
      for (var d = start; d <= end; d++) {
        early += im?.byDay[d] ?? 0;
      }
      final ok = early * 2 >= goal;
      if (im != null && im.active) {
        investedMonths++;
        firstDays.add(im.firstDay!);
      }
      if (i == 0 && partial) {
        states[m] = ok ? PyfState.yes : (h.asOf.day < end ? PyfState.pending : PyfState.no);
      } else {
        states[m] = ok ? PyfState.yes : PyfState.no;
      }
    }
    if (investedMonths < 2) {
      return PayYourselfFirstResult(
          available: false, goal: goal, payday: h.payday, note: 'Needs investments in at least 2 months.');
    }
    final decided = [for (final s in states.values) if (s != PyfState.pending) s];
    var streak = 0;
    for (var i = decided.length - 1; i >= 0 && decided[i] == PyfState.yes; i--) {
      streak++;
    }
    final last6 = decided.sublist(math.max(0, decided.length - 6));
    final yes6 = last6.where((s) => s == PyfState.yes).length;
    final rate6 = Stats.bp(yes6 / 6);
    final recentFirst = firstDays.sublist(math.max(0, firstDays.length - 6));
    final medianFirst = Stats.median(recentFirst).round();

    InsightLevel? lvl;
    var title = '', body = '';
    if (streak >= 3) {
      lvl = InsightLevel.win;
      title = 'Paid yourself first, $streak months running';
      body = '$streak months in a row you invested first, within a week of payday. '
          'You\'re paying yourself before anyone else.';
    } else if (rate6 >= 0.5 && streak == 0) {
      lvl = InsightLevel.tip;
      title = 'Restart the pay-yourself-first streak';
      body = 'You paid yourself first in $yes6 of the last 6 months. This month is a good one to restart the streak.';
    } else if (rate6 < 0.5 && medianFirst >= 20) {
      lvl = InsightLevel.watch;
      title = 'Investing happens late in the month';
      body = 'Most months the investment happens around day $medianFirst, from what\'s left. '
          'Moving it to payday makes it automatic and painless.';
    }
    return PayYourselfFirstResult(
      available: true,
      level: lvl,
      title: title,
      body: body,
      goal: goal,
      payday: h.payday,
      byMonth: states,
      streak: streak,
      rate6: rate6,
      medianFirstDay: medianFirst,
    );
  }

  // ---------------------------------------------------------------- A10

  /// A10: FOIR, payables and receivables against average monthly income.
  static DebtPressureResult debtPressure(MindsetHistory h) {
    final ms = h.lastUsable(3);
    final mInc = h.recentMonthlyIncome;
    if (ms.isEmpty || mInc == 0) {
      return DebtPressureResult(available: false, note: _needMonths(1, ms.length));
    }
    final l = h.ledger;
    final oblig = Stats.avg([for (final m in ms) h.obligationSpent(m)]);
    final foir = Stats.bp(oblig / mInc);
    final payTotal = l.totalYouOwe, recTotal = l.totalOwedToYou;
    final debtLoad = Stats.bp(payTotal / mInc), recLoad = Stats.bp(recTotal / mInc);
    final payAges = [for (final b in l.balances) if (b.youOwe > 0 && b.youOweSinceDay != null) h.todayKey - b.youOweSinceDay!];
    final oldest = payAges.isEmpty ? null : payAges.reduce(math.max);
    final recAged = Stats.sum([
      for (final b in l.balances)
        if (b.owesYou > 0 && b.openSinceDay != null && h.todayKey - b.openSinceDay! > 90) b.owesYou,
    ]);
    final owedDays = (debtLoad * 30).round();

    InsightLevel? lvl;
    var title = '', body = '';
    String payBody(String tail) => 'You owe ${_inr(payTotal)}, about $owedDays days of income'
        '${oldest == null ? '' : ', oldest $oldest days'}. $tail';
    if (foir >= 0.50) {
      lvl = InsightLevel.risk;
      title = 'Fixed obligations take ${pct(foir)}';
      body = 'Fixed obligations take ${pct(foir)} of income. Banks treat 50% as the ceiling. '
          'Clearing the smallest one first frees room fastest.';
    // spec amended: compare with liquid money, not coreBuffer (that already subtracts the debt)
    } else if (debtLoad >= 1.0 || (payTotal > h.position.liquid && (oldest ?? 0) > 60)) {
      lvl = InsightLevel.risk;
      title = 'You owe ${_inr(payTotal)}';
      body = payBody('That is more than your safe buffer can absorb. Clearing the smallest one first frees room fastest.');
    } else if (foir >= 0.40) {
      lvl = InsightLevel.watch;
      title = 'Fixed obligations take ${pct(foir)}';
      body = 'Fixed obligations take ${pct(foir)} of income. Lenders get cautious above 40%. '
          'Holding off on new EMIs keeps room to breathe.';
    } else if (debtLoad >= 0.3) {
      lvl = InsightLevel.watch;
      title = 'You owe ${_inr(payTotal)}';
      body = payBody('Settling it removes a quiet weight.');
    } else if (recLoad >= 0.5 || recAged > 0) {
      lvl = InsightLevel.watch;
      title = '${_inr(recTotal)} is with friends';
      body = '${_inr(recTotal)} is with friends'
          '${recAged > 0 ? ', ${_inr(recAged)} of it for over 3 months' : ''}. '
          'Lend only what you\'d be fine never seeing again.';
    } else if (payTotal == 0 && foir < 0.20) {
      lvl = InsightLevel.win;
      title = 'Nobody has a claim on your salary';
      body = 'No debts and low fixed obligations. Nobody else has a claim on your next salary.';
    }
    return DebtPressureResult(
      available: true,
      level: lvl,
      title: title,
      body: body,
      monthlyIncome: mInc,
      obligationMonthly: oblig,
      foir: foir,
      debtLoad: debtLoad,
      recLoad: recLoad,
      payTotal: payTotal,
      recTotal: recTotal,
      recAged: recAged,
      oldestPayableDays: oldest,
    );
  }

  // ---------------------------------------------------------------- A11

  /// A11: uninterrupted investing months (calendar months, not usable months).
  static CompoundingResult compounding(MindsetHistory h) {
    final all = h.investMonths;
    final cur = h.current != null && all.isNotEmpty ? all.last : null;
    final done = cur == null ? all : all.sublist(0, all.length - 1);
    if (done.length < 3) {
      return const CompoundingResult(available: false, note: 'Needs 3 finished months since the first investment.');
    }
    final active = [for (final m in done) m.active];
    var trailing = 0;
    for (var i = active.length - 1; i >= 0 && active[i]; i--) {
      trailing++;
    }
    final currentRun = trailing + (cur != null && cur.active ? 1 : 0);
    var longest = 0, run = 0, interruptions = 0;
    var gapOpen = false, seenActive = false;
    for (final a in active) {
      if (a) {
        if (gapOpen && seenActive) interruptions++;
        gapOpen = false;
        seenActive = true;
        run++;
        longest = math.max(longest, run);
      } else {
        gapOpen = true;
        run = 0;
      }
    }
    longest = math.max(longest, currentRun);
    // Length of the run that ended just before the trailing pause.
    var recentRun = 0;
    var i = active.length - 1;
    while (i >= 0 && !active[i]) {
      i--;
    }
    while (i >= 0 && active[i]) {
      recentRun++;
      i--;
    }
    final count = active.where((a) => a).length;
    final consistency = Stats.bp(count / done.length);
    final amounts = [for (final m in done) if (m.active) m.invested];
    final cvAmount = Stats.cv(amounts);

    InsightLevel? lvl;
    var title = '', body = '';
    if (currentRun >= 6 || (currentRun == longest && longest >= 3)) {
      lvl = InsightLevel.win;
      title = '$currentRun months of uninterrupted investing';
      body = '$currentRun months of uninterrupted investing. Compounding is slow at first and then '
          'surprisingly fast. The only job is not to stop.';
    } else if (!active.last && longest >= 3 && !(cur?.active ?? false)) {
      lvl = InsightLevel.watch;
      title = 'Investing paused last month';
      body = recentRun >= 2
          ? 'Investing paused last month after a $recentRun-month run. One small amount this month keeps the chain alive.'
          : 'Investing paused last month. Your best run so far is $longest months. '
              'One small amount this month keeps the chain alive.';
    } else if (consistency >= 0.75 && (cvAmount ?? 0) >= 0.6) {
      lvl = InsightLevel.tip;
      title = 'Regular, but the amounts swing';
      body = 'You invest most months, but amounts swing a lot. A fixed SIP amount, even a smaller one, '
          'makes it automatic.';
    }
    return CompoundingResult(
      available: true,
      level: lvl,
      title: title,
      body: body,
      months: done.length,
      currentRun: currentRun,
      longestRun: longest,
      interruptions: interruptions,
      consistency: consistency,
      cvAmount: cvAmount,
      yearsInvested: Stats.bp(done.length / 12),
    );
  }

  // ---------------------------------------------------------------- A12

  /// A12: Need / Want / Kept split over the last 3 usable months (min 2).
  static ConsciousSplitResult consciousSplit(MindsetHistory h, {double? coreRunway}) {
    final ms = h.lastUsable(3);
    if (ms.length < 2) return ConsciousSplitResult(available: false, note: _needMonths(2, ms.length));
    final inc = Stats.sum(ms.map((m) => m.income));
    final needP = Stats.bp(Stats.sum(ms.map((m) => m.needSpent)) / inc);
    final wantP = Stats.bp(Stats.sum(ms.map((m) => m.wantSpent)) / inc);
    final keptP = Stats.bp((inc - Stats.sum(ms.map((m) => m.spent))) / inc);
    final invP = Stats.bp(Stats.sum(ms.map((m) => m.invested)) / inc);
    final idle = Stats.bp(keptP - invP);
    final needsOk = needP <= 0.60;
    final wantsOk = wantP >= 0.20 && wantP <= 0.35;
    final keptOk = keptP >= 0.20;
    final idleOk = !(idle >= 0.15 && (coreRunway ?? 0) >= 6);

    InsightLevel? lvl;
    String title, body;
    final split = 'Needs ${pct(needP)}, wants ${pct(wantP)}, kept ${pct(keptP)}';
    if (needP > 0.70) {
      lvl = InsightLevel.watch;
      title = 'Essentials take ${pct(needP)} of income';
      body = 'Essentials take ${pct(needP)} of income. Most of the room comes from the big three '
          '(housing, transport, food), not the small stuff.';
    } else if (!idleOk) {
      lvl = InsightLevel.tip;
      title = '${pct(idle)} of income is sitting idle';
      body = '${pct(idle)} of income was kept but not invested, and your emergency fund is already full. '
          'That cash could join the compounding.';
    } else if (wantP < 0.10) {
      lvl = InsightLevel.tip;
      title = 'Room for guilt-free spending';
      body = 'Wants are only ${pct(wantP)} of income. Saving is great, but guilt-free spending on what you love '
          'is part of a rich life too.';
    } else if (!needsOk || !wantsOk || !keptOk) {
      lvl = InsightLevel.tip;
      final off = [if (!needsOk) 'needs', if (!wantsOk) 'wants', if (!keptOk) 'kept'];
      title = split;
      body = '$split of income over ${ms.length} months. A common guide is needs up to 60%, wants 20–35% '
          'and at least 20% kept; ${off.join(' and ')} ${off.length == 1 ? 'sits' : 'sit'} outside it. '
          'A plan you can stick with matters more than a perfect split.';
    } else {
      lvl = InsightLevel.win;
      title = 'A balanced split';
      body = '$split. A balanced split, with room to enjoy today and build tomorrow.';
    }
    return ConsciousSplitResult(
      available: true,
      level: lvl,
      title: title,
      body: body,
      months: ms.length,
      needPct: needP,
      wantPct: wantP,
      keptPct: keptP,
      investedPct: invP,
      idle: idle,
      needsOk: needsOk,
      wantsOk: wantsOk,
      keptOk: keptOk,
      idleOk: idleOk,
    );
  }

  // ---------------------------------------------------------------- A13

  /// A13: safe base (liquid + locked) versus growth, by cumulative principal.
  static BarbellResult barbell(MindsetHistory h, {required RunwayResult runway}) {
    final pos = h.position;
    final im = h.investMonths;
    if (pos.total == 0 || im.where((m) => m.active).length < 2) {
      return const BarbellResult(available: false, note: 'Needs investments in at least 2 months.');
    }
    final total = pos.total;
    final safe = Stats.bp((pos.liquid + pos.locked) / total);
    final growthShare = Stats.bp(pos.growth / total);
    final catHhi = Stats.bp(pos.byCategory.values.fold<double>(0, (a, v) => a + (v / total) * (v / total)));
    final topCat = pos.byCategory.keys.first;
    final topShare = Stats.bp(pos.byCategory[topCat]! / total);
    final last3 = im.sublist(math.max(0, im.length - 3));
    var growth3 = 0, liquid3 = 0;
    final growthCats = <String>{};
    for (final m in last3) {
      m.byCategory.forEach((c, v) {
        switch (h.liquidityOf(c)) {
          case Liquidity.growth:
            growth3 += v;
            growthCats.add(c);
          case Liquidity.liquid:
            liquid3 += v;
          case Liquidity.locked:
            break;
        }
      });
    }
    final r = runway.coreRunway;
    final need = runway.needMonthly;

    InsightLevel? lvl;
    var title = '', body = '';
    if (r != null && r < 3 && growth3 > 0 && liquid3 == 0) {
      lvl = InsightLevel.watch;
      title = 'Bets before the base';
      body = 'Recent investing went into ${growthCats.join(', ')}, while the emergency fund covers '
          '${oneDecimal(r)} months. A safe base first means you\'ll never have to sell growth at a bad time.';
    } else if (topShare >= 0.8 && need > 0 && total >= 6 * need) {
      lvl = InsightLevel.tip;
      title = '${pct(topShare)} in $topCat';
      body = '${pct(topShare)} of everything invested is in $topCat. Spreading across a couple of categories '
          'lowers the chance one surprise matters too much.';
    } else if (growthShare < 0.2 && r != null && r >= 6 && im.length >= 12) {
      lvl = InsightLevel.tip;
      title = 'A very safe barbell';
      body = '${pct(safe)} of what you have put in is in safe or locked places, and the buffer covers '
          '${oneDecimal(r)} months. Over long horizons, a steady slice of ownership is what compounds.';
    } else if (r != null && r >= 6 && growthShare >= 0.3 && growthShare <= 0.8) {
      lvl = InsightLevel.win;
      title = 'Protected on one side, compounding on the other';
      body = 'A safe base of ${oneDecimal(r)} months with ${pct(growthShare)} in growth: protected on one side, '
          'compounding on the other.';
    }
    return BarbellResult(
      available: true,
      level: lvl,
      title: title,
      body: body,
      total: total,
      safeShare: safe,
      growthShare: growthShare,
      catHhi: catHhi,
      topCatShare: topShare,
      topCat: topCat,
      growthLast3: growth3,
      liquidLast3: liquid3,
    );
  }
}
