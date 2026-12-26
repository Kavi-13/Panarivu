import '../core/format.dart';
import 'categories.dart';
import 'entry.dart';

enum DayState { future, missed, noSpend, logged }

/// Everything the Home, Budgets and Dashboard screens show for one month.
/// Pure: built from entries, never reads storage.
class MonthSummary {
  final DateTime month; // first day
  final DateTime today;
  final List<Entry> entries;
  final Map<String, int> budgets; // this month's limits: category → paise
  final Map<String, Need> categoryKinds; // category → Need/Want (unknown counts as want)
  final Set<int> noSpendDays; // day keys

  /// Spec M2: limit derived from income when there are no category budgets (0 = none).
  final int autoLimit;

  /// Spec M1: expected income for the month (max of logged and the recent median).
  /// 0 = only what is logged this month.
  final int expectedIncome;

  late final int income = _sum(EntryKind.income);
  late final int spent = _sum(EntryKind.expense);
  late final int invested = _sum(EntryKind.investment);

  late final Map<String, int> spentByCategory = _groupBy(EntryKind.expense);
  late final Map<String, int> incomeByCategory = _groupBy(EntryKind.income);
  late final Map<String, int> investedByCategory = _groupBy(EntryKind.investment);

  /// Spend in Need / Want categories (unknown categories count as Want).
  late final int needSpent = _needSpend(Need.need);
  late final int wantSpent = _needSpend(Need.want);

  /// day-of-month → spent that day.
  late final Map<int, int> dailySpent = () {
    final m = <int, int>{};
    for (final e in entries.where((e) => e.kind == EntryKind.expense)) {
      final d = fromDayKey(e.day).day;
      m[d] = (m[d] ?? 0) + e.amountPaise;
    }
    return m;
  }();

  /// Days the user logged by hand. Bulk-split entries (e.g. salary ÷ 30) don't count.
  late final Set<int> _daysWithEntries = {for (final e in entries) if (!e.isBulk) fromDayKey(e.day).day};

  MonthSummary({
    required DateTime month,
    required DateTime today,
    required this.entries,
    required this.budgets,
    this.categoryKinds = const {},
    required this.noSpendDays,
    this.autoLimit = 0,
    this.expectedIncome = 0,
  })  : month = monthStart(month),
        today = dateOnly(today);

  int get daysInThisMonth => daysInMonth(month);
  bool get isCurrentMonth => month.year == today.year && month.month == today.month;
  bool get isPastMonth => month.isBefore(monthStart(today));

  /// Last day that counts as "should have been logged".
  int get lastLoggableDay => isCurrentMonth ? today.day : (isPastMonth ? daysInThisMonth : 0);

  DayState dayState(int d) {
    if (d > lastLoggableDay) return DayState.future;
    if (noSpendDays.contains(dayKey(DateTime(month.year, month.month, d)))) return DayState.noSpend;
    if (_daysWithEntries.contains(d)) return DayState.logged;
    return DayState.missed;
  }

  List<int> get missedDays => [for (var d = 1; d <= lastLoggableDay; d++) if (dayState(d) == DayState.missed) d];
  int get loggedDayCount => lastLoggableDay - missedDays.length;
  List<int> get noSpendDayList => [for (var d = 1; d <= lastLoggableDay; d++) if (dayState(d) == DayState.noSpend) d];

  /// Spent and limit (0 = none) for one category this month.
  ({int spent, int limit}) budgetOf(String category) =>
      (spent: spentByCategory[category] ?? 0, limit: budgets[category] ?? 0);

  int get budgetTotal => budgets.values.fold(0, (a, b) => a + b);
  int get budgetedSpent => budgets.keys.fold(0, (a, c) => a + (spentByCategory[c] ?? 0));

  /// The month's spending limit: category budgets when set, else the auto limit (spec M2).
  int get limitTotal => budgetTotal > 0 ? budgetTotal : autoLimit;
  bool get limitIsAuto => budgetTotal == 0 && autoLimit > 0;
  int get budgetLeft => limitTotal - spent;

  /// Spec M1: income the month is planned on.
  int get plannedIncome => income > expectedIncome ? income : expectedIncome;

  /// Spec M3: cash left after spending and investing (can be negative).
  int get left => income - spent - invested;

  /// Expenses from bulk splits (already booked for every day of the month) and the rest.
  late final int bulkSpent =
      entries.where((e) => e.kind == EntryKind.expense && e.isBulk).fold(0, (a, e) => a + e.amountPaise);
  int get manualSpent => spent - bulkSpent;

  /// Bulk-split expenses booked on or before today (the share of rent etc. already "due").
  late final int bulkSpentToDate = () {
    final t = dayKey(today);
    return entries
        .where((e) => e.kind == EntryKind.expense && e.isBulk && e.day <= t)
        .fold(0, (a, e) => a + e.amountPaise);
  }();

  /// Spend due by today: manual spend plus bulk splits booked up to today.
  int get spentToDate => bulkSpentToDate + manualSpent;

  /// Spec M4: month-end spend if manual spending keeps today's pace (current month only).
  int get projectedSpent {
    if (!isCurrentMonth) return spent;
    final raw = bulkSpent + manualSpent * daysInThisMonth ~/ today.day;
    return (raw / 100).round() * 100; // a forecast: whole rupees, no false precision
  }

  /// Spec M4: spend vs where the limit says you should be by today (1.0 = on pace).
  double? get pace {
    if (!isCurrentMonth || limitTotal <= 0) return null;
    // Bulk splits booked for future days are not spent yet: count only what is due by today.
    return spentToDate / (limitTotal * today.day / daysInThisMonth);
  }

  /// Days after today in this month (at least 1 so we never divide by zero).
  int get daysLeft => isCurrentMonth ? (daysInThisMonth - today.day).clamp(1, 31) : 0;

  /// "Safe to spend" per remaining day. Null when there is no limit or the month is over.
  int? get safePerDay {
    if (limitTotal == 0 || !isCurrentMonth) return null;
    return budgetLeft <= 0 ? 0 : budgetLeft ~/ daysLeft;
  }

  int get pacePerDay => limitTotal == 0 ? 0 : limitTotal ~/ daysInThisMonth;

  /// Spec Part 4c P0: investing and cash are never added together in a ratio.
  double? get investedRatio => income == 0 ? null : invested / income;
  double? get cashLeftRatio => income == 0 ? null : left / income;

  /// Bank-mail spend nobody has tagged yet (category Unknown) and UPI payments not yet
  /// confirmed. Both still count as spent.
  late final int unknownSpent = entries
      .where((e) => e.kind == EntryKind.expense && e.category == Categories.unknown)
      .fold(0, (a, e) => a + e.amountPaise);
  late final int pendingSpent =
      entries.where((e) => e.kind == EntryKind.expense && e.pending && e.category != Categories.unknown).fold(0, (a, e) => a + e.amountPaise);
  int get untaggedSpent => unknownSpent + pendingSpent;
  double get needsRatio => income == 0 ? 0 : needSpent / income;
  double get wantsRatio => income == 0 ? 0 : wantSpent / income;

  int get averagePerLoggedDay {
    final days = loggedDayCount;
    return days == 0 ? 0 : spent ~/ days;
  }

  int _needSpend(Need n) => spentByCategory.entries
      .where((e) => (categoryKinds[e.key] ?? Need.want) == n)
      .fold(0, (a, e) => a + e.value);

  int _sum(EntryKind k) => entries.where((e) => e.kind == k).fold(0, (a, e) => a + e.amountPaise);

  Map<String, int> _groupBy(EntryKind k) {
    final m = <String, int>{};
    for (final e in entries.where((e) => e.kind == k)) {
      final c = e.category ?? 'Other';
      m[c] = (m[c] ?? 0) + e.amountPaise;
    }
    return Map.fromEntries(m.entries.toList()..sort((a, b) => b.value.compareTo(a.value)));
  }
}

/// Income and spending of one month, for trend charts.
class MonthTotal {
  final DateTime month;
  final int income;
  final int spent;
  final int invested;
  const MonthTotal(this.month, this.income, this.spent, this.invested);

  static List<MonthTotal> lastMonths(List<Entry> entries, DateTime endMonth, int count) {
    return [
      for (var i = count - 1; i >= 0; i--)
        () {
          final m = addMonths(monthStart(endMonth), -i);
          final from = dayKey(m), to = dayKey(DateTime(m.year, m.month, daysInMonth(m)));
          int sum(EntryKind k) => entries
              .where((e) => e.kind == k && e.day >= from && e.day <= to)
              .fold(0, (a, e) => a + e.amountPaise);
          return MonthTotal(m, sum(EntryKind.income), sum(EntryKind.expense), sum(EntryKind.investment));
        }(),
    ];
  }
}
