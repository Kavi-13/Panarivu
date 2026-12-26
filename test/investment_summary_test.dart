import 'package:budget_tracker/models/entry.dart';
import 'package:budget_tracker/models/investment_summary.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fixtures.dart';

InvestmentSummary make(List<Entry> inv, {DateTime? month}) => InvestmentSummary(
      investments: inv,
      currentMonth: month ?? DateTime(2026, 11, 24),
      monthlyGoal: rs(7500),
    );

void main() {
  final entries = [
    inv(5000, DateTime(2026, 6, 5)),
    // July empty: breaks the streak
    inv(5000, DateTime(2026, 8, 5)),
    inv(5000, DateTime(2026, 9, 5)),
    inv(2000, DateTime(2026, 9, 20), 'Emergency fund'),
    inv(5000, DateTime(2026, 10, 5)),
    inv(7500, DateTime(2026, 11, 2)),
    inv(1000, DateTime(2026, 11, 15), 'Emergency fund'),
  ];

  test('total and byCategory (sorted desc)', () {
    final s = make(entries);
    expect(s.total, rs(30500));
    expect(s.byCategory.keys.toList(), ['Mutual fund SIP', 'Emergency fund']);
    expect(s.byCategory['Mutual fund SIP'], rs(27500));
    expect(s.byCategory['Emergency fund'], rs(3000));
  });

  test('thisMonth and thisMonthEntries', () {
    final s = make(entries);
    expect(s.thisMonth, rs(8500));
    expect(s.thisMonthEntries.map((e) => e.amountPaise).toList(), [rs(7500), rs(1000)]);
    expect(s.lastSix.length, 6);
    expect(s.lastSix.first.month, DateTime(2026, 6));
  });

  test('streak: a gap month breaks it', () {
    expect(make(entries).streak, 4); // Aug, Sep, Oct, Nov
  });

  test('streak: empty current month counts from previous', () {
    final s = make(entries, month: DateTime(2026, 12, 3));
    expect(s.thisMonth, 0);
    expect(s.streak, 4);
  });

  test('streak: two empty months → 0; no investments → 0', () {
    expect(make(entries, month: DateTime(2027, 1, 3)).streak, 0);
    expect(make([]).streak, 0);
  });
}
