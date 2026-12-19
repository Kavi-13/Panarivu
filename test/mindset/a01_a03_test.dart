// A1 Savings rate & years-to-freedom, A2 Freedom runway, A3 Room-for-error score.
import 'dart:math' as math;

import 'package:budget_tracker/models/insights.dart';
import 'package:budget_tracker/models/mindset/metrics.dart';
import 'package:budget_tracker/models/mindset/score.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/mindset_fixtures.dart';

final asOf = DateTime(2026, 12, 1);

/// [months] usable months with income 1,00,000 and Need spending so the kept rate is [s].
Fx keptRate(double s, {int months = 3, num income = 100000}) {
  final fx = Fx(asOf);
  for (final m in fx.pastMonths(months)) {
    fx.month(m, income: income, need: (income * (1 - s)).round());
  }
  return fx;
}

/// Closed form with W0 = 0: n = ln(1 + mult·r·(1−s)/s) / ln(1+r).
double closedForm(double s, double r, int mult) => math.log(1 + mult * r * (1 - s) / s) / math.log(1 + r);

void main() {
  group('A1 savings rate', () {
    test('hidden with fewer than 2 usable months, with a note', () {
      final a1 = MindsetMetrics.savingsRate(keptRate(0.3, months: 1).history());
      expect(a1.available, isFalse);
      expect(a1.rate, isNull);
      expect(a1.note, isNotEmpty);
      expect(a1.hasMessage, isFalse);
      expect(MindsetMetrics.savingsRate(keptRate(0.3, months: 2).history()).available, isTrue);
    });

    test('uses at most the last 3 usable months', () {
      final fx = keptRate(0.3);
      fx.month(fx.pastMonths(4).first, income: 100000, need: 100000); // older 4th month at 0%
      final a1 = MindsetMetrics.savingsRate(fx.history());
      expect(a1.months, 3);
      expect(a1.rate, 0.3);
      expect(a1.income, rp(300000));
      expect(a1.spent, rp(210000));
    });

    test('reproduces the spec reference table (W0 = 0)', () {
      const table = [
        (0.10, (51, 75)),
        (0.20, (37, 52)),
        (0.30, (28, 38)),
        (0.40, (22, 29)),
        (0.50, (17, 22)),
        (0.60, (12, 16)),
      ];
      for (final (s, years) in table) {
        final a1 = MindsetMetrics.savingsRate(keptRate(s).history());
        expect(a1.rate, s);
        expect(a1.classicYears!.round(), years.$1, reason: 'classic at s=$s');
        expect(a1.conservativeYears!.round(), years.$2, reason: 'conservative at s=$s');
        expect(a1.classicYears, closeTo(closedForm(s, 0.05, 25), 1e-9));
        expect(a1.conservativeYears, closeTo(closedForm(s, 0.03, 30), 1e-9));
      }
    });

    test('sensitivity line: years saved by keeping 5 more points', () {
      final a1 = MindsetMetrics.savingsRate(keptRate(0.30).history());
      expect(a1.yearsSavedByFivePoints, closeTo(closedForm(0.30, 0.05, 25) - closedForm(0.35, 0.05, 25), 1e-9));
      expect(a1.body, contains('about 3 years closer')); // 27.98 − 24.60 = 3.38
    });

    test('V_total head start shortens the classic years (principal only)', () {
      final fx = keptRate(0.30);
      fx.invest(DateTime(2026, 6, 5), 100000, sip); // before the window
      final a1 = MindsetMetrics.savingsRate(fx.history());
      // annualSpend 8,40,000; annualSave 3,60,000; target 2,10,00,000
      const spend = 840000.0, save = 360000.0, w0 = 100000.0, target = 25 * spend;
      final expected = math.log((target * 0.05 + save) / (w0 * 0.05 + save)) / math.log(1.05);
      expect(a1.classicYears, closeTo(expected, 1e-9));
      expect(a1.classicYears, lessThan(closedForm(0.30, 0.05, 25)));
    });

    test('W0 ≥ target → 0 years', () {
      final fx = keptRate(0.30);
      fx.invest(DateTime(2026, 6, 5), 25 * 840000, sip);
      final a1 = MindsetMetrics.savingsRate(fx.history());
      expect(a1.classicYears, 0);
      expect(a1.conservativeYears, greaterThan(0)); // 30× is a higher target
    });

    group('levels at the edges', () {
      InsightLevel? level(double s) => MindsetMetrics.savingsRate(keptRate(s).history()).level;
      test('s < 0 → risk', () => expect(level(-0.01), InsightLevel.risk));
      test('0 ≤ s < 0.10 → watch', () {
        expect(level(0.0), InsightLevel.watch);
        expect(level(0.0999), InsightLevel.watch);
      });
      test('0.10 ≤ s < 0.30 → tip', () {
        expect(level(0.10), InsightLevel.tip);
        expect(level(0.2999), InsightLevel.tip);
      });
      test('s ≥ 0.30 → win', () {
        expect(level(0.30), InsightLevel.win);
        expect(level(0.9), InsightLevel.win);
      });
    });

    test('s ≤ 0 → years to FI is ∞ (null)', () {
      for (final s in [0.0, -0.05]) {
        final a1 = MindsetMetrics.savingsRate(keptRate(s).history());
        expect(a1.classicYears, isNull);
        expect(a1.conservativeYears, isNull);
      }
    });

    test('messages carry the numbers', () {
      final win = MindsetMetrics.savingsRate(keptRate(0.30).history());
      expect(win.body, contains('You saved or invested 30% of your income over the last 3 months'));
      expect(win.body, contains('28–38 years away'));
      final tip = MindsetMetrics.savingsRate(keptRate(0.10).history());
      expect(tip.body, contains('51–60+ years'), reason: 'display is capped at 60 ("60+ years")');
      final watch = MindsetMetrics.savingsRate(keptRate(0.05).history());
      expect(watch.body, contains('5% of income was kept over 3 months'));
      expect(watch.body, contains('Small changes'));
      final risk = MindsetMetrics.savingsRate(keptRate(-0.03).history());
      expect(risk.body, contains('₹9,000 above income over 3 months'));
    });

    test('hysteresis: a previous win holds until s drops 2 points below 30%', () {
      final h = keptRate(0.29).history();
      expect(MindsetMetrics.savingsRate(h, previous: InsightLevel.win).level, InsightLevel.win);
      expect(MindsetMetrics.savingsRate(keptRate(0.279).history(), previous: InsightLevel.win).level, InsightLevel.tip);
    });
  });

  group('A2 runway', () {
    /// 3 usable months: Need 20,000 + Want 10,000 of 50,000 income; [liquid] in the emergency fund.
    Fx base({num liquid = 0, num growth = 0, num locked = 0, int months = 3}) {
      final fx = Fx(asOf);
      for (final m in fx.pastMonths(months)) {
        fx.month(m, income: 50000, need: 20000, want: 10000);
      }
      final early = DateTime(2025, 6, 1);
      if (liquid > 0) fx.invest(early, liquid, ef);
      if (growth > 0) fx.invest(early, growth, sip);
      if (locked > 0) fx.invest(early, locked, ppf);
      return fx;
    }

    RunwayResult run(Fx fx) => MindsetMetrics.runway(fx.history());

    test('hidden with < 2 usable months or no Need spending', () {
      final one = run(base(liquid: 60000, months: 1));
      expect(one.available, isFalse);
      expect(one.note, isNotEmpty);
      final fx = Fx(asOf);
      for (final m in fx.pastMonths(3)) {
        fx.month(m, income: 50000, want: 10000);
      }
      final noNeed = run(fx);
      expect(noNeed.available, isFalse);
      expect(noNeed.note, isNotEmpty);
    });

    test('key numbers: core uses liquid only; full adds growth at a 30% haircut; locked excluded', () {
      final r = run(base(liquid: 60000, growth: 100000, locked: 500000));
      expect(r.needMonthly, rp(20000));
      expect(r.spendMonthly, rp(30000));
      expect(r.liquid, rp(60000));
      expect(r.growth, rp(100000));
      expect(r.locked, rp(500000));
      expect(r.coreRunway, 3.0);
      expect(r.fullRunway, 4.3333); // (60,000 + 70,000) / 30,000
    });

    test('levels: <1 risk, 1–3 watch, 3–6 tip, ≥6 win (edges inclusive upward)', () {
      expect(run(base(liquid: 19980)).level, InsightLevel.risk); // 0.999
      expect(run(base(liquid: 20000)).level, InsightLevel.watch); // 1.0
      expect(run(base(liquid: 59980)).level, InsightLevel.watch); // 2.999
      expect(run(base(liquid: 60000)).level, InsightLevel.tip); // 3.0
      expect(run(base(liquid: 119980)).level, InsightLevel.tip); // 5.999
      expect(run(base(liquid: 120000)).level, InsightLevel.win); // 6.0
      expect(run(base()).level, InsightLevel.risk); // nothing saved
    });

    test('netOwed = payables − receivables ≤ 90 days old; aged receivables do not offset', () {
      final fx = base(liquid: 60000);
      final p = fx.person('Ravi'), q = fx.person('Asha'), z = fx.person('Old friend');
      fx.borrow(p, fx.ago(10), 10000);
      fx.lend(q, fx.ago(90), 4000); // exactly 90 days: counts
      fx.lend(z, fx.ago(91), 5000); // 91 days: does not count
      final r = run(fx);
      expect(r.netOwed, rp(6000));
      expect(r.coreBuffer, rp(54000));
      expect(r.coreRunway, 2.7);
    });

    test('netOwed never goes below 0 (receivables do not add to the buffer)', () {
      final fx = base(liquid: 20000);
      fx.lend(fx.person('Ravi'), fx.ago(5), 50000);
      final r = run(fx);
      expect(r.netOwed, 0);
      expect(r.coreBuffer, rp(20000));
    });

    test('irregular income (non-salary share above 30%) raises the win bar to 9 months', () {
      Fx mixed(num salaryRs, num auRs, num liquid) {
        final fx = Fx(asOf);
        for (final m in fx.pastMonths(3)) {
          fx.month(m, income: salaryRs, side: {au: auRs}, need: 20000, want: 10000);
        }
        fx.invest(DateTime(2025, 6, 1), liquid, ef);
        return fx;
      }

      final r7 = mixed(30000, 20000, 140000).report().runway; // topShare 0.6, 7 months
      expect(r7.winBar, 9);
      expect(r7.level, InsightLevel.tip);
      expect(r7.body, contains('9 months is a calmer target'));
      expect(mixed(30000, 20000, 180000).report().runway.level, InsightLevel.win); // 9 months
      // exactly 30% non-salary is not "above 30%"
      final edge = mixed(35000, 15000, 120000).report().runway;
      expect(edge.winBar, 6);
      expect(edge.level, InsightLevel.win);
    });

    test(
      'win bar is 9 months when the non-salary share is above 30%, even from a single source',
      () {
        // A self-employed user: 100% "Business" income, 7 months of essentials covered.
        final fx = Fx(asOf);
        for (final m in fx.pastMonths(3)) {
          fx.month(m, income: 50000, incomeCat: 'Business', need: 20000, want: 10000);
        }
        fx.invest(DateTime(2025, 6, 1), 140000, ef);
        final r = fx.report().runway;
        expect(r.winBar, 9);
        expect(r.level, InsightLevel.tip);
      },
    );

    test('messages', () {
      final risk = run(base(liquid: 10000));
      expect(risk.body, contains('less than a month'));
      expect(risk.body, contains('₹10,000 vs ₹20,000/month'));
      final tip = run(base(liquid: 80000));
      expect(tip.body, contains('4 months of essentials are covered'));
      expect(tip.body, contains('Each extra ₹20,000'));
      final win = run(base(liquid: 140000));
      expect(win.body, contains('7 months of essentials'));
      expect(win.body, contains('time you own'));
    });

    test('hysteresis: a previous watch needs 3.5 months to become tip', () {
      final h = base(liquid: 64000).history(); // 3.2 months
      expect(MindsetMetrics.runway(h, previous: InsightLevel.watch).level, InsightLevel.watch);
      expect(MindsetMetrics.runway(h).level, InsightLevel.tip);
      final h2 = base(liquid: 70000).history(); // 3.5 months
      expect(MindsetMetrics.runway(h2, previous: InsightLevel.watch).level, InsightLevel.tip);
    });
  });

  group('A3 room for error', () {
    final h = keptRate(0.2).history();

    RoomForErrorResult a3({double core = 0, double rate = 0, double debtLoad = 0, double topShare = 1.0}) =>
        MindsetMetrics.roomForError(h,
            runway: RunwayResult(available: true, coreRunway: core, needMonthly: 1),
            savings: SavingsRateResult(available: true, rate: rate),
            debt: DebtPressureResult(available: true, debtLoad: debtLoad, foir: 0),
            topShare: topShare);

    test('component points follow the spec formula', () {
      final r = a3(core: 3, rate: 0.10, debtLoad: 0.4, topShare: 1.0);
      expect(r.runwayPts, closeTo(22.5, 1e-9));
      expect(r.savingsPts, closeTo(12.5, 1e-9));
      expect(r.debtPts, closeTo(4, 1e-9));
      expect(r.incomePts, closeTo(6, 1e-9));
      expect(r.score, 45);
      expect(r.weakest, 'low debt');
      expect(r.level, InsightLevel.watch);
      expect(r.title, contains('45/100'));
      expect(r.body, contains('Runway gives 23, savings 13, low debt 4, income 6'));
      expect(r.body, contains('weakest link is low debt'));
    });

    test('components are clamped', () {
      final r = a3(core: 12, rate: 0.5, debtLoad: 0, topShare: 0.5);
      expect(r.score, 100);
      expect(a3(core: 0, rate: -0.4, debtLoad: 3, topShare: 1).score, 6);
    });

    test('income: a single source (≥ 95%) gets 6 of 10 points', () {
      expect(a3(topShare: 0.95).incomePts, 6);
      expect(a3(topShare: 0.9499).incomePts, 10);
    });

    test('levels: <40 risk, 40–64 watch, 65–84 tip, ≥85 win', () {
      expect(a3(core: 6, rate: 0.112).score, 85);
      expect(a3(core: 6, rate: 0.112).level, InsightLevel.win);
      expect(a3(core: 6, rate: 0.104).score, 84);
      expect(a3(core: 6, rate: 0.104).level, InsightLevel.tip);
      expect(a3(core: 5.2).score, 65);
      expect(a3(core: 5.2).level, InsightLevel.tip);
      expect(a3(core: 5.0).score, 64);
      expect(a3(core: 5.0).level, InsightLevel.watch);
      expect(a3(rate: 0.112).score, 40);
      expect(a3(rate: 0.112).level, InsightLevel.watch);
      expect(a3(rate: 0.104).score, 39);
      expect(a3(rate: 0.104).level, InsightLevel.risk);
    });

    test('hidden when A2 is hidden', () {
      final r = MindsetMetrics.roomForError(h,
          runway: const RunwayResult(available: false, note: 'n'),
          savings: const SavingsRateResult(available: true, rate: 0.2),
          debt: const DebtPressureResult(available: true, debtLoad: 0, foir: 0),
          topShare: 1);
      expect(r.available, isFalse);
      expect(r.score, isNull);
      expect(r.note, isNotEmpty);
      final report = keptRate(0.3, months: 1).report();
      expect(report.runway.available, isFalse);
      expect(report.roomForError.available, isFalse);
    });
  });
}
