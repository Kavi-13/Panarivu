import 'dart:math';

import 'package:budget_tracker/core/format.dart';
import 'package:budget_tracker/models/dues.dart';
import 'package:budget_tracker/models/entry.dart';
import 'package:budget_tracker/models/ledger.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fixtures.dart';

const suresh = Person(id: 1, name: 'Suresh Kumar', phone: '98400 12345');

Entry _e(EntryKind k, num rupees, int d, {String note = '', int id = 0, int person = 1}) =>
    Entry(id: id, kind: k, amountPaise: rs(rupees), day: nov(d), personId: person, note: note);

void main() {
  group('whatsappNumber', () {
    test('Indian mobiles get 91', () {
      expect(whatsappNumber('98400 12345'), '919840012345');
      expect(whatsappNumber('098400-12345'), '919840012345');
      expect(whatsappNumber('+91 98400 12345'), '919840012345');
      expect(whatsappNumber('919840012345'), '919840012345');
      expect(whatsappNumber('0091 98400 12345'), '919840012345');
    });

    test('other countries need + or 00', () {
      expect(whatsappNumber('+971 50 123 4567'), '971501234567');
      expect(whatsappNumber('00971501234567'), '971501234567');
    });

    test('landlines, short and empty numbers are refused', () {
      expect(whatsappNumber(null), isNull);
      expect(whatsappNumber(''), isNull);
      expect(whatsappNumber('044 2345 6789'), isNull); // Chennai landline
      expect(whatsappNumber('12345'), isNull);
      expect(whatsappNumber('+0 123'), isNull);
      expect(whatsappNumber('+91 44 2345 6789'), isNull); // +91 landline
    });

    test('+91 with a trunk 0 is fixed', () {
      expect(whatsappNumber('+91 098765 43210'), '919876543210');
    });
  });

  group('DueStatement', () {
    test('lists everything since the balance was last zero', () {
      final s = DueStatement.of(suresh, [
        _e(EntryKind.lent, 1000, 1, note: 'Old loan', id: 1),
        _e(EntryKind.repayment, 1000, 3, id: 2), // settled
        _e(EntryKind.lent, 500, 12, note: 'Dinner', id: 3),
        _e(EntryKind.lent, 1200, 20, id: 4),
        _e(EntryKind.repayment, 300, 22, id: 5),
        _e(EntryKind.lent, 99, 5, person: 2, id: 6), // someone else
      ]);
      expect(s.totalPaise, rs(1400));
      expect([for (final i in s.items) (i.day, i.amountPaise, i.paid)],
          [(nov(12), rs(500), false), (nov(20), rs(1200), false), (nov(22), rs(300), true)]);
    });

    test('same-day lend and repay agree with Ledger, even past 32 entries (stable order)', () {
      final entries = [
        for (var i = 0; i < 40; i++) _e(EntryKind.lent, 10, 1, person: 2, id: i + 1), // pad the list
        _e(EntryKind.lent, 500, 15, id: 100),
        _e(EntryKind.repayment, 500, 15, id: 101),
      ];
      for (final list in [entries, entries.reversed.toList()]) {
        final l = Ledger.from([suresh], list).of(1)!;
        expect((l.owesYou, l.youOwe), (0, 0));
        expect(DueStatement.of(suresh, list).totalPaise, 0);
      }
    });

    test('settled person has no items', () {
      final s = DueStatement.of(suresh, [_e(EntryKind.lent, 500, 1), _e(EntryKind.repayment, 700, 2)]);
      expect(s.isOpen, isFalse);
      expect(s.items, isEmpty);
    });

    test('paying back more than you owed shows as owed to you', () {
      final s = DueStatement.of(suresh, [_e(EntryKind.borrowed, 500, 1, id: 1), _e(EntryKind.paidBack, 800, 2, id: 2)]);
      expect(s.totalPaise, rs(300));
      expect(s.items.single.amountPaise, rs(300));
    });

    test('total always equals the ledger, for random histories', () {
      final r = Random(7);
      for (var run = 0; run < 300; run++) {
        final entries = [
          for (var i = 0; i < 12; i++)
            _e(const [EntryKind.lent, EntryKind.repayment, EntryKind.borrowed, EntryKind.paidBack][r.nextInt(4)], 1 + r.nextInt(900), 1 + r.nextInt(28),
                id: i + 1),
        ];
        final s = DueStatement.of(suresh, entries);
        final ledger = Ledger.from([suresh], entries).of(1)!;
        expect(s.totalPaise, ledger.owesYou, reason: 'run $run');
        final net = s.items.fold(0, (a, i) => a + (i.paid ? -i.amountPaise : i.amountPaise));
        if (s.isOpen) expect(net, s.totalPaise, reason: 'run $run');
      }
    });
  });

  group('reminderText', () {
    test('dear first name, date, amount, note, total, kindly pay', () {
      final s = DueStatement.of(suresh, [
        _e(EntryKind.lent, 500, 12, note: 'Dinner', id: 1),
        _e(EntryKind.lent, 1200, 20, id: 2),
        _e(EntryKind.repayment, 300, 22, id: 3),
      ]);
      expect(
          reminderText(s),
          'Dear Suresh,\n\n'
          'A gentle reminder of the amount pending:\n\n'
          '• 12 Nov 2026 – ₹500 – Dinner\n'
          '• 20 Nov 2026 – ₹1,200\n'
          '• 22 Nov 2026 – paid back ₹300\n\n'
          '*Total pending: ₹1,400*\n\n'
          'Kindly pay. Thanks!');
    });

    test('long histories fold older lines; the total stays exact', () {
      final entries = [for (var d = 1; d <= 20; d++) _e(EntryKind.lent, 100, d, id: d)];
      final text = reminderText(DueStatement.of(suresh, entries));
      final bullets = text.split('\n').where((l) => l.startsWith('•')).toList();
      expect(bullets.length, reminderMaxLines);
      expect(bullets.first, '• Till ${dayShort.format(DateTime(2026, 11, 9))} 2026 – ₹900 (9 entries)');
      expect(text, contains('Total pending: ₹2,000'));
    });
  });
}
