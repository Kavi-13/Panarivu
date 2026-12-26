// Spec Part 4c, P0: base numbers keep cash and investing apart, the income title names the
// share it measures, and untagged spend is counted.
import 'package:budget_tracker/controllers/view_models.dart';
import 'package:budget_tracker/core/format.dart';
import 'package:budget_tracker/models/categories.dart';
import 'package:budget_tracker/models/entry.dart';
import 'package:budget_tracker/models/insights.dart';
import 'package:budget_tracker/models/ledger.dart';
import 'package:budget_tracker/models/month_summary.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fixtures.dart';

MonthSummary month(List<Entry> entries) => MonthSummary(
      month: DateTime(2026, 11),
      today: today,
      entries: entries,
      budgets: const {},
      noSpendDays: const {},
    );

List<Insight> feed(MonthSummary m) =>
    InsightEngine.build(month: m, ledger: Ledger.from([], []), investGoal: 0, investedThisMonth: 0, investStreak: 0);

void main() {
  test('invested % and cash left % are separate (the ₹151 month)', () {
    final m = month([inc(29850, n(1)), exp(22198, n(2)), inv(7500, n(3))]);
    expect(m.investedRatio, closeTo(0.2513, 0.0001));
    expect(m.cashLeftRatio, closeTo(0.0051, 0.0001));
    final p = (months: 1, income: m.income, spent: m.spent, invested: m.invested);
    expect(p.investedRatio, m.investedRatio);
    expect(p.cashLeftRatio, m.cashLeftRatio);
    expect(month([exp(10, n(2))]).cashLeftRatio, isNull, reason: 'no income');
  });

  test('the 20% win needs investing of 20%+ and cash left of 10%+', () {
    bool win(MonthSummary m) => feed(m).any((i) => i.id == InsightIds.keptTarget);
    expect(win(month([inc(29850, n(1)), exp(22198, n(2)), inv(7500, n(3))])), isFalse, reason: '₹151 cash is no win');
    final good = feed(month([inc(100000, n(1)), exp(60000, n(2)), inv(25000, n(3))]));
    final w = good.firstWhere((i) => i.id == InsightIds.keptTarget);
    expect(w.title, 'You invested 25% and kept 15% as cash');
  });

  test('income title names the second source and its share', () {
    final out = feed(month([inc(28350, n(1)), inc(15000, n(2), 'AU'), exp(1000, n(3))]));
    final i = out.firstWhere((i) => i.id == InsightIds.incomeConcentration);
    expect(i.title, 'AU brings 35% of your income');
  });

  test('untagged spend = Unknown expenses + pending UPI payments', () {
    final pending = Entry(kind: EntryKind.expense, amountPaise: rs(450), day: dayKey(n(5)), category: 'Food & groceries', pending: true);
    final m = month([inc(29850, n(1)), exp(1240, n(4), Categories.unknown), pending, exp(500, n(6))]);
    expect(m.unknownSpent, rs(1240));
    expect(m.pendingSpent, rs(450));
    expect(m.untaggedSpent, rs(1690));
    expect(m.spent, rs(2190), reason: 'still counted as spent');
  });
}
