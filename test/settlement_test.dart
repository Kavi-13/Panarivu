import 'package:budget_tracker/controllers/app_controller.dart';
import 'package:budget_tracker/controllers/quick_entry_controller.dart';
import 'package:budget_tracker/core/format.dart';
import 'package:budget_tracker/data/memory_repository.dart';
import 'package:budget_tracker/models/entry.dart';
import 'package:budget_tracker/models/settlement.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fixtures.dart';

void main() {
  group('Settlement.entries', () {
    test('within the balance: one repayment', () {
      final e = Settlement.entries(theyPay: true, personId: 1, amountPaise: 5000, openPaise: 5000, day: 10, note: 'Cash');
      expect(e.single.kind, EntryKind.repayment);
      expect(e.single.note, 'Cash');
    });
    test('over the balance needs an answer', () {
      expect(() => Settlement.entries(theyPay: true, personId: 1, amountPaise: 10000, openPaise: 5000, day: 10), throwsArgumentError);
      expect(Settlement.extra(openPaise: 5000, amountPaise: 10000), 5000);
      expect(Settlement.extra(openPaise: 5000, amountPaise: 4000), 0);
    });
    test('earlier loan: the payment plus a dated receivable for the extra', () {
      final e = Settlement.entries(
          theyPay: true, personId: 1, amountPaise: 10000, openPaise: 5000, day: 10, extraIs: ExtraIs.earlierLoan, earlierDay: 3, earlierNote: 'Given earlier · Cash');
      expect(e.map((x) => (x.kind, x.amountPaise, x.day)), [(EntryKind.repayment, 10000, 10), (EntryKind.lent, 5000, 3)]);
      expect(e[1].note, 'Given earlier · Cash');
      expect(() => Settlement.entries(theyPay: true, personId: 1, amountPaise: 10000, openPaise: 5000, day: 10, extraIs: ExtraIs.earlierLoan, earlierDay: 11),
          throwsArgumentError);
    });
    test('I paid more: the earlier one is a payable', () {
      final e = Settlement.entries(theyPay: false, personId: 1, amountPaise: 300, openPaise: 100, day: 10, extraIs: ExtraIs.earlierLoan);
      expect(e.map((x) => x.kind), [EntryKind.paidBack, EntryKind.borrowed]);
    });
    test('advance keeps the amount; typo saves only the balance', () {
      expect(Settlement.entries(theyPay: true, personId: 1, amountPaise: 10000, openPaise: 5000, day: 1, extraIs: ExtraIs.advance).single.amountPaise, 10000);
      expect(Settlement.entries(theyPay: true, personId: 1, amountPaise: 10000, openPaise: 5000, day: 1, extraIs: ExtraIs.typo).single.amountPaise, 5000);
      expect(() => Settlement.entries(theyPay: true, personId: 1, amountPaise: 100, openPaise: 0, day: 1, extraIs: ExtraIs.typo), throwsArgumentError);
    });
    test('noteWith', () {
      expect(Settlement.noteWith('Cash', ' Dinner '), 'Cash · Dinner');
      expect(Settlement.noteWith('', ''), '');
    });
  });

  group('on the ledger', () {
    late AppController app;
    late int ravi;
    setUp(() async {
      final repo = MemoryRepository();
      await repo.saveEntries([e(EntryKind.lent, 50, n(8), person: -1)], newPeople: [const Person(name: 'Ravi Kumar')]);
      app = AppController(repo, clock: () => DateTime(2026, 11, 24, 9));
      await app.load();
      ravi = app.people.single.id!;
    });

    test('Got paid in full on a past date settles him', () async {
      await app.settle(personId: ravi, theyPay: true, amountPaise: rs(50), on: DateTime(2026, 11, 23), note: 'UPI');
      expect(app.ledger.of(ravi)!.owesYou, 0);
      expect(app.entriesOn(n(23)).single.kind, EntryKind.repayment);
    });

    test('₹100 for a ₹50 balance: earlier loan settles both, advance flips to payable', () async {
      await app.settle(personId: ravi, theyPay: true, amountPaise: rs(100), on: DateTime(2026, 11, 24), extraIs: ExtraIs.earlierLoan, earlierOn: DateTime(2026, 11, 2));
      var b = app.ledger.of(ravi)!;
      expect((b.owesYou, b.youOwe), (0, 0));
      await app.settle(personId: ravi, theyPay: false, amountPaise: rs(10), on: DateTime(2026, 11, 24), extraIs: ExtraIs.advance);
      b = app.ledger.of(ravi)!;
      expect((b.owesYou, b.youOwe), (rs(10), 0), reason: 'paying more than you owe means they owe you');
    });

    test('quick entry asks for over-balance rows and saves the earlier loan', () async {
      final c = QuickEntryController(app, DateTime(2026, 11, 24));
      c.setKind(EntrySection.income, 0, EntryKind.repayment);
      c.setPerson(EntrySection.income, 0, PersonRef(id: ravi, name: 'Ravi Kumar'));
      c.setAmount(EntrySection.income, 0, '100');
      final o = c.overpaidRows.single;
      expect((o.open, o.extra, o.firstName, o.theyPay), (rs(50), rs(50), 'Ravi', true));
      c.setExtra(o.section, o.index, ExtraIs.earlierLoan, earlierDay: dayKey(DateTime(2026, 11, 2)), earlierNote: 'Given earlier · Cash');
      expect(await c.save(), 2, reason: 'the repayment plus the earlier loan');
      expect(app.ledger.of(ravi)!.owesYou, 0);
      expect(app.entriesOn(n(2)).single.note, 'Given earlier · Cash');
    });

    test('two repayment rows for one person: the second is judged after the first', () async {
      final c = QuickEntryController(app, DateTime(2026, 11, 24));
      c.setKind(EntrySection.income, 0, EntryKind.repayment);
      c.setPerson(EntrySection.income, 0, PersonRef(id: ravi, name: 'Ravi Kumar'));
      c.setAmount(EntrySection.income, 0, '50');
      expect(c.overpaidRows, isEmpty, reason: '₹50 against ₹50 is exact');
      c.addRow(EntrySection.income);
      c.setKind(EntrySection.income, 1, EntryKind.repayment);
      c.setPerson(EntrySection.income, 1, PersonRef(id: ravi, name: 'Ravi Kumar'));
      c.setAmount(EntrySection.income, 1, '30');
      final o = c.overpaidRows.single;
      expect((o.index, o.open, o.extra), (1, 0, rs(30)));
    });

    test('backdated "got paid" before the loan still settles to zero', () async {
      final loanDay = app.ledger.of(ravi)!.openSinceDay!;
      final before = DateTime(2026, 11, 1);
      expect(dayKey(before) < loanDay, isTrue);
      await app.settle(personId: ravi, theyPay: true, amountPaise: rs(50), on: before);
      final b = app.ledger.of(ravi)!;
      expect((b.owesYou, b.youOwe), (0, 0));
    });
  });
}
