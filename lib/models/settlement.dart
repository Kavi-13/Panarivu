import 'entry.dart';

/// What the extra is when someone pays more than their open balance.
enum ExtraIs {
  /// An earlier loan that was never recorded (often cash): added on its own date, so
  /// this payment settles both.
  earlierLoan,

  /// An advance: the extra flips into the other direction (you now owe them).
  advance,

  /// The amount was typed wrong: only the open balance is saved.
  typo,
}

/// Settling up with a person: "Got paid" (they pay you back a receivable) or
/// "I paid" (you pay back a payable). Pure: turns the answers into entries.
class Settlement {
  Settlement._();

  /// How much of [amountPaise] goes beyond the [openPaise] balance (0 when it doesn't).
  static int extra({required int openPaise, required int amountPaise}) {
    final x = amountPaise - (openPaise < 0 ? 0 : openPaise);
    return x > 0 ? x : 0;
  }

  /// The entries to save. [theyPay]: true = they paid you (Repayment; an earlier
  /// loan is a Receivable), false = you paid them (Paid back; earlier = Payable).
  /// When the amount is over the open balance, [extraIs] says what the extra is;
  /// for [ExtraIs.earlierLoan], [earlierDay] (on or before [day]) dates that loan.
  static List<Entry> entries({
    required bool theyPay,
    required int personId,
    required int amountPaise,
    required int openPaise,
    required int day,
    String note = '',
    ExtraIs? extraIs,
    int? earlierDay,
    String earlierNote = '',
  }) {
    if (amountPaise <= 0) throw ArgumentError('Enter an amount');
    final pay = theyPay ? EntryKind.repayment : EntryKind.paidBack;
    final loan = theyPay ? EntryKind.lent : EntryKind.borrowed;
    Entry payment(int paise) => Entry(kind: pay, amountPaise: paise, day: day, personId: personId, note: note.trim());
    final x = extra(openPaise: openPaise, amountPaise: amountPaise);
    if (x == 0) return [payment(amountPaise)];
    switch (extraIs) {
      case null:
        throw ArgumentError('Say what the extra ${x ~/ 100} is');
      case ExtraIs.advance:
        return [payment(amountPaise)];
      case ExtraIs.typo:
        if (openPaise <= 0) throw ArgumentError('Nothing is open to settle');
        return [payment(openPaise)];
      case ExtraIs.earlierLoan:
        final d = earlierDay ?? day;
        if (d > day) throw ArgumentError('The earlier loan must be on or before the payment');
        // payment first: the caller treats the first entry's day as the day logged
        return [
          payment(amountPaise),
          Entry(kind: loan, amountPaise: x, day: d, personId: personId, note: earlierNote.trim().isEmpty ? (theyPay ? autoLentNote : autoBorrowedNote) : earlierNote.trim()),
        ];
    }
  }

  static const autoLentNote = 'Given earlier', autoBorrowedNote = 'Borrowed earlier';

  /// "Cash · Dinner share": how it was paid, then the note.
  static String noteWith(String method, String note) =>
      [method.trim(), note.trim()].where((s) => s.isNotEmpty).join(' · ');
}
