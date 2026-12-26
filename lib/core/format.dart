import 'package:intl/intl.dart';

final _inr = NumberFormat.decimalPattern('en_IN');
final _inr2 = NumberFormat('#,##,##0.00', 'en_IN');

/// ₹ with Indian grouping. Paise are shown only when non-zero.
String inr(int paise, {bool signed = false}) {
  final sign = paise < 0 ? '−' : (signed && paise > 0 ? '+' : '');
  final abs = paise.abs();
  final body = abs % 100 == 0 ? _inr.format(abs ~/ 100) : _inr2.format(abs / 100);
  return '$sign₹$body';
}

/// Compact form for tight spaces: ₹950, ₹2.4k, ₹1.2L.
String inrShort(int paise) {
  final r = paise.abs() / 100;
  String s;
  if (r >= 100000) {
    s = '${_trim(r / 100000)}L';
  } else if (r >= 1000) {
    s = '${_trim(r / 1000)}k';
  } else {
    s = r.round().toString();
  }
  return '${paise < 0 ? '−' : ''}₹$s';
}

String _trim(double v) => v.toStringAsFixed(1).replaceAll(RegExp(r'\.0$'), '');

/// "1250.5" → 125050 paise. Null when empty, invalid or not positive.
/// Paise as plain rupees for an input field: 40000 → "400", 40050 → "400.50".
String rupeesText(int paise) =>
    paise % 100 == 0 ? '${paise ~/ 100}' : '${paise ~/ 100}.${(paise % 100).toString().padLeft(2, '0')}';

int? parsePaise(String text) {
  final t = text.replaceAll(',', '').trim();
  if (!RegExp(r'^\d{1,9}(\.\d{0,2})?$').hasMatch(t)) return null;
  final parts = t.split('.');
  final rupees = int.parse(parts[0]);
  final frac = parts.length > 1 ? parts[1].padRight(2, '0') : '00';
  final paise = rupees * 100 + int.parse(frac.isEmpty ? '0' : frac);
  return paise > 0 ? paise : null;
}

/// Grams from milligrams, up to 3 decimals, trailing zeros dropped: 3500 → "3.5 g".
String grams(int mg) => '${gramsText(mg)} g';

/// Milligrams as plain grams for an input field: 3500 → "3.5", 8000 → "8".
String gramsText(int mg) {
  final whole = mg ~/ 1000, frac = (mg % 1000).toString().padLeft(3, '0').replaceAll(RegExp(r'0+$'), '');
  return frac.isEmpty ? '$whole' : '$whole.$frac';
}

/// "3.5" grams → 3500 mg. Null when empty, invalid, not positive or finer than 1 mg.
int? parseMg(String text) {
  final t = text.replaceAll(',', '').trim();
  if (!RegExp(r'^\d{1,7}(\.\d{0,3})?$').hasMatch(t)) return null;
  final parts = t.split('.');
  final frac = parts.length > 1 ? parts[1].padRight(3, '0') : '000';
  final mg = int.parse(parts[0]) * 1000 + int.parse(frac);
  return mg > 0 ? mg : null;
}

String pct(double ratio) => '${(ratio * 100).round()}%';

/// Like [pct] but with one decimal under 10%, so ₹151 of ₹29,850 reads "0.5%", not "1%".
String pctFine(double ratio) {
  final p = ratio * 100;
  if (p.abs() >= 10) return '${p.round()}%';
  final s = p.toStringAsFixed(1);
  return '${s.endsWith('.0') ? s.substring(0, s.length - 2) : s}%';
}

/// Whole points of a ratio without the % sign (0.234 → "23"), for "{x} points" text.
String points(double ratio) => '${(ratio * 100).round()}';

/// One decimal, trailing ".0" dropped: 4.46 → "4.5", 3.0 → "3".
String oneDecimal(double v) => _trim(v);

final monthTitle = DateFormat('MMMM y');
final dayTitle = DateFormat('EEE, d MMM');
final dayShort = DateFormat('d MMM');
final dayShortYear = DateFormat('d MMM y');
final timeShort = DateFormat('h:mm a');
final monthShort = DateFormat('MMM');
final monthYear = DateFormat('MMM y');

/// Dates are stored as days since epoch (local calendar date, no time).
int dayKey(DateTime d) => DateTime.utc(d.year, d.month, d.day).millisecondsSinceEpoch ~/ 86400000;
DateTime fromDayKey(int k) {
  final u = DateTime.fromMillisecondsSinceEpoch(k * 86400000, isUtc: true);
  return DateTime(u.year, u.month, u.day);
}

DateTime dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);
int daysInMonth(DateTime m) => DateTime(m.year, m.month + 1, 0).day;
DateTime monthStart(DateTime d) => DateTime(d.year, d.month);
DateTime addMonths(DateTime m, int n) => DateTime(m.year, m.month + n);

/// Budgets are stored per month as yyyymm (e.g. 202611).
int monthKey(DateTime d) => d.year * 100 + d.month;
DateTime fromMonthKey(int k) => DateTime(k ~/ 100, k % 100);

final _clock = DateFormat('h:mm a');

/// Minute of day → "9:00 pm" (reminder times).
String clockTime(int minuteOfDay) =>
    _clock.format(DateTime(2000, 1, 1, minuteOfDay ~/ 60, minuteOfDay % 60)).toLowerCase();

/// One-letter weekday labels, Monday first (index = DateTime.weekday - 1).
const weekdayLetters = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];
const weekdayNames = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];
