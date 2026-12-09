import 'package:budget_tracker/models/entry.dart';
import 'package:budget_tracker/models/ledger.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fixtures.dart';

const ravi = Person(id: 1, name: 'Ravi');
const asha = Person(id: 2, name: 'Asha');
const noone = Person(id: 3, name: 'Nobody');

Entry lent(num r, int d, [int p = 1]) => e(EntryKind.lent, r, n(d), person: p);
Entry repay(num r, int d, [int p = 1]) => e(EntryKind.repayment, r, n(d), person: p);

void main() {
  test('lent then partial repayment', () {
    final l = Ledger.from([ravi], [lent(3500, 2), repay(2000, 10)]);
    final b = l.of(1)!;
    expect(b.owesYou, rs(1500));
    expect(b.youOwe, 0);
    expect(b.net, rs(1500));
    expect(b.openSinceDay, nov(2));
  });

  test('full repayment settles and clears openSinceDay', () {
    final l = Ledger.from([ravi], [lent(3500, 2), repay(2000, 10), repay(1500, 12)]);
    expect(l.of(1)!.owesYou, 0);
    expect(l.of(1)!.openSinceDay, isNull);
    expect(l.peopleOwingYou, 0);
    expect(l.totalOwedToYou, 0);
  });

  test('openSinceDay restarts on a new loan after full settle', () {
    final l = Ledger.from([ravi], [lent(1000, 1), repay(1000, 5), lent(400, 8), lent(100, 9)]);
    expect(l.of(1)!.owesYou, rs(500));
    expect(l.of(1)!.openSinceDay, nov(8));
  });

  test('input order does not matter (sorted by day)', () {
    final l = Ledger.from([ravi], [lent(400, 8), repay(1000, 5), lent(1000, 1)]);
    expect(l.of(1)!.owesYou, rs(400));
    expect(l.of(1)!.openSinceDay, nov(8));
  });

  test('same-day settle + new loan keeps saved order (repayment then lent)', () {
    // Quick entry saves Income (repayment) before Receivable (lent) on the same day.
    // Enough filler entries to force a non-insertion sort.
    final filler = [for (var i = 0; i < 60; i++) e(EntryKind.expense, 1, n(1 + i % 28))];
    var id = 1;
    final entries = [
      lent(1000, 1),
      ...filler,
      repay(1000, 10),
      lent(400, 10),
    ].map((x) => x.copyWith(id: id++)).toList();
    final l = Ledger.from([ravi], entries);
    expect(l.of(1)!.owesYou, rs(400));
    expect(l.of(1)!.openSinceDay, nov(10));
  });

  test('borrowed and paid back', () {
    final l = Ledger.from([asha], [
      e(EntryKind.borrowed, 5000, n(1), person: 2),
      e(EntryKind.paidBack, 2000, n(6), person: 2),
    ]);
    final b = l.of(2)!;
    expect(b.youOwe, rs(3000));
    expect(b.owesYou, 0);
    expect(b.net, -rs(3000));
    expect(b.openSinceDay, isNull);
  });

  test('totals, counts, ordering and lookups', () {
    final l = Ledger.from([ravi, asha, noone], [
      lent(3500, 1),
      repay(2000, 10),
      e(EntryKind.borrowed, 5000, n(1), person: 2),
      lent(200, 3, 2),
      e(EntryKind.expense, 999, n(1), person: 1), // not a ledger kind
    ]);
    // Lending Asha ₹200 while owing her ₹5000 nets to owing ₹4800.
    expect(l.totalOwedToYou, rs(1500));
    expect(l.totalYouOwe, rs(4800));
    expect(l.peopleOwingYou, 1);
    expect(l.peopleYouOwe, 1);
    expect(l.balances.map((b) => b.person.name).toList(), ['Asha', 'Ravi', 'Nobody']);
    expect(l.of(3)!.net, 0);
    expect(l.of(null), isNull);
    expect(l.of(42), isNull);
  });

  test('one person is never on both sides; lent/borrowed net each other', () {
    final a = Ledger.from([ravi], [lent(1000, 1), e(EntryKind.borrowed, 300, n(2), person: 1)]).of(1)!;
    expect((a.owesYou, a.youOwe), (rs(700), 0));
    final b = Ledger.from([ravi], [e(EntryKind.borrowed, 300, n(1), person: 1), lent(1000, 2)]).of(1)!;
    expect((b.owesYou, b.youOwe), (rs(700), 0));
    // Backdated payment before the loan, and same-day "earlier loan": both settle.
    final c = Ledger.from([ravi], [repay(1000, 1), lent(1000, 5)]).of(1)!;
    expect((c.owesYou, c.youOwe), (0, 0));
    final d = Ledger.from([ravi], [repay(1000, 3), lent(1000, 3)]).of(1)!;
    expect((d.owesYou, d.youOwe), (0, 0));
  });

  test('overpaid repayment nets into a payable (never negative)', () {
    final l = Ledger.from([ravi], [lent(1000, 1), repay(1500, 5)]);
    final b = l.of(1)!;
    expect(b.owesYou, 0);
    expect(b.youOwe, rs(500));
    expect(b.net, -rs(500));
    expect(b.openSinceDay, isNull);
    expect(l.totalOwedToYou, 0);
    expect(l.totalYouOwe, rs(500));
    expect(l.peopleOwingYou, 0);
    expect(l.peopleYouOwe, 1);
  });

  test('overpaid pay-back nets into a receivable that starts that day', () {
    final l = Ledger.from([asha], [
      e(EntryKind.borrowed, 2000, n(1), person: 2),
      e(EntryKind.paidBack, 2600, n(6), person: 2),
    ]);
    final b = l.of(2)!;
    expect(b.youOwe, 0);
    expect(b.owesYou, rs(600));
    expect(b.openSinceDay, nov(6));
  });
}
