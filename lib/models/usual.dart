import '../core/format.dart';
import 'entry.dart';

/// Spec Part 4c C1–C3: is a number usual for this person, and what moved it.
/// Pure Dart. Amounts in paise.

enum Versus { notEnough, usual, above, below }

class Comparison {
  final int value;

  /// The usual (median of history, or the earlier period); 0 when not enough history.
  final int usual;
  final Versus versus;

  /// Months in the earlier period for a period comparison (C3); null for vs usual (C1).
  final int? periodMonths;
  const Comparison(this.value, this.usual, this.versus, {this.periodMonths});

  int get delta => value - usual;

  /// "↑ ₹1,900 above usual" / "↑ ₹6,200 vs the 3 months before", "Usual" / "About the same",
  /// or empty when there is not enough history.
  String get label {
    final n = periodMonths;
    return switch (versus) {
      Versus.notEnough => '',
      Versus.usual => n == null ? 'Usual' : 'About the same',
      Versus.above => n == null ? '↑ ${inr(delta)} above usual' : '↑ ${inr(delta)} vs the $n months before',
      Versus.below => n == null ? '↓ ${inr(-delta)} below usual' : '↓ ${inr(-delta)} vs the $n months before',
    };
  }
}

typedef Moved = ({String name, int increase, double share});

class Usual {
  Usual._();

  static const months = 6;
  static const minMonths = 3;
  static const floor = 50000; // ₹500
  static const shareFloor = 0.10;
  static const swingTimes = 1.5;
  static const movedMinShare = 0.15;

  static int median(List<int> xs) {
    final s = [...xs]..sort();
    final m = s.length ~/ 2;
    return s.length.isOdd ? s[m] : ((s[m - 1] + s[m]) / 2).round();
  }

  /// C1: compares [value] with [history] (oldest first; only the last [months] count).
  static Comparison compare(int value, List<int> history) {
    final h = history.length > months ? history.sublist(history.length - months) : history;
    if (h.length < minMonths) return Comparison(value, 0, Versus.notEnough);
    final usual = median(h);
    final mad = median([for (final x in h) (x - usual).abs()]);
    final swing = 1.4826 * mad;
    final bar = [swingTimes * swing, shareFloor * usual.abs(), floor.toDouble()].reduce((a, b) => a > b ? a : b);
    final d = value - usual;
    final v = d.abs() <= bar ? Versus.usual : (d > 0 ? Versus.above : Versus.below);
    return Comparison(value, usual, v);
  }

  /// Like for like: a past month is cut to its first [day] days (or whole when shorter).
  static int cutDay(DateTime month, int day) {
    final len = daysInMonth(month);
    return day < len ? day : len;
  }

  /// C2: categories whose rise over their usual is largest, at most 2, each at least 15% of
  /// all category rises. [rise] (net spending rise) only gates: nothing when it is not positive.
  static List<Moved> whatMoved({required int rise, required Map<String, int> now, required Map<String, int> usual}) {
    if (rise <= 0) return const [];
    // Share of all category rises, so shares stay ≤ 100% when other categories fall.
    final rises = {for (final e in now.entries) e.key: e.value - (usual[e.key] ?? 0)}..removeWhere((_, v) => v <= 0);
    final allRises = rises.values.fold(0, (a, v) => a + v);
    final out = <Moved>[];
    for (final e in rises.entries) {
      final inc = e.value;
      final share = inc / allRises;
      if (share >= movedMinShare) out.add((name: e.key, increase: inc, share: share));
    }
    out.sort((a, b) => b.increase.compareTo(a.increase));
    return out.take(2).toList();
  }

  /// C3: a period total against the period before it.
  /// Whether there is enough history is the caller's call (every earlier month has entries);
  /// an earlier total of 0 or below (e.g. negative cash left) still compares.
  static Comparison comparePeriod(int value, int earlier, int months) {
    final bar = [shareFloor * earlier.abs(), (floor * months).toDouble()].reduce((a, b) => a > b ? a : b);
    final d = value - earlier;
    return Comparison(value, earlier, d.abs() <= bar ? Versus.usual : (d > 0 ? Versus.above : Versus.below),
        periodMonths: months);
  }

  /// C3: how many of the last complete months each rose over the one before (0 below 3).
  static int risingRun(List<int> monthly) {
    var run = 0;
    // A rise from 0 (a new category) does not count: "rising" needs something to rise from.
    for (var i = monthly.length - 1; i > 0 && monthly[i - 1] > 0 && monthly[i] > monthly[i - 1]; i--) {
      run++;
    }
    return run >= 3 ? run : 0;
  }
}

/// Income, spending and investing of a set of entries, with spending by category.
typedef Totals = ({int income, int spent, int invested, Map<String, int> byCategory, int count});

extension TotalsX on Totals {
  int get cashLeft => income - spent - invested;
}

Totals totalsOf(Iterable<Entry> entries) {
  var income = 0, spent = 0, invested = 0, count = 0;
  final by = <String, int>{};
  for (final e in entries) {
    count++;
    switch (e.kind) {
      case EntryKind.income:
        income += e.amountPaise;
      case EntryKind.expense:
        spent += e.amountPaise;
        final c = e.category ?? 'Other';
        by[c] = (by[c] ?? 0) + e.amountPaise;
      case EntryKind.investment:
        invested += e.amountPaise;
      default:
        count--; // lending and repayments are not part of these totals
    }
  }
  return (income: income, spent: spent, invested: invested, byCategory: by, count: count);
}

/// Entries of [month], cut to its first [cut] days when given (like for like).
Iterable<Entry> monthWindow(List<Entry> all, DateTime month, int? cut) {
  final from = dayKey(DateTime(month.year, month.month));
  final last = cut == null ? daysInMonth(month) : Usual.cutDay(month, cut);
  final to = from + last - 1;
  return all.where((e) => e.day >= from && e.day <= to);
}

/// C1 + C2 for one month: each number against the last 6 months with entries.
class MonthCompare {
  /// Like-for-like day (the current month's day of month); null for a whole past month.
  final int? cutDay;
  final Comparison income, spent, invested, cashLeft;
  final Map<String, Comparison> byCategory;
  final List<Moved> moved;

  const MonthCompare({
    required this.cutDay,
    required this.income,
    required this.spent,
    required this.invested,
    required this.cashLeft,
    required this.byCategory,
    required this.moved,
  });

  static MonthCompare of(List<Entry> all, DateTime month, {int? cutDay}) {
    final now = totalsOf(monthWindow(all, month, cutDay));
    // The last 6 earlier months that have entries (whole month), looking back up to a year;
    // each is then cut to the same first days.
    final past = <Totals>[];
    for (var i = 1; i <= 12 && past.length < Usual.months; i++) {
      final m = DateTime(month.year, month.month - i);
      if (totalsOf(monthWindow(all, m, null)).count == 0) continue;
      past.insert(0, totalsOf(monthWindow(all, m, cutDay)));
    }
    Comparison cmp(int Function(Totals) f) => Usual.compare(f(now), [for (final t in past) f(t)]);
    final byCategory = {
      for (final c in now.byCategory.keys) c: Usual.compare(now.byCategory[c]!, [for (final t in past) t.byCategory[c] ?? 0]),
    };
    final spent = cmp((t) => t.spent);
    return MonthCompare(
      cutDay: cutDay,
      income: cmp((t) => t.income),
      spent: spent,
      invested: cmp((t) => t.invested),
      cashLeft: cmp((t) => t.cashLeft),
      byCategory: byCategory,
      moved: spent.versus != Versus.above
          ? const []
          : Usual.whatMoved(
              rise: spent.delta,
              now: now.byCategory,
              usual: {for (final e in byCategory.entries) e.key: e.value.usual},
            ),
    );
  }
}

/// One category over a period: total, last 6 months (the viewed month last) and its run.
typedef PeriodCategory = ({String name, int amount, List<int> bars, int risingMonths});

/// C3: an n-month period against the n months before it.
class PeriodCompare {
  final int months;

  /// Every month of the earlier period has entries.
  final bool fair;
  final Comparison income, spent, invested, cashLeft;
  final List<PeriodCategory> categories; // largest first

  const PeriodCompare({
    required this.months,
    required this.fair,
    required this.income,
    required this.spent,
    required this.invested,
    required this.cashLeft,
    required this.categories,
  });

  static PeriodCompare of(List<Entry> all, DateTime month, int months, {int? cutDay}) {
    List<Totals> span(int endBack) => [
          for (var i = endBack + months - 1; i >= endBack; i--)
            totalsOf(monthWindow(all, DateTime(month.year, month.month - i), i == endBack ? cutDay : null)),
        ];
    Totals sum(List<Totals> ts) {
      final by = <String, int>{};
      for (final t in ts) {
        t.byCategory.forEach((k, v) => by[k] = (by[k] ?? 0) + v);
      }
      return (
        income: ts.fold(0, (a, t) => a + t.income),
        spent: ts.fold(0, (a, t) => a + t.spent),
        invested: ts.fold(0, (a, t) => a + t.invested),
        byCategory: by,
        count: ts.fold(0, (a, t) => a + t.count),
      );
    }

    final nowSpan = span(0), earlierSpan = span(months);
    final now = sum(nowSpan);
    final fair = earlierSpan.every((t) => t.count > 0);
    final earlier = sum(earlierSpan);
    Comparison cmp(int Function(Totals) f) =>
        fair ? Usual.comparePeriod(f(now), f(earlier), months) : Comparison(f(now), 0, Versus.notEnough, periodMonths: months);
    final six = [
      for (var i = 5; i >= 0; i--) totalsOf(monthWindow(all, DateTime(month.year, month.month - i), i == 0 ? cutDay : null)),
    ];
    final complete = cutDay == null ? six : six.sublist(0, 5);
    final cats = [
      for (final e in now.byCategory.entries)
        (
          name: e.key,
          amount: e.value,
          bars: [for (final t in six) t.byCategory[e.key] ?? 0],
          risingMonths: Usual.risingRun([for (final t in complete) t.byCategory[e.key] ?? 0]),
        ),
    ]..sort((a, b) => b.amount.compareTo(a.amount));
    return PeriodCompare(
      months: months,
      fair: fair,
      income: cmp((t) => t.income),
      spent: cmp((t) => t.spent),
      invested: cmp((t) => t.invested),
      cashLeft: cmp((t) => t.cashLeft),
      categories: cats,
    );
  }
}
