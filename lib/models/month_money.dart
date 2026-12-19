import '../core/format.dart';
import 'month_summary.dart';

/// Month money rules from spec Part 4b (M1, M2, M6). Pure: no Flutter, no I/O.
class MonthMoney {
  MonthMoney._();

  /// Share of planned income kept as cash for the rest of the month (M2).
  static const bufferShare = 0.10;

  /// Minimum share set aside for saving and investing before spending (M2, 50/30/20).
  static const saveShare = 0.20;

  /// A month's income below this share of the usual counts as partial (salary not in yet).
  static const partialShare = 0.5;

  /// M1: income logged this month, unless it is under half the usual (median of the last
  /// 3 months with income): then the salary is taken as not in yet and the usual is used.
  /// [pastIncomes] are earlier months' income, most recent last.
  static int expectedIncome(int thisMonth, List<int> pastIncomes) {
    final recent = pastIncomes.where((v) => v > 0).toList();
    final last3 = recent.length > 3 ? recent.sublist(recent.length - 3) : recent;
    if (last3.isEmpty) return thisMonth;
    last3.sort();
    final mid = last3.length ~/ 2;
    final usual = last3.length.isOdd ? last3[mid] : (last3[mid - 1] + last3[mid]) ~/ 2;
    return thisMonth >= usual * partialShare ? thisMonth : usual;
  }

  /// M2: E − max(invest goal, invested this month, 20%·E) − 10%·E, never below 0.
  /// 0 when there is no income to plan on.
  static int autoLimit({required int expectedIncome, required int investGoal, required int investedThisMonth}) {
    final e = expectedIncome;
    if (e <= 0) return 0;
    var save = (e * saveShare).round();
    if (investGoal > save) save = investGoal;
    if (investedThisMonth > save) save = investedThisMonth;
    final limit = e - save - (e * bufferShare).round();
    return limit < 0 ? 0 : limit;
  }
}

/// What the alert check decided (spec M6).
class SpendAlert {
  /// Threshold now recorded as fired this month (percent), or null if unchanged.
  final int? level;

  /// Push a notification with [title]/[body]. False: record [level] silently.
  final bool push;
  final bool isPace;
  final String title;
  final String body;
  const SpendAlert({this.level, required this.push, this.isPace = false, this.title = '', this.body = ''});
}

/// Spec M6: budget alerts at 50/75/90/100% of the month's limit, plus an
/// "ahead of pace" alert. Pure decision; the controller stores state and shows it.
class SpendAlerts {
  SpendAlerts._();

  /// Percent of the limit. 100 replaces the 98 first asked for (see spec M6).
  static const thresholds = [50, 75, 90, 100];
  static const paceTrigger = 1.15;
  static const paceMinShare = 0.25;
  static const paceGapDays = 7;

  /// Highest threshold reached by [spent] of [limit] (0 = none yet).
  static int reached(int spent, int limit) {
    if (limit <= 0) return 0;
    var r = 0;
    for (final t in thresholds) {
      if (spent * 100 >= limit * t) r = t;
    }
    return r;
  }

  /// The fired level to use when the limit has changed since it was stored: a higher limit
  /// (salary logged, budgets added) re-opens the thresholds spend is now below.
  static int adjustFired({required int fired, required int storedLimit, required int limit, required int spent}) {
    if (storedLimit <= 0 || limit <= storedLimit) return fired;
    final now = reached(spent, limit);
    return now < fired ? now : fired;
  }

  /// The alert to raise now, or null. [firedLevel] is the highest threshold already
  /// handled this month; [lastPushDay] and [lastPaceDay] are day keys (0 = never).
  static SpendAlert? check({
    required MonthSummary month,
    required int firedLevel,
    required int lastPushDay,
    required int lastPaceDay,
  }) {
    final limit = month.limitTotal;
    if (!month.isCurrentMonth || limit <= 0) return null;
    final today = dayKey(month.today);
    final pushedToday = lastPushDay == today;
    final pace = month.pace ?? 0;
    final level = reached(month.spent, limit);

    if (level > firedLevel) {
      final push = !(level == 50 && pace <= 1.0);
      if (!push) return SpendAlert(level: level, push: false);
      if (pushedToday) return null; // one push a day; try again tomorrow
      return SpendAlert(level: level, push: true, title: _title(month, level), body: _body(month, level));
    }

    if (!pushedToday &&
        pace >= paceTrigger &&
        month.spentToDate >= limit * paceMinShare &&
        month.spent * 10 < limit * 9 && // past 90% the threshold alerts say it already
        (lastPaceDay == 0 || today - lastPaceDay >= paceGapDays)) {
      final ahead = month.spentToDate - (limit * month.today.day ~/ month.daysInThisMonth);
      return SpendAlert(
        push: true,
        isPace: true,
        title: 'Spending is ahead of pace',
        body: '${inr(month.spentToDate)} spent by day ${month.today.day}, ${inr(ahead)} more than your '
            '${_limitName(month)} allows by now. ${_perDay(month)} If a want can wait a day, let it.',
      );
    }
    return null;
  }

  static String _limitName(MonthSummary m) => m.limitIsAuto ? 'auto limit' : 'budget';

  static String _perDay(MonthSummary m) {
    final safe = m.safePerDay ?? 0;
    return safe > 0
        ? 'About ${inr(safe)} a day is left for ${m.daysLeft} ${m.daysLeft == 1 ? 'day' : 'days'}.'
        : 'Nothing is left in the limit for the ${m.daysLeft} days to go.';
  }

  static String _title(MonthSummary m, int level) => level >= 100
      ? 'You\'ve reached your ${_limitName(m)} for ${monthShort.format(m.month)}'
      : '$level% of your ${_limitName(m)} is used';

  static String _body(MonthSummary m, int level) {
    final head = '${inr(m.spent)} of ${inr(m.limitTotal)} spent, with ${m.daysLeft} '
        '${m.daysLeft == 1 ? 'day' : 'days'} to go.';
    if (level >= 100) {
      return '$head Your investments are separate and safe. If you need to spend, '
          'pick needs first and pause wants until payday.';
    }
    return '$head ${_perDay(m)}';
  }
}
