import '../core/format.dart';
import 'entry.dart';
import 'month_summary.dart';

/// "What you put in" view of investments (deliberately no market prices).
class InvestmentSummary {
  final List<Entry> investments; // all time
  final DateTime currentMonth;
  final int monthlyGoal;

  InvestmentSummary({
    required this.investments,
    required DateTime currentMonth,
    required this.monthlyGoal,
  }) : currentMonth = monthStart(currentMonth);

  late final int total = investments.fold(0, (a, e) => a + e.amountPaise);

  late final Map<String, int> byCategory = () {
    final m = <String, int>{};
    for (final e in investments) {
      final c = e.category ?? 'Other';
      m[c] = (m[c] ?? 0) + e.amountPaise;
    }
    return Map.fromEntries(m.entries.toList()..sort((a, b) => b.value.compareTo(a.value)));
  }();

  late final List<MonthTotal> lastSix = MonthTotal.lastMonths(investments, currentMonth, 6);

  int get thisMonth => lastSix.last.invested;

  List<Entry> get thisMonthEntries {
    final from = dayKey(currentMonth);
    final to = dayKey(DateTime(currentMonth.year, currentMonth.month, daysInMonth(currentMonth)));
    return investments.where((e) => e.day >= from && e.day <= to).toList()..sort((a, b) => a.day.compareTo(b.day));
  }

  /// Consecutive months with any investment, ending this month
  /// (or last month, if this month has nothing yet).
  int get streak {
    final all = MonthTotal.lastMonths(investments, currentMonth, 36);
    var i = all.length - 1;
    if (all[i].invested == 0) i--;
    var n = 0;
    while (i >= 0 && all[i].invested > 0) {
      n++;
      i--;
    }
    return n;
  }

}
