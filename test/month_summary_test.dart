import 'package:budget_tracker/core/format.dart';
import 'package:budget_tracker/models/bulk_split.dart';
import 'package:budget_tracker/models/categories.dart';
import 'package:budget_tracker/models/entry.dart';
import 'package:budget_tracker/models/month_summary.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fixtures.dart';

MonthSummary summary(
  List<Entry> entries, {
  DateTime? month,
  DateTime? now,
  Map<String, int> budgets = const {},
  Map<String, Need> kinds = SampleMonth.categoryKinds,
  Set<int> noSpend = const {},
}) =>
    MonthSummary(
      month: month ?? DateTime(2026, 11),
      today: now ?? today,
      entries: entries,
      budgets: budgets,
      categoryKinds: kinds,
      noSpendDays: noSpend,
    );

void main() {
  group('totals', () {
    final s = summary([
      inc(30000, n(1)),
      inc(5000, n(3), 'AU'),
      e(EntryKind.repayment, 2000, n(4), person: 1),
      e(EntryKind.lent, 1000, n(4), person: 1),
      e(EntryKind.borrowed, 700, n(4), person: 2),
      e(EntryKind.paidBack, 300, n(5), person: 2),
      inv(5000, n(2)),
      exp(400, n(2), 'Transport'),
      exp(1200, n(2), 'Outing'),
      exp(800, n(5), 'Outing'),
      exp(100, n(6), 'Health'),
    ]);

    test('income excludes repayment; investment is not spent', () {
      expect(s.income, rs(35000));
      expect(s.spent, rs(2500));
      expect(s.invested, rs(5000));
    });

    test('spentByCategory sorted desc', () {
      expect(s.spentByCategory.keys.toList(), ['Outing', 'Transport', 'Health']);
      expect(s.spentByCategory['Outing'], rs(2000));
      expect(s.incomeByCategory.keys.toList(), ['Salary', 'AU']);
    });

    test('dailySpent only counts expenses', () {
      expect(s.dailySpent, {2: rs(1600), 5: rs(800), 6: rs(100)});
    });
  });

  group('dayState', () {
    test('current month (today = 24)', () {
      final s = summary([exp(10, n(1)), inv(10, n(2)), exp(10, n(24))], noSpend: {nov(3)});
      expect(s.isCurrentMonth, isTrue);
      expect(s.lastLoggableDay, 24);
      expect(s.dayState(1), DayState.logged);
      expect(s.dayState(2), DayState.logged, reason: 'any entry kind counts as logged');
      expect(s.dayState(3), DayState.noSpend);
      expect(s.dayState(4), DayState.missed);
      expect(s.dayState(24), DayState.logged);
      expect(s.dayState(25), DayState.future);
      expect(s.dayState(30), DayState.future);
      expect(s.missedDays, [for (var d = 4; d <= 23; d++) d]);
      expect(s.loggedDayCount, 4);
      expect(s.noSpendDayList, [3]);
    });

    test('today unlogged is missed', () {
      final s = summary([exp(10, n(1))]);
      expect(s.dayState(24), DayState.missed);
    });

    test('past month: all days loggable', () {
      final oct = DateTime(2026, 10);
      final s = summary([exp(10, DateTime(2026, 10, 31))], month: oct);
      expect(s.isPastMonth, isTrue);
      expect(s.lastLoggableDay, 31);
      expect(s.dayState(31), DayState.logged);
      expect(s.dayState(30), DayState.missed);
      expect(s.missedDays.length, 30);
    });

    test('a month with only a salary split: every past day is missed, income includes the split', () {
      final split = BulkSplit.entries(
          totalPaise: rs(28350), month: DateTime(2026, 11), kind: EntryKind.income, category: 'Salary', batchId: 1);
      final s = summary(split);
      expect(s.income, rs(28350));
      expect(s.incomeByCategory, {'Salary': rs(28350)});
      expect(s.spent, 0);
      expect(s.missedDays, [for (var d = 1; d <= 24; d++) d]);
      expect(s.loggedDayCount, 0);
      expect(s.dayState(25), DayState.future);
      expect(s.cashLeftRatio, 1.0);
      expect(s.investedRatio, 0.0);
    });

    test('past month with only a split: all days missed', () {
      final oct = DateTime(2026, 10);
      final split = BulkSplit.entries(totalPaise: rs(31000), month: oct, kind: EntryKind.income, category: 'Salary', batchId: 1);
      final s = summary(split, month: oct);
      expect(s.missedDays.length, 31);
      expect(s.income, rs(31000));
    });

    test('a day with a split + a manual expense is logged; split + no-spend is no-spend', () {
      final split = BulkSplit.entries(
          totalPaise: rs(28350), month: DateTime(2026, 11), kind: EntryKind.income, category: 'Salary', batchId: 1);
      final s = summary([...split, exp(120, n(5)), inc(500, n(6), 'Gift')], noSpend: {nov(7)});
      expect(s.dayState(5), DayState.logged);
      expect(s.dayState(6), DayState.logged, reason: 'a manual income counts');
      expect(s.dayState(7), DayState.noSpend);
      expect(s.dayState(4), DayState.missed);
      expect(s.loggedDayCount, 3);
      expect(s.missedDays.length, 21);
      expect(s.income, rs(28350 + 500));
      expect(s.spent, rs(120));
      expect(s.dailySpent, {5: rs(120)});
    });

    test('a bulk expense split counts in spent but does not log days', () {
      final rent = BulkSplit.entries(
          totalPaise: rs(15000), month: DateTime(2026, 11), kind: EntryKind.expense, category: 'Rent', batchId: 2);
      final s = summary(rent);
      expect(s.spent, rs(15000));
      expect(s.missedDays.length, 24);
    });

    test('future month: everything future', () {
      final s = summary([], month: DateTime(2026, 12));
      expect(s.isCurrentMonth, isFalse);
      expect(s.isPastMonth, isFalse);
      expect(s.lastLoggableDay, 0);
      expect(s.dayState(1), DayState.future);
      expect(s.missedDays, isEmpty);
    });
  });

  group('safePerDay', () {
    test('(budget - spent) / daysLeft, daysLeft = 30 - 24 = 6', () {
      final s = summary([exp(4000, n(3))], budgets: {'Food & groceries': rs(10000)});
      expect(s.daysLeft, 6);
      expect(s.budgetLeft, rs(6000));
      expect(s.safePerDay, rs(1000));
    });

    test('0 when over budget', () {
      final s = summary([exp(12000, n(3))], budgets: {'Food & groceries': rs(10000)});
      expect(s.safePerDay, 0);
    });

    test('null with no budget', () {
      expect(summary([exp(10, n(3))]).safePerDay, isNull);
    });

    test('null in a past month', () {
      final s = summary([], month: DateTime(2026, 10), budgets: {'Food & groceries': rs(10000)});
      expect(s.daysLeft, 0);
      expect(s.safePerDay, isNull);
    });

    test('last day of month never divides by zero', () {
      final s = summary([], now: DateTime(2026, 11, 30), budgets: {'Outing': rs(600)});
      expect(s.daysLeft, 1);
      expect(s.safePerDay, rs(600));
    });
  });

  group('ratios', () {
    test('invested and cash-left ratios are null without income', () {
      expect(summary([exp(10, n(1))]).cashLeftRatio, isNull);
      expect(summary([exp(10, n(1))]).investedRatio, isNull);
      expect(summary([exp(10, n(1))]).needsRatio, 0);
    });

    test('invested / cash left / needs / wants', () {
      final s = summary([
        inc(10000, n(1)),
        exp(3000, n(2), 'Food & groceries'), // need
        exp(1000, n(2), 'Recharge & bills'), // need
        exp(1500, n(3), 'Outing'), // want
        exp(500, n(3), 'Shopping'), // want
        inv(2000, n(4)), // not spent
      ]);
      expect(s.investedRatio, closeTo(0.2, 1e-9));
      expect(s.cashLeftRatio, closeTo(0.2, 1e-9), reason: 'investing is not cash');
      expect(s.needsRatio, closeTo(0.4, 1e-9));
      expect(s.wantsRatio, closeTo(0.2, 1e-9));
    });

    test('needs/wants follow categoryKinds, not the name', () {
      final entries = [inc(10000, n(1)), exp(3000, n(2), 'Outing'), exp(1000, n(2), 'Food & groceries')];
      final s = summary(entries, kinds: const {'Outing': Need.need, 'Food & groceries': Need.want});
      expect(s.needsRatio, closeTo(0.3, 1e-9));
      expect(s.wantsRatio, closeTo(0.1, 1e-9));
    });

    test('unknown category counts as want', () {
      final s = summary([
        inc(10000, n(1)),
        exp(2000, n(2), 'Food & groceries'), // need
        exp(500, n(2), 'Pet care'), // not in categoryKinds
        e(EntryKind.expense, 500, n(3)), // no category at all → "Other"
      ]);
      expect(s.needsRatio, closeTo(0.2, 1e-9));
      expect(s.wantsRatio, closeTo(0.1, 1e-9));
      final none = summary([inc(1000, n(1)), exp(100, n(2), 'Food & groceries')], kinds: const {});
      expect(none.needsRatio, 0);
      expect(none.wantsRatio, closeTo(0.1, 1e-9));
    });
  });

  group('MonthTotal.lastMonths', () {
    test('across a year boundary (Jan → Aug..Jan)', () {
      final entries = [
        exp(100, DateTime(2025, 7, 31)), // outside the window
        exp(200, DateTime(2025, 8, 1)),
        inc(1000, DateTime(2025, 12, 31)),
        inv(300, DateTime(2026, 1, 1)),
        exp(50, DateTime(2026, 1, 31)),
        exp(999, DateTime(2026, 2, 1)), // outside the window
      ];
      final t = MonthTotal.lastMonths(entries, DateTime(2026, 1, 15), 6);
      expect(t.map((m) => m.month).toList(), [
        DateTime(2025, 8),
        DateTime(2025, 9),
        DateTime(2025, 10),
        DateTime(2025, 11),
        DateTime(2025, 12),
        DateTime(2026, 1),
      ]);
      expect(t.first.spent, rs(200));
      expect(t[4].income, rs(1000));
      expect(t.last.invested, rs(300));
      expect(t.last.spent, rs(50));
      expect(t.fold<int>(0, (a, m) => a + m.spent), rs(250));
    });
  });

  test('month and today are normalised', () {
    final s = summary([], month: DateTime(2026, 11, 17, 8), now: DateTime(2026, 11, 24, 22));
    expect(s.month, DateTime(2026, 11));
    expect(s.today, DateTime(2026, 11, 24));
    expect(dayKey(s.today), nov(24));
  });
}
