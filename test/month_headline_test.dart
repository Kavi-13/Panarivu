import 'package:budget_tracker/models/entry.dart';
import 'package:budget_tracker/models/insights.dart';
import 'package:budget_tracker/models/month_headline.dart';
import 'package:budget_tracker/models/month_summary.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fixtures.dart';

DateTime dec(int d) => DateTime(2026, 12, d);

MonthSummary month(List<Entry> es,
        {DateTime? today, int auto = 0, Map<String, int> budgets = const {}, int expected = 0}) =>
    MonthSummary(
      month: dec(1),
      today: today ?? dec(19),
      entries: es,
      budgets: budgets,
      noSpendDays: const {},
      autoLimit: auto,
      expectedIncome: expected,
    );

void main() {
  test('CUJ 1, real December: limit passed by ₹2,833.57, cash per day as second line, red', () {
    final h = MonthHeadline.of(month([inc(29850, dec(1)), inv(7500, dec(2)), exp(22198.57, dec(10))], auto: rs(19365)));
    expect(h.kind, HeadlineKind.limitPassed);
    expect(h.overByPaise, rs(2833.57));
    expect(h.cashLeftPaise, rs(151.43));
    expect(h.cashPerDayPaise, rs(151.43) ~/ 12);
    expect(h.days, 12);
    expect(h.tone, InsightLevel.risk);
  });

  test('CUJ 2: limit per day is lower than cash per day; neutral', () {
    final h = MonthHeadline.of(MonthSummary(
      month: DateTime(2026, 11),
      today: DateTime(2026, 11, 24),
      entries: [inc(43350, DateTime(2026, 11, 1)), inv(8500, DateTime(2026, 11, 2)), exp(20390, DateTime(2026, 11, 5))],
      budgets: {'Food & groceries': rs(24500)},
      noSpendDays: const {},
    ));
    expect(h.kind, HeadlineKind.perDay);
    expect(h.source, HeadlineSource.limit);
    expect(h.perDayPaise, rs(4110) ~/ 6);
    expect(h.tone, isNull);
  });

  test('tie goes to cash; cash lower picks cash', () {
    // income 31,000, spent 1,000, invested 0, limit 30,000: limit left = cash left = 30,000.
    final h = MonthHeadline.of(month([inc(31000, dec(1)), exp(1000, dec(2))], auto: rs(31000))); // both 30,000 left
    expect((h.kind, h.source), (HeadlineKind.perDay, HeadlineSource.cash));
    final c = MonthHeadline.of(month([inc(31000, dec(1)), exp(1000, dec(2)), inv(20000, dec(3))], auto: rs(30000)));
    expect(c.source, HeadlineSource.cash);
    expect(c.perDayPaise, rs(10000) ~/ 12);
  });

  test('partial income: limit only, neutral, no cash line', () {
    final h = MonthHeadline.of(month([inc(50, dec(2)), exp(3000, dec(2))], auto: rs(21000), expected: rs(30000)));
    expect((h.kind, h.source, h.tone, h.cashLeftPaise), (HeadlineKind.perDay, HeadlineSource.limit, null, null));
  });

  test('no limit and no income asks for income; income without limit uses cash', () {
    expect(MonthHeadline.of(month([exp(500, dec(2))])).kind, HeadlineKind.needIncome);
    final h = MonthHeadline.of(month([inc(12000, dec(1)), exp(500, dec(2))]));
    expect((h.kind, h.source, h.perDayPaise), (HeadlineKind.perDay, HeadlineSource.cash, rs(11500) ~/ 12));
  });

  test('cash passed or exactly used; tone thresholds at 5% and 10%', () {
    expect(MonthHeadline.of(month([inc(10000, dec(1)), exp(11000, dec(2))])).kind, HeadlineKind.incomePassed);
    expect(MonthHeadline.of(month([inc(10000, dec(1)), exp(10000, dec(2))])).kind, HeadlineKind.noCash);
    InsightLevel? toneLeft(num left) => MonthHeadline.of(month([inc(10000, dec(1)), exp(10000 - left, dec(2))])).tone;
    expect(toneLeft(499), InsightLevel.risk);
    expect(toneLeft(500), InsightLevel.watch);
    expect(toneLeft(999), InsightLevel.watch);
    expect(toneLeft(1000), isNull);
  });

  test('past month: left above, at and below zero', () {
    final jan = DateTime(2027, 1, 5);
    MonthHeadline past(num spent) => MonthHeadline.of(month([inc(10000, dec(1)), exp(spent, dec(2))], today: jan));
    expect((past(4000).kind, past(4000).cashLeftPaise), (HeadlineKind.monthEndLeft, rs(6000)));
    expect(past(10000).kind, HeadlineKind.monthEndLeft);
    expect((past(12000).kind, past(12000).overByPaise, past(12000).tone), (HeadlineKind.monthEndOver, rs(2000), InsightLevel.risk));
  });

  test('last day of the month counts as 1 day', () {
    final h = MonthHeadline.of(month([inc(31000, dec(1))], today: dec(31)));
    expect(h.days, 1);
    expect(h.perDayPaise, rs(31000));
  });
}

