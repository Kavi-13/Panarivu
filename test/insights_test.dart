import 'package:budget_tracker/models/entry.dart';
import 'package:budget_tracker/models/insights.dart';
import 'package:budget_tracker/models/investment_summary.dart';
import 'package:budget_tracker/models/ledger.dart';
import 'package:budget_tracker/models/month_summary.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fixtures.dart';

void main() {
  final entries = SampleMonth.entries();
  final month = MonthSummary(
    month: DateTime(2026, 11),
    today: today,
    entries: entries,
    budgets: SampleMonth.budgets,
    categoryKinds: SampleMonth.categoryKinds,
    noSpendDays: SampleMonth.noSpend(),
  );
  final ledger = Ledger.from([SampleMonth.ravi], SampleMonth.ledgerEntries());
  final investment = InvestmentSummary(
    investments: entries.where((x) => x.kind == EntryKind.investment).toList(),
    currentMonth: today,
    monthlyGoal: rs(7500),
  );
  final insights = InsightEngine.build(
    month: month,
    ledger: ledger,
    investGoal: rs(7500),
    investedThisMonth: investment.thisMonth,
    investStreak: investment.streak,
  );

  Insight find(bool Function(Insight) f) => insights.firstWhere(f, orElse: () => fail('not found in:\n'
      '${insights.map((i) => '${i.level.name}: ${i.title} | ${i.body}').join('\n')}'));

  test('sample month sanity', () {
    expect(month.income, rs(43350));
    expect(month.spent, rs(20390));
    expect(month.invested, rs(8500));
    expect(month.missedDays, [3, 10, 17]);
  });

  test('income concentration: AU at 35%, risk', () {
    final i = find((i) => i.title.contains('35%'));
    expect(i.level, InsightLevel.risk);
    expect(i.body, contains('AU is 35%'));
    expect(i.body, contains('does not cover'));
  });

  test('concentration is watch when the main income covers everything', () {
    final m = MonthSummary(
      month: DateTime(2026, 11),
      today: today,
      entries: [inc(28350, n(1)), inc(15000, n(2), 'AU'), exp(1000, n(3))],
      budgets: const {},
      noSpendDays: const {},
    );
    final out = InsightEngine.build(
        month: m, ledger: Ledger.from([], []), investGoal: 0, investedThisMonth: 0, investStreak: 0);
    expect(out.firstWhere((i) => i.title.contains('35%')).level, InsightLevel.watch);
  });

  test('Saturdays watch insight', () {
    final i = find((i) => i.title.startsWith('Saturdays'));
    expect(i.level, InsightLevel.watch);
    expect(i.action, InsightAction.budgets);
    expect(i.body, contains('₹3,650')); // (5200 + 2650 + 3100) / 3
  });

  test('budgets full: Recharge & bills over by ₹40 (only one)', () {
    final i = find((i) => i.body.contains('over by ₹40'));
    expect(i.level, InsightLevel.watch);
    expect(i.title, 'One budget is full');
    expect(i.body, contains('Recharge & bills'));
  });

  test('receivable aging ≥ 30 days', () {
    final i = find((i) => i.title.contains('owes you'));
    expect(i.title, 'Ravi Kumar owes you for 38 days');
    expect(i.body, contains('₹1,500'));
    expect(i.action, InsightAction.people);
  });

  test('no aging insight for a receivable under 30 days', () {
    final l = Ledger.from([SampleMonth.ravi], [e(EntryKind.lent, 500, n(1), person: 1)]);
    final out = InsightEngine.build(month: month, ledger: l, investGoal: 0, investedThisMonth: 0, investStreak: 0);
    expect(out.where((i) => i.title.contains('owes you')), isEmpty);
  });

  test('missed days tip', () {
    final i = find((i) => i.title == '3 days not logged');
    expect(i.level, InsightLevel.tip);
    expect(i.body, contains('3, 10, 17 Nov'));
    expect(i.body, contains('3 of them were Tuesdays'));
    expect(i.action, InsightAction.home);
  });

  test('pay-yourself-first win', () {
    final i = find((i) => i.title.startsWith('Paid yourself first'));
    expect(i.level, InsightLevel.win);
    expect(i.body, contains('₹8,500'));
  });

  test('ordering risk → watch → tip → win', () {
    final levels = insights.map((i) => i.level.index).toList();
    expect(levels, orderedEquals([...levels]..sort()));
    expect(insights.first.level, InsightLevel.risk);
    expect(insights.last.level, InsightLevel.win);
    expect(insights.map((i) => i.level).toSet(), InsightLevel.values.toSet());
  });

  test('goal not met in current month is a tip', () {
    final out = InsightEngine.build(
        month: month, ledger: ledger, investGoal: rs(10000), investedThisMonth: rs(8500), investStreak: 3);
    expect(out.any((i) => i.level == InsightLevel.tip && i.title == 'Investment goal not met yet'), isTrue);
  });
}
