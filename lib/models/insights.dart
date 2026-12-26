import '../core/format.dart';
import 'ledger.dart';
import 'month_summary.dart';

enum InsightLevel { risk, watch, tip, win }

/// Where an insight's button takes the user.
enum InsightAction { none, budgets, people, invest, home }

class Insight {
  final InsightLevel level;
  final String title;
  final String body;
  final String actionLabel;
  final InsightAction action;

  /// Which rule produced it (see [InsightIds] and `MindsetMetric.id`). Used to
  /// order and de-duplicate the feed.
  final String id;

  /// "Why this matters": the principle and thinker behind it. Empty for plain rules.
  final String why;

  const Insight(
    this.level,
    this.title,
    this.body, {
    this.actionLabel = '',
    this.action = InsightAction.none,
    this.id = '',
    this.why = '',
  });
}

/// Ids of the plain (pre-mindset) rules in [InsightEngine].
class InsightIds {
  InsightIds._();
  static const incomeConcentration = 'income_concentration';
  static const overspent = 'overspent';
  static const weekday = 'weekday';
  static const budgetsFull = 'budgets_full';
  static const receivable = 'receivable';
  static const receivablesSummary = 'receivables_summary';
  static const missedDays = 'missed_days';
  static const investGoalMet = 'invest_goal_met';
  static const investGoalPending = 'invest_goal_pending';
  static const keptTarget = 'kept_target';
  static const noSpend = 'no_spend';

  /// Month money signals (spec Part 4b).
  static const cashLeft = 'cash_left';
  static const spendPace = 'spend_pace';
  static const spendShare = 'spend_share';
}

/// Plain rules over the user's own numbers. Runs on the phone; no AI, no network.
class InsightEngine {
  InsightEngine._();

  static const _weekdays = ['Mondays', 'Tuesdays', 'Wednesdays', 'Thursdays', 'Fridays', 'Saturdays', 'Sundays'];

  static List<Insight> build({
    required MonthSummary month,
    required Ledger ledger,
    required int investGoal,
    required int investedThisMonth,
    required int investStreak,
  }) {
    final out = <Insight>[];

    // 1. Income concentration.
    if (month.income > 0 && month.incomeByCategory.length > 1) {
      final top = month.incomeByCategory.entries.first;
      final second = month.incomeByCategory.entries.elementAt(1);
      final share = second.value / month.income;
      final withoutIt = month.income - second.value;
      final need = month.spent + month.invested;
      if (share >= 0.3) {
        out.add(Insight(
          withoutIt < need ? InsightLevel.risk : InsightLevel.watch,
          '${second.key} brings ${pct(share)} of your income',
          '${second.key} is ${pct(share)} of your income. ${top.key} alone (${inr(withoutIt)}) '
              '${withoutIt < need ? 'does not cover' : 'covers'} spending plus investing (${inr(need)}).',
          id: InsightIds.incomeConcentration,
        ));
      }
    }

    // 2. Savings rate.
    if (month.income > 0 && month.spent > month.income) {
      out.add(Insight(InsightLevel.risk, 'Spending is above income',
          'You spent ${inr(month.spent)} against ${inr(month.income)} of income this month.',
          id: InsightIds.overspent));
    }

    // 2b. Month money signals (spec Part 4b: M3 cash left, M4 pace, M5 spend share).
    final e = month.plannedIncome;
    var cashRisk = false;
    if (month.isCurrentMonth && month.income > 0 && e > 0) {
      final left = month.left;
      final days = month.daysLeft;
      if (left < e * 0.10) {
        cashRisk = left < e * 0.05;
        final perDay = left > 0 ? ', about ${inr(left ~/ days)} a day' : '';
        out.add(Insight(
          cashRisk ? InsightLevel.risk : InsightLevel.watch,
          left > 0 ? '${inr(left)} cash left for $days ${days == 1 ? 'day' : 'days'}' : 'Income is fully used this month',
          'Income ${inr(month.income)} − spent ${inr(month.spent)} − invested ${inr(month.invested)} = ${inr(left)}$perDay. '
              '${month.invested > 0 ? 'Your ${inr(month.invested)} invested is separate and safe, but it is not cash for this month. ' : ''}'
              'Before the next want, ask: can it wait until payday?',
          actionLabel: 'See budgets',
          action: InsightAction.budgets,
          id: InsightIds.cashLeft,
          why: 'Liquid cash is the money habit most closely linked to feeling financially secure (CFPB research). '
              'Aim to keep about 10% of income as cash through the month.',
        ));
      }
    }
    final pace = month.pace;
    if (pace != null && month.today.day >= 5) {
      final limit = month.limitTotal;
      final projected = month.projectedSpent;
      final belowZero = projected > limit + (e * 0.10).round();
      if (belowZero || pace >= 1.15 || projected > limit) {
        final name = month.limitIsAuto ? 'auto limit' : 'budget';
        out.add(Insight(
          belowZero ? InsightLevel.risk : InsightLevel.watch,
          'On track to spend ${inr(projected)} this month',
          'At this pace you will spend ${inr(projected)} against a ${inr(limit)} $name '
              '(${inr(month.spent)} so far, day ${month.today.day} of ${month.daysInThisMonth}). '
              'Tap-to-pay hides small spends: check the top category before the next payment.',
          actionLabel: 'See budgets',
          action: InsightAction.budgets,
          id: InsightIds.spendPace,
          why: 'Pain of paying (Prelec and Loewenstein): UPI and cards remove the feeling of money leaving, '
              'so pace slips without notice. Pace compares spend with where the limit says you should be today.',
        ));
      }
    }
    if (!cashRisk && month.income > 0 && e > 0 && month.spent > e * 0.70) {
      out.add(Insight(
        InsightLevel.watch,
        'Spending is ${pct(month.spent / e)} of income',
        'You spent ${inr(month.spent)} of ${inr(e)}. Needs and wants together are usually kept near 70%, '
            'so there is room for investing and a cash buffer.',
        actionLabel: 'See budgets',
        action: InsightAction.budgets,
        id: InsightIds.spendShare,
        why: '50/30/20 (Warren and Tyagi): needs 50%, wants 30%, saving and investing 20%.',
      ));
    }

    // 3. Expensive weekday.
    final byWeekday = <int, List<int>>{};
    month.dailySpent.forEach((d, v) {
      final wd = DateTime(month.month.year, month.month.month, d).weekday;
      byWeekday.putIfAbsent(wd, () => []).add(v);
    });
    if (month.dailySpent.length >= 7) {
      int? worst;
      var worstAvg = 0.0;
      byWeekday.forEach((wd, vs) {
        final avg = vs.reduce((a, b) => a + b) / vs.length;
        if (vs.length >= 2 && avg > worstAvg) {
          worst = wd;
          worstAvg = avg;
        }
      });
      if (worst != null) {
        final others = month.dailySpent.entries
            .where((e) => DateTime(month.month.year, month.month.month, e.key).weekday != worst)
            .map((e) => e.value)
            .toList();
        final othersAvg = others.isEmpty ? 0.0 : others.reduce((a, b) => a + b) / others.length;
        final worstTotal = byWeekday[worst]!.reduce((a, b) => a + b);
        if (othersAvg > 0 && worstAvg >= othersAvg * 2) {
          final name = _weekdays[worst! - 1];
          out.add(Insight(
            InsightLevel.watch,
            '$name cost ${(worstAvg / othersAvg).floor()}× more',
            '$name average ${inr(worstAvg.round())}. Other days average ${inr(othersAvg.round())}. '
                '$name made up ${pct(worstTotal / month.spent)} of the month.',
            actionLabel: 'See budgets',
            action: InsightAction.budgets,
            id: InsightIds.weekday,
          ));
        }
      }
    }

    // 4. Budgets full or over.
    final full = <String>[];
    month.budgets.forEach((c, limit) {
      final s = month.spentByCategory[c] ?? 0;
      if (limit > 0 && s >= limit * 0.95) {
        full.add(s > limit ? '$c is over by ${inr(s - limit)}' : '$c has ${inr(limit - s)} left');
      }
    });
    if (full.isNotEmpty) {
      out.add(Insight(
        InsightLevel.watch,
        full.length == 1 ? 'One budget is full' : '${full.length} budgets are full',
        '${full.join('. ')}.',
        actionLabel: 'See budgets',
        action: InsightAction.budgets,
        id: InsightIds.budgetsFull,
      ));
    }

    // 5. Old receivables.
    final todayKey = dayKey(month.today);
    for (final b in ledger.balances) {
      final since = b.openSinceDay;
      if (b.owesYou > 0 && since != null && todayKey - since >= 30) {
        out.add(Insight(
          InsightLevel.watch,
          '${b.person.name} owes you for ${todayKey - since} days',
          '${inr(b.owesYou)} still open. Small, old loans are the ones that get forgotten.',
          actionLabel: 'See people',
          action: InsightAction.people,
          id: InsightIds.receivable,
        ));
      }
    }

    // 6. Missed days pattern.
    final missed = month.missedDays;
    if (missed.isNotEmpty) {
      final count = <int, int>{};
      for (final d in missed) {
        final wd = DateTime(month.month.year, month.month.month, d).weekday;
        count[wd] = (count[wd] ?? 0) + 1;
      }
      final top = count.entries.reduce((a, b) => a.value >= b.value ? a : b);
      final pattern = missed.length >= 2 && top.value >= 2 ? ' ${top.value} of them were ${_weekdays[top.key - 1]}.' : '';
      out.add(Insight(
        InsightLevel.tip,
        missed.length == 1 ? '1 day not logged' : '${missed.length} days not logged',
        'Missing: ${missed.map((d) => '$d').join(', ')} ${monthShort.format(month.month)}.$pattern '
            'Tap a red day on Home to fill it in.',
        actionLabel: 'Go to calendar',
        action: InsightAction.home,
        id: InsightIds.missedDays,
      ));
    }

    // 7. Wins.
    if (investGoal > 0 && investedThisMonth >= investGoal) {
      out.add(Insight(
        InsightLevel.win,
        investStreak > 1 ? 'Paid yourself first, $investStreak months running' : 'Paid yourself first',
        '${inr(investedThisMonth)} invested this month, against your ${inr(investGoal)} goal.',
        id: InsightIds.investGoalMet,
      ));
    } else if (investGoal > 0 && month.isCurrentMonth) {
      out.add(Insight(
        InsightLevel.tip,
        'Investment goal not met yet',
        '${inr(investedThisMonth)} of ${inr(investGoal)} invested so far. Do it before the next spend, not after.',
        actionLabel: 'See investments',
        action: InsightAction.invest,
        id: InsightIds.investGoalPending,
      ));
    }
    // Spec Part 4c P0: investing 20%+ is a win only with real cash left (10%+, M3 watch line).
    final investedR = month.investedRatio, cashR = month.cashLeftRatio;
    if (investedR != null && cashR != null && investedR >= 0.2 && cashR >= 0.1) {
      out.add(Insight(InsightLevel.win, 'You invested ${pct(investedR)} and kept ${pct(cashR)} as cash',
          'Investing 20%+ while keeping cash for the month is the balance to aim for.',
          id: InsightIds.keptTarget));
    }
    final noSpend = month.noSpendDayList;
    if (noSpend.isNotEmpty && month.pacePerDay > 0) {
      out.add(Insight(
        InsightLevel.win,
        noSpend.length == 1 ? 'One no-spend day' : '${noSpend.length} no-spend days',
        'Each one puts about ${inr(month.pacePerDay)} back into your pace.',
        id: InsightIds.noSpend,
      ));
    }

    out.sort((a, b) => a.level.index.compareTo(b.level.index));
    return out;
  }
}
