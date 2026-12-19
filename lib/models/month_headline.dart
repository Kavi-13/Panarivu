import 'insights.dart';
import 'month_summary.dart';

/// What the Insights headline says (spec M7).
enum HeadlineKind {
  /// "About ₹X a day for N days".
  perDay,

  /// The month's limit (budgets or auto limit) is used up or passed.
  limitPassed,

  /// Spending plus investing is more than income.
  incomePassed,

  /// Income is exactly used up.
  noCash,

  /// A past month that ended with cash left.
  monthEndLeft,

  /// A past month where spending plus investing ran past income.
  monthEndOver,

  /// Nothing to plan on yet: no limit and no income logged.
  needIncome,
}

/// Which number the per-day figure came from.
enum HeadlineSource { cash, limit }

/// The Insights → This month headline: the lower of limit left per day and cash left
/// per day, with its tone (spec M7). Pure: built from a [MonthSummary].
class MonthHeadline {
  final HeadlineKind kind;
  final HeadlineSource? source;
  final int perDayPaise;
  final int days;
  final int overByPaise;

  /// Cash left this month (income − spent − invested), when income is logged and not partial.
  final int? cashLeftPaise;

  /// Cash left per remaining day (floor), for the second line when the limit is passed.
  int? get cashPerDayPaise {
    final c = cashLeftPaise;
    if (c == null || days <= 0) return null;
    return c > 0 ? c ~/ days : 0;
  }
  final bool limitIsAuto;

  /// Risk (red) or watch (amber); null is neutral.
  final InsightLevel? tone;

  const MonthHeadline({
    required this.kind,
    this.source,
    this.perDayPaise = 0,
    this.days = 0,
    this.overByPaise = 0,
    this.cashLeftPaise,
    this.limitIsAuto = false,
    this.tone,
  });

  static MonthHeadline of(MonthSummary s) {
    final hasIncome = s.income > 0;
    final partialIncome = s.isCurrentMonth && hasIncome && s.plannedIncome > s.income;
    // Cash is not reported while the salary is only partly logged.
    final cashLeft = hasIncome && !partialIncome ? s.left : null;
    final tone = partialIncome ? null : cashTone(s);
    if (!s.isCurrentMonth) {
      if (!hasIncome && s.spent == 0 && s.invested == 0) return const MonthHeadline(kind: HeadlineKind.needIncome);
      return s.left >= 0
          ? MonthHeadline(kind: HeadlineKind.monthEndLeft, cashLeftPaise: s.left, tone: tone)
          : MonthHeadline(kind: HeadlineKind.monthEndOver, overByPaise: -s.left, cashLeftPaise: s.left, tone: tone);
    }

    final days = s.daysLeft;
    final hasLimit = s.limitTotal > 0;
    if (!hasLimit && !hasIncome) return MonthHeadline(kind: HeadlineKind.needIncome, days: days);

    // Salary not fully logged yet (spec M1: under half the usual): cash left would read
    // as tiny or negative, so the headline plans on the limit alone, in neutral colour.
    final partial = partialIncome;
    final limitPerDay = hasLimit ? (s.budgetLeft > 0 ? s.budgetLeft : 0) ~/ days : null;
    final cashPerDay = hasIncome && !partial ? (s.left > 0 ? s.left : 0) ~/ days : null;
    if (limitPerDay == null && cashPerDay == null) {
      return MonthHeadline(kind: HeadlineKind.needIncome, days: days);
    }
    // The lower of the two; on a tie, cash (it is real money).
    final useCash = cashPerDay != null && (limitPerDay == null || cashPerDay <= limitPerDay);

    if (useCash) {
      if (s.left > 0) {
        return MonthHeadline(
            kind: HeadlineKind.perDay, source: HeadlineSource.cash, perDayPaise: cashPerDay,
            days: days, cashLeftPaise: cashLeft, limitIsAuto: s.limitIsAuto, tone: tone);
      }
      return MonthHeadline(
          kind: s.left < 0 ? HeadlineKind.incomePassed : HeadlineKind.noCash,
          overByPaise: s.left < 0 ? -s.left : 0, days: days, cashLeftPaise: cashLeft, tone: tone);
    }
    if (limitPerDay! > 0) {
      return MonthHeadline(
          kind: HeadlineKind.perDay, source: HeadlineSource.limit, perDayPaise: limitPerDay,
          days: days, cashLeftPaise: cashLeft, limitIsAuto: s.limitIsAuto, tone: tone);
    }
    // A passed limit changes the words, not the colour: colour follows cash only.
    return MonthHeadline(
        kind: HeadlineKind.limitPassed, overByPaise: s.spent - s.limitTotal, days: days,
        cashLeftPaise: cashLeft, limitIsAuto: s.limitIsAuto, tone: tone);
  }

  /// The one cash-left colour rule (spec M3, used by the headline and the Home "Left"
  /// tile): risk below 5% of planned income left in cash (zero or negative included),
  /// watch below 10%, neutral otherwise and without income.
  static InsightLevel? cashTone(MonthSummary s) {
    final e = s.plannedIncome;
    if (s.income <= 0 || e <= 0) return null;
    if (s.left < e * 0.05) return InsightLevel.risk;
    if (s.left < e * 0.10) return InsightLevel.watch;
    return null;
  }
}
