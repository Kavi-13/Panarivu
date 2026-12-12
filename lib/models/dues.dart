/// What one person owes you, line by line, and the WhatsApp reminder built from it.
/// Pure Dart: the app opens WhatsApp with this text; the user taps send there.
library;

import '../core/format.dart';
import 'entry.dart';

/// One line of a dues statement: money given (or overpaid back) or a part repaid.
class DueItem {
  final int day;
  final int amountPaise;
  final String note;

  /// True for a repayment (shown as "paid back"), false for money owed.
  final bool paid;
  const DueItem(this.day, this.amountPaise, this.note, {this.paid = false});
}

/// The lines behind a person's open receivable: everything since it last was zero.
/// [totalPaise] always equals the [Ledger] "owes you" balance for the same entries.
class DueStatement {
  final Person person;
  final List<DueItem> items;
  final int totalPaise;
  const DueStatement(this.person, this.items, this.totalPaise);

  bool get isOpen => totalPaise > 0;

  /// Same running balance and overpayment netting as `Ledger.from`.
  factory DueStatement.of(Person person, Iterable<Entry> entries) {
    final mine = entries.where((e) => e.personId == person.id).toList()
      ..sort(byDayThenId);
    var rec = 0, pay = 0;
    var items = <DueItem>[];
    for (final e in mine) {
      switch (e.kind) {
        case EntryKind.lent:
          // Same netting as Ledger: lending first pays down what you owe them.
          final net = e.amountPaise < pay ? e.amountPaise : pay;
          pay -= net;
          if (e.amountPaise > net) {
            if (rec <= 0) items = [];
            rec += e.amountPaise - net;
            items.add(DueItem(e.day, e.amountPaise - net, e.note));
          }
        case EntryKind.repayment:
          rec -= e.amountPaise;
          items.add(DueItem(e.day, e.amountPaise, e.note, paid: true));
        case EntryKind.borrowed:
          // Borrowing from someone who owes you first cancels what they owe.
          final net = e.amountPaise < rec ? e.amountPaise : rec;
          if (net > 0) {
            rec -= net;
            items.add(DueItem(e.day, net, 'Set off against what you borrowed', paid: true));
          }
          pay += e.amountPaise - net;
        case EntryKind.paidBack:
          pay -= e.amountPaise;
        default:
          continue;
      }
      if (rec < 0) {
        pay -= rec;
        rec = 0;
      }
      if (pay < 0) {
        // You paid back more than you owed: they owe you the extra.
        if (rec <= 0) items = [];
        rec -= pay;
        items.add(DueItem(e.day, -pay, 'Extra paid back to you'));
        pay = 0;
      }
      if (rec <= 0) items = [];
    }
    return DueStatement(person, items, rec);
  }
}

/// WhatsApp wants the number with country code and digits only. Indian numbers
/// without a code get 91. Null when it can't be a mobile number.
String? whatsappNumber(String? phone) {
  if (phone == null) return null;
  final t = phone.trim();
  var d = t.replaceAll(RegExp(r'\D'), '');
  final international = t.startsWith('+') || d.startsWith('00');
  if (d.startsWith('00')) d = d.substring(2);
  final indianMobile = RegExp(r'^[6-9]\d{9}$');
  if (international) {
    if (d.startsWith('91') && d.length == 13 && d[2] == '0') d = '91${d.substring(3)}'; // +91 0xxxxx…
    if (d.startsWith('91') && d.length != 12) return null;
    if (d.startsWith('91')) return indianMobile.hasMatch(d.substring(2)) ? d : null;
    return d.length >= 8 && d.length <= 15 && !d.startsWith('0') ? d : null;
  }
  // A leading 0 is a trunk prefix. "0 80 2345 6789" (landline) and "0 80123 45678"
  // (mobile) can't be told apart from digits alone; WhatsApp shows if it isn't one.
  if (d.length == 11 && d.startsWith('0')) d = d.substring(1);
  if (indianMobile.hasMatch(d)) return '91$d';
  if (d.length == 12 && d.startsWith('91') && indianMobile.hasMatch(d.substring(2))) return d;
  return null;
}

/// Lines shown one by one; older ones are folded into a single "earlier" line so the
/// message stays readable. The total is always exact.
const reminderMaxLines = 12;

String _date(int day) => '${dayShort.format(fromDayKey(day))} ${fromDayKey(day).year}';

/// "Dear Suresh, … 12 Nov 2026 – ₹500 – Dinner … Total pending: ₹1,400 … Kindly pay. Thanks!"
String reminderText(DueStatement s) {
  final name = s.person.name.trim().split(RegExp(r'\s+')).first;
  final items = s.items;
  final lines = <String>[];
  var shown = items;
  if (items.length > reminderMaxLines) {
    final cut = items.length - (reminderMaxLines - 1);
    final older = items.take(cut);
    final net = older.fold(0, (a, i) => a + (i.paid ? -i.amountPaise : i.amountPaise));
    lines.add('• Till ${_date(older.last.day)} – ${inr(net)} ($cut entries)');
    shown = items.skip(cut).toList();
  }
  for (final i in shown) {
    final note = i.note.trim();
    lines.add(i.paid
        ? '• ${_date(i.day)} – paid back ${inr(i.amountPaise)}'
        : '• ${_date(i.day)} – ${inr(i.amountPaise)}${note.isEmpty ? '' : ' – $note'}');
  }
  return [
    'Dear $name,',
    '',
    'A gentle reminder of the amount pending:',
    '',
    ...lines,
    '',
    '*Total pending: ${inr(s.totalPaise)}*',
    '',
    'Kindly pay. Thanks!',
  ].join('\n');
}
