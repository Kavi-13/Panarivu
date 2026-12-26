import 'package:budget_tracker/core/format.dart';
import 'package:budget_tracker/models/categories.dart';
import 'package:budget_tracker/models/entry.dart';
import 'package:budget_tracker/models/goals.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fixtures.dart';

/// An investment linked (or not) to a goal. [mg] is grams × 1000 for gram categories.
Entry put(String cat, DateTime day, {num rupees = 1000, int? mg, int? goal}) => Entry(
    kind: EntryKind.investment, amountPaise: rs(rupees), day: dayKey(day), category: cat, quantityMg: mg, goalId: goal);

const units = {'Gold': MeasureUnit.grams, 'Silver': MeasureUnit.grams, 'Cash': MeasureUnit.rupees};
MeasureUnit unitOf(String c) => units[c] ?? MeasureUnit.rupees;

void main() {
  // The 60th-wedding example from the design: 8 g gold + 250 g silver + ₹60,000 cash.
  final wedding = Goal(
    id: 1,
    name: "Amma & Appa's 60th wedding",
    startDay: dayKey(DateTime(2026, 1, 1)),
    targetDay: dayKey(DateTime(2027, 8, 15)),
    onHome: true,
    targets: [
      GoalTarget(category: 'Gold', amount: 8000), // 8 g in mg
      GoalTarget(category: 'Silver', amount: 250000), // 250 g
      GoalTarget(category: 'Cash', amount: rs(60000)),
    ],
  );
  final today = DateTime(2026, 12, 26);

  group('GoalProgress', () {
    final entries = [
      put('Gold', DateTime(2026, 2, 10), mg: 2000, goal: 1),
      put('gold', DateTime(2026, 6, 5), mg: 1500, goal: 1), // name case does not matter
      put('Gold', DateTime(2026, 7, 1), mg: 1000), // not linked to the goal
      put('Gold', DateTime(2026, 7, 2), mg: 700, goal: 2), // another goal
      put('Silver', DateTime(2026, 3, 3), mg: 120000, goal: 1),
      put('Cash', DateTime(2026, 4, 4), rupees: 24000, goal: 1),
      put('Cash', DateTime(2025, 12, 20), rupees: 5000, goal: 1), // before the start date
    ];
    final p = GoalProgress.of(wedding, entries, unitOf, today);

    test('counts only linked investments of each category from the start date', () {
      expect([for (final t in p.targets) t.have], [3500, 120000, rs(24000)]);
      expect([for (final t in p.targets) t.unit], [MeasureUnit.grams, MeasureUnit.grams, MeasureUnit.rupees]);
      expect([for (final t in p.targets) t.remaining], [4500, 130000, rs(36000)]);
    });

    test('pace per month over the whole months left, rounded up (0.01 g, ₹1)', () {
      expect(p.monthsLeft, 7); // 26 Dec 2026 → 15 Aug 2027
      expect(p.daysLeft, 232);
      // 4.5 g / 7 = 0.643 g → 0.65 g; 130 g / 7 = 18.58 g → 18.58 g; ₹36,000 / 7 = ₹5,142.86 → ₹5,143
      expect([for (final t in p.targets) t.perMonth], [650, 18580, rs(5143)]);
      expect(p.status, GoalStatus.active);
    });

    test('fraction is capped at 1 and a reached target needs nothing more', () {
      final rich = GoalProgress.of(wedding, [put('Gold', DateTime(2026, 5, 5), mg: 9000, goal: 1)], unitOf, today);
      final gold = rich.targets.first;
      expect(gold.fraction, 1.0);
      expect(gold.remaining, 0);
      expect(gold.perMonth, 0);
      expect(rich.status, GoalStatus.active); // silver and cash still open
    });

    test('done when every target is reached, even before the date', () {
      final all = [
        put('Gold', DateTime(2026, 5, 5), mg: 8000, goal: 1),
        put('Silver', DateTime(2026, 5, 5), mg: 250000, goal: 1),
        put('Cash', DateTime(2026, 5, 5), rupees: 60000, goal: 1),
      ];
      expect(GoalProgress.of(wedding, all, unitOf, today).status, GoalStatus.done);
    });

    test('missed after the target date when not reached; it keeps counting', () {
      final late = GoalProgress.of(wedding, entries, unitOf, DateTime(2027, 8, 16));
      expect(late.status, GoalStatus.missed);
      expect(late.monthsLeft, 0);
      expect(late.targets.first.perMonth, isNull);
      expect(late.targets.first.have, 3500);
      // An investment made after the date still counts toward the missed goal.
      final after = [...entries, put('Gold', DateTime(2027, 9, 1), mg: 1000, goal: 1)];
      expect(GoalProgress.of(wedding, after, unitOf, DateTime(2027, 9, 2)).targets.first.have, 4500);
    });

    test('less than a month left still asks for the rest within one month', () {
      final close = GoalProgress.of(wedding, entries, unitOf, DateTime(2027, 8, 1));
      expect(close.monthsLeft, 1);
      expect(close.targets.first.perMonth, 4500);
    });
  });

  group('Goals', () {
    Goal g(int id, DateTime target, {bool home = true, List<String> cats = const ['Cash'], DateTime? start}) => Goal(
        id: id,
        name: 'G$id',
        startDay: dayKey(start ?? DateTime(2026, 1, 1)),
        targetDay: dayKey(target),
        onHome: home,
        targets: [for (final c in cats) GoalTarget(category: c, amount: 1)]);

    test('Home shows goals switched on, nearest target date first, at most 3', () {
      final list = [
        g(1, DateTime(2028, 1, 1)),
        g(2, DateTime(2027, 1, 1)),
        g(3, DateTime(2027, 6, 1), home: false),
        g(4, DateTime(2027, 3, 1)),
        g(5, DateTime(2027, 2, 1)),
      ];
      expect([for (final x in Goals.forHome(list)) x.id], [2, 5, 4]);
    });

    test('an investment can go to goals that need its category and are open on its day', () {
      final list = [
        g(1, DateTime(2027, 8, 15), cats: ['Gold', 'Cash']),
        g(2, DateTime(2027, 3, 31), cats: ['cash']),
        g(3, DateTime(2026, 6, 30), cats: ['Cash']), // date passed: still open until done
        g(4, DateTime(2027, 8, 15), cats: ['Silver']),
        g(5, DateTime(2027, 8, 15), cats: ['Cash'], start: DateTime(2027, 1, 1)), // not started
      ];
      final day = dayKey(DateTime(2026, 12, 26));
      expect([for (final x in Goals.forInvestment(list, 'Cash', day)) x.id], [1, 2, 3]);
      expect([for (final x in Goals.forInvestment(list, 'Cash', day, done: {3})) x.id], [1, 2],
          reason: 'a finished goal is not offered');
      expect([for (final x in Goals.forInvestment(list, 'Gold', day)) x.id], [1]);
      expect(Goals.forInvestment(list, 'FD / RD', day), isEmpty);
    });

    test('check: name, dates and targets', () {
      final ok = g(1, DateTime(2027, 1, 1));
      expect(Goals.check(ok), isNull);
      expect(Goals.check(ok.copyWith(name: '  ')), 'Give the goal a name');
      expect(Goals.check(ok.copyWith(targetDay: ok.startDay)), 'The target date must be after the start date');
      expect(Goals.check(ok.copyWith(targets: [])), 'Add at least one target');
      expect(
          Goals.check(ok.copyWith(targets: [GoalTarget(category: 'Cash', amount: 1), GoalTarget(category: 'cash', amount: 2)])),
          'Each category can be used once in a goal');
      expect(Goals.check(ok.copyWith(targets: [GoalTarget(category: 'Cash', amount: 0)])), 'Enter an amount for Cash');
    });
  });

  group('grams format', () {
    test('shows up to 3 decimals, trailing zeros dropped', () {
      expect(grams(8000), '8 g');
      expect(grams(3500), '3.5 g');
      expect(grams(650), '0.65 g');
      expect(grams(1234), '1.234 g');
      expect(grams(250000), '250 g');
    });

    test('parses positive grams with up to 3 decimals into milligrams', () {
      expect(parseMg('3.5'), 3500);
      expect(parseMg(' 8 '), 8000);
      expect(parseMg('0.001'), 1);
      expect(parseMg('1,000'), 1000000);
      expect(parseMg('0'), isNull);
      expect(parseMg('1.2345'), isNull);
      expect(parseMg('abc'), isNull);
      expect(parseMg(''), isNull);
    });

    test('a target amount reads in its unit', () {
      expect(MeasureUnit.grams.format(3500), '3.5 g');
      expect(MeasureUnit.rupees.format(rs(60000)), '₹60,000');
      expect(MeasureUnit.grams.parse('8'), 8000);
      expect(MeasureUnit.rupees.parse('60000'), rs(60000));
    });
  });

  group('goal pace (spec Part 4c G1)', () {
    final entries = [
      put('Gold', DateTime(2026, 2, 10), mg: 2000, goal: 1),
      put('Gold', DateTime(2026, 6, 5), mg: 1500, goal: 1),
      put('Cash', DateTime(2026, 4, 4), rupees: 24000, goal: 1),
    ];
    final p = GoalProgress.of(wedding, entries, unitOf, today);

    test('on-track line is a straight line from start to target date', () {
      final gold = p.targets.first;
      expect(gold.expected, 4860); // 8 g × 359 / 591 days
      expect(gold.pace, -1360);
      expect(gold.behind, isTrue);
      expect(p.targets.last.pace, rs(24000) - rs(36447), reason: 'expected rounded to ₹1');
      expect(p.behind, isTrue);
    });

    test('a target ahead of the line is not behind; a goal is behind only past 2%', () {
      final rich = GoalProgress.of(wedding, [...entries, put('Gold', DateTime(2026, 7, 1), mg: 1400, goal: 1)], unitOf, today);
      expect(rich.targets.first.behind, isFalse); // 4.9 g ≥ 4.86 g
      final close = GoalProgress.of(
          wedding.copyWith(targets: [const GoalTarget(category: 'Gold', amount: 8000)]),
          [put('Gold', DateTime(2026, 7, 1), mg: 4800, goal: 1)], unitOf, today);
      expect(close.targets.first.behind, isTrue);
      expect(close.behind, isFalse, reason: '60 mg behind is under 2% of 8 g');
    });

    test('likely finish at the pace since the start; range from the last 3 months', () {
      final gold = p.targets.first;
      expect((gold.likely!.year, gold.likely!.month), (2028, 4));
      expect(gold.earliest, isNull, reason: 'nothing linked in Sep–Nov, so no fastest month');
      expect(gold.latest, isNull);
      final recent = GoalProgress.of(wedding, [
        ...entries,
        put('Gold', DateTime(2026, 9, 3), mg: 500, goal: 1),
        put('Gold', DateTime(2026, 10, 3), mg: 1000, goal: 1),
        put('Gold', DateTime(2026, 11, 3), mg: 250, goal: 1),
      ], unitOf, today).targets.first;
      // 2.75 g left: fastest 1 g/month → ~3 months; slowest 0.25 g/month → 11 months
      expect((recent.earliest!.year, recent.earliest!.month), (2027, 3));
      expect((recent.latest!.year, recent.latest!.month), (2027, 11));
    });

    test('range ignores months before the start and keeps earliest ≤ likely ≤ latest', () {
      final oct = wedding.copyWith(startDay: dayKey(DateTime(2026, 9, 20)), targets: [GoalTarget(category: 'Cash', amount: rs(200000))]);
      final t = GoalProgress.of(oct, [
        for (final m in [10, 11, 12]) put('Cash', DateTime(2026, m, 1), rupees: 5000, goal: 1),
      ], unitOf, today).targets.single;
      expect(t.latest, isNotNull, reason: 'September is before the goal started; it is not a ₹0 month');
      expect(t.earliest!.isAfter(t.likely!), isFalse);
      expect(t.likely!.isAfter(t.latest!), isFalse);
    });

    test('no likely finish before 61 days or with nothing put in', () {
      final fresh = GoalProgress.of(wedding.copyWith(startDay: dayKey(DateTime(2026, 12, 1))), entries, unitOf, today);
      expect(fresh.targets.first.likely, isNull);
      expect(GoalProgress.of(wedding, const [], unitOf, today).targets.first.likely, isNull);
    });

    test('plan: what goals need a month vs what was linked (last 3 complete months)', () {
      final all = [
        ...entries,
        for (final m in [9, 10, 11]) ...[
          put('Cash', DateTime(2026, m, 5), rupees: 2000, goal: 1),
          put('Mutual fund SIP', DateTime(2026, m, 6), rupees: 5500),
        ],
      ];
      final progress = GoalProgress.of(wedding, all, unitOf, today);
      final plan = Goals.plan([progress], all, today);
      expect(plan.rupeesPerMonth, progress.targets.last.perMonth);
      expect(plan.gramsPerMonth, progress.targets[0].perMonth! + progress.targets[1].perMonth!);
      expect(plan.linkedPerMonth, rs(2000));
      expect(plan.unlinkedPerMonth, rs(5500));
      expect(plan.shortBy, plan.rupeesPerMonth - rs(2000));
      expect(plan.investsPerMonth, rs(7500));
    });

    test('plan counts as linked only rupee targets of active goals', () {
      final all = [
        for (final m in [9, 10, 11]) ...[
          put('Gold', DateTime(2026, m, 5), rupees: 10000, mg: 1000, goal: 1), // a gram target
          put('Cash', DateTime(2026, m, 6), rupees: 900, goal: 7), // a deleted goal
        ],
      ];
      final plan = Goals.plan([GoalProgress.of(wedding, all, unitOf, today)], all, today);
      expect(plan.linkedPerMonth, 0);
      expect(plan.unlinkedPerMonth, rs(10900));
    });
  });
}
