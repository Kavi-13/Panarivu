import '../core/format.dart';
import '../models/bulk_split.dart';
import '../models/categories.dart';
import '../models/entry.dart';
import '../models/insights.dart';
import '../models/month_headline.dart';
import '../models/goals.dart';
import '../models/ledger.dart';
import '../models/mindset/score.dart';
import '../models/reconcile/payment_email.dart';
import '../models/reconcile/reconciler.dart';
import '../models/usual.dart';
import 'app_controller.dart';
import 'bulk_entry_controller.dart';
import 'reconcile_controller.dart';

/// Ready-to-render values derived from [AppController], shared by every screen.
/// The one place for budget/goal ratios, budget status rules and chart slices,
/// so views never compute money totals or ratios themselves.

/// Income / spending / investing summed over the last [months] months.
typedef PeriodTotals = ({int months, int income, int spent, int invested});

/// One expense category's spend against its monthly limit (0 = no limit).
typedef BudgetLine = ({BudgetCategory category, int spent, int limit});

/// Emergency cover (spec Part 4c P0 = Mindset A2): safe money against six months of needs.
typedef EmergencyCover = ({bool ready, int buffer, int target, int needMonthly, double months, double ratio});

/// One category row (Insights): amount, share, bar length, and for spec Part 4c its
/// comparison chip, trend line and last-6-months mini bars.
typedef CategoryRow = ({
  String name,
  int amount,
  double share,
  double ofTop,
  Comparison? vs,
  String? trend,
  List<int>? bars,
});

/// The four Trends tiles with their chips and captions (spec Part 4c).
typedef TrendTiles = ({
  Comparison income,
  Comparison spent,
  Comparison invested,
  Comparison cashLeft,
  double? investedRatio,
  double? cashLeftRatio,
  String? incomeCaption,
  String spentCaption,
  String investedCaption,
  String cashLeftCaption,
  String? note,
});

/// One slice of "where the investments sit".
typedef Holding = ({String name, int amount, double share});

/// One category of "where the money went": share of the month's spending and
/// size relative to the largest category (for the bar length).
typedef SpendShare = ({String name, int amount, double share, double ofTop});

/// Budget state of a spent/limit pair. Colour and caption both follow this.
enum BudgetStatus { noLimit, ok, nearLimit, over }

/// Share of a limit at which a budget counts as "limit reached".
const budgetWarnRatio = 0.95;

/// 50/30/20 rule: needs at most 50% of income, wants at most 30%, invest at least 20%.
/// Cash left is shown as a fourth part with the M3 tone (spec Part 4c P0).
const splitNeedsLimit = 0.5;
const splitWantsLimit = 0.3;
const splitInvestGoal = 0.2;

/// The single rule: over when spent > limit, near at ≥95%, else ok.
BudgetStatus budgetStatusOf(int spent, int limit) {
  if (limit <= 0) return BudgetStatus.noLimit;
  if (spent > limit) return BudgetStatus.over;
  if (spent >= limit * budgetWarnRatio) return BudgetStatus.nearLimit;
  return BudgetStatus.ok;
}

extension PeriodTotalsX on PeriodTotals {
  /// Net cash flow before investing.
  int get net => income - spent;
  double? get investedRatio => income == 0 ? null : invested / income;
  double? get cashLeftRatio => income == 0 ? null : (income - spent - invested) / income;
  int get spentPerMonth => months == 0 ? 0 : spent ~/ months;
}

extension BudgetLineX on BudgetLine {
  bool get hasLimit => limit > 0;
  double get ratio => limit == 0 ? 0 : spent / limit;
  int get left => limit - spent;
  BudgetStatus get status => budgetStatusOf(spent, limit);

  /// "Over by ₹x" · "Limit reached" (≥95%) · "₹x left" · "No limit".
  String get caption => switch (status) {
        BudgetStatus.noLimit => 'No limit',
        BudgetStatus.over => 'Over by ${inr(-left)}',
        BudgetStatus.nearLimit => 'Limit reached',
        BudgetStatus.ok => '${inr(left)} left',
      };

  /// "₹spent / ₹limit", or just "₹spent" without a limit.
  String get figures => hasLimit ? '${inr(spent)} / ${inr(limit)}' : inr(spent);
}

extension BatchX on Batch {
  /// "₹945 × 30 days" (≈ when the split was uneven, e.g. ₹933.34 / ₹933.33).
  String get figures => '${total % days == 0 ? '' : '≈'}${inr(perDay)} × $days ${days == 1 ? 'day' : 'days'}';

  /// "1 Nov – 30 Nov" (one date when the split covers a single day).
  String get range {
    final a = dayShort.format(fromDayKey(firstDay)), b = dayShort.format(fromDayKey(lastDay));
    return a == b ? a : '$a – $b';
  }
}

extension BulkEntryViewModel on BulkEntryController {
  /// Total of the splits that saving will replace (0 when none).
  int get replacedTotal => sameBatches.fold(0, (a, b) => a + b.total);

  /// The higher per-day amount of the preview (₹945), or 0 before the form is valid.
  int get perDay => preview.isEmpty ? 0 : preview.first;
}

extension ViewModels on AppController {
  /// "November" — month name only, from the shared month title format.
  String get monthName => monthTitle.format(month).split(' ').first;

  /// Suggest "Add monthly salary" on Home: no income and no bulk split yet this month.
  bool get suggestMonthlySalary => summary.income == 0 && batchesInMonth.isEmpty;

  /// The saved bulk split with [id] in the viewed month, if any.
  Batch? batchById(int id) => batchesInMonth.where((b) => b.id == id).firstOrNull;

  // ---- budgets ----

  /// A month limit exists: category budgets, or the auto limit from income (spec M2).
  bool get hasBudget => summary.limitTotal > 0;

  /// Spent / month limit (0 when there is none).
  double get budgetRatio => hasBudget ? summary.spent / summary.limitTotal : 0;

  /// Whole-month limit status (same rule as each category).
  BudgetStatus get budgetStatus => budgetStatusOf(summary.spent, summary.limitTotal);

  /// Spec M3 for the Home "Left" tile: the shared cash-left rule, with "win" for a
  /// comfortable month; null with no income.
  InsightLevel? get leftLevel {
    if (summary.income <= 0 || summary.plannedIncome <= 0) return null;
    return MonthHeadline.cashTone(summary) ?? InsightLevel.win;
  }

  /// Spec M7: the "how much can I spend each day" headline (Insights and Home).
  MonthHeadline get headline => MonthHeadline.of(summary);

  /// The headline's main sentence (spec M7 wording).
  String get headlineText {
    final h = headline;
    final limit = h.limitIsAuto ? 'auto limit' : 'budget';
    return switch (h.kind) {
      HeadlineKind.perDay => 'About ${inr(h.perDayPaise)} a day for ${_days(h.days)}',
      HeadlineKind.limitPassed => h.overByPaise > 0
          ? 'Spending has passed your $limit by ${inr(h.overByPaise)}'
          : 'Spending has used all of your $limit',
      HeadlineKind.incomePassed => 'Spending and investing passed income by ${inr(h.overByPaise)}',
      HeadlineKind.noCash => 'No cash left from this month\'s income',
      HeadlineKind.monthEndLeft => '${inr(h.cashLeftPaise ?? 0)} was left in cash at month end',
      HeadlineKind.monthEndOver => 'Spending and investing ran past income by ${inr(h.overByPaise)}',
      HeadlineKind.needIncome => 'Add this month\'s income to see what you can spend',
    };
  }

  /// The headline's second line: where the per-day figure comes from, or the cash per day
  /// when the limit is passed. Null when there is nothing to add.
  String? get headlineSubline {
    final h = headline;
    switch (h.kind) {
      case HeadlineKind.perDay:
        return switch (h.source) {
          HeadlineSource.cash => 'From your cash left',
          _ => h.limitIsAuto ? 'From your auto limit' : 'From your budget',
        };
      case HeadlineKind.limitPassed:
        final perDay = h.cashPerDayPaise;
        if (perDay == null) return null;
        return perDay > 0 ? 'About ${inr(perDay)} a day of cash for ${_days(h.days)}' : 'No cash left for the ${_days(h.days)} to go';
      default:
        return null;
    }
  }

  static String _days(int n) => n == 1 ? '1 day' : '$n days';

  /// Cash left per remaining day of the month (0 when none left or the month is over).
  int get leftPerDay => summary.left <= 0 || summary.daysLeft == 0 ? 0 : summary.left ~/ summary.daysLeft;

  /// "against your budget" or "against your auto limit" for the Home card.
  String get limitName => summary.limitIsAuto ? 'auto limit' : 'budget';

  /// Every active category with this month's spend and limit (Budgets screen), in name order.
  /// Archived or deleted categories still appear while they have spend or a limit this month,
  /// so totals always add up.
  List<BudgetLine> get budgetLines {
    final seen = <String>{};
    final lines = <BudgetLine>[];
    for (final c in categories) {
      final spent = summary.spentByCategory[c.name] ?? 0;
      final limit = summary.budgets[c.name] ?? 0;
      if (c.archived && spent == 0 && limit == 0) continue;
      seen.add(c.name);
      lines.add((category: c, spent: spent, limit: limit));
    }
    // spend/limits under a name with no category record (e.g. old data)
    for (final name in {...summary.spentByCategory.keys, ...summary.budgets.keys}) {
      if (seen.contains(name)) continue;
      lines.add((
        category: BudgetCategory(name: name, kind: Need.want),
        spent: summary.spentByCategory[name] ?? 0,
        limit: summary.budgets[name] ?? 0,
      ));
    }
    return lines;
  }

  /// True when the viewed month has no limits yet but an earlier month does.
  bool get canCopyBudgets => summary.budgets.isEmpty && previousBudgetMonth != null;

  /// "October" (or "December 2025" when in another year) for "Copy from …"; null if none.
  String? get previousBudgetMonthName {
    final p = previousBudgetMonth;
    if (p == null) return null;
    return p.year == month.year ? monthTitle.format(p).split(' ').first : monthTitle.format(p);
  }

  /// True when the user has not created any (non-archived) category yet.
  bool get hasNoCategories => activeCategories.isEmpty;

  /// Archived categories, for the "Archived categories" section.
  List<BudgetCategory> get archivedCategories => categories.where((c) => c.archived).toList();

  /// One-tap suggestions whose name is not already taken (archived included).
  List<(String, Need)> get categorySuggestions =>
      [for (final s in Categories.suggestions) if (categoryNamed(s.$1) == null) s];

  // ---- 50/30/20 check (each category's own Need/Want tag) ----

  bool get needsOverLimit => summary.needsRatio > splitNeedsLimit;
  bool get wantsOverLimit => summary.wantsRatio > splitWantsLimit;
  bool get investedBelowGoal => (summary.investedRatio ?? 0) < splitInvestGoal;

  /// Cash-left tone on the 50/30/20 card: the same M3 rule as Home's Left tile.
  /// Tone of the cash % on the split card, from the same ratio it shows (cash left ÷ income).
  InsightLevel? get cashLeftTone {
    final r = summary.cashLeftRatio;
    if (r == null) return null;
    return r < 0.05 ? InsightLevel.risk : (r < 0.10 ? InsightLevel.watch : null);
  }

  /// Only categories with a limit, most spent first (Home).
  List<BudgetLine> get budgetedLines => budgetLines.where((l) => l.hasLimit).toList()
    ..sort((a, b) => b.spent.compareTo(a.spent));

  /// This month's spend per category, largest first.
  /// Spec M3 for Insights → This month: where the month's income went. Shares are of
  /// income, or of the total out when spending and investing exceed income.
  ({List<({String label, int amount, double share})> parts, int base, int overBy}) get incomeSplit {
    final s = summary;
    final out = s.spent + s.invested;
    final base = s.income >= out ? s.income : out;
    double sh(int v) => base <= 0 ? 0 : v / base;
    return (
      parts: [
        (label: 'Spent', amount: s.spent, share: sh(s.spent)),
        (label: 'Invested', amount: s.invested, share: sh(s.invested)),
        if (s.left > 0) (label: 'Cash left', amount: s.left, share: sh(s.left)),
      ],
      base: base,
      overBy: out > s.income ? out - s.income : 0,
    );
  }

  /// Spec Part 4c C4: the split card's title states the finding.
  String get incomeSplitTitle {
    final s = summary;
    if (s.income <= 0) return 'Income vs expense';
    return s.left >= 0
        ? 'Of ${inr(s.income)}, ${inr(s.left)} is still cash'
        : 'Spending and investing passed ${inr(s.income)} by ${inr(-s.left)}';
  }

  /// Spec Part 4c C2 title, or null when spending is not above usual.
  String? get whatMovedTitle {
    final c = compare;
    if (c == null || c.spent.versus != Versus.above) return null;
    final when = c.cutDay == null ? 'for $monthName' : 'for ${c.cutDay} days';
    return 'Spending is ${inr(c.spent.delta)} above your usual $when';
  }

  String get whatMovedBody {
    final c = compare!;
    final by = c.cutDay == null ? '' : ' by day ${c.cutDay}';
    return '${inr(c.spent.value)} vs a usual ${inr(c.spent.usual)}$by.${c.moved.isEmpty ? '' : ' Most of it:'}';
  }

  /// This month's categories with their vs-usual chip (spec Part 4c C1).
  List<CategoryRow> get monthCategories => [
        for (final e in spendShares)
          (name: e.name, amount: e.amount, share: e.share, ofTop: e.ofTop, vs: compare?.byCategory[e.name], trend: null, bars: null),
      ];

  /// Trends categories over [months] (spec Part 4c C3): totals, mini bars and a trend line.
  List<CategoryRow> periodCategories(int months) {
    final p = comparePeriod(months);
    final total = p.categories.fold(0, (a, c) => a + c.amount);
    if (total <= 0) return const [];
    final top = p.categories.first.amount;
    return [
      for (final c in p.categories)
        (
          name: c.name,
          amount: c.amount,
          share: c.amount / total,
          ofTop: c.amount / top,
          vs: null, // Trends rows show the trend line instead of a chip (narrow rows)
          trend: c.risingMonths > 0 ? 'Rising ${c.risingMonths} months in a row' : null,
          bars: c.bars,
        ),
    ];
  }

  /// Spec Part 4c C4: "Food took 37% of spending" (or "… over 3 months").
  String categoryTitle(List<CategoryRow> rows, {required int months}) {
    if (rows.isEmpty) return 'Where the money went';
    final top = rows.first;
    return months == 1
        ? '${top.name} took ${pct(top.share)} of spending'
        : '${top.name} was ${pct(top.share)} of spending over $months months';
  }

  /// Spec Part 4c C1/C3: the Trends tiles. Values are the same cut numbers their chips
  /// compare (the current month to today), so number and chip always agree.
  TrendTiles trendTiles(int months) {
    final ({Comparison income, Comparison spent, Comparison invested, Comparison cashLeft}) c;
    if (months == 1) {
      final m = compare!;
      c = (income: m.income, spent: m.spent, invested: m.invested, cashLeft: m.cashLeft);
    } else {
      final p = comparePeriod(months);
      c = (income: p.income, spent: p.spent, invested: p.invested, cashLeft: p.cashLeft);
    }
    final income = c.income.value;
    double? of(int v) => income == 0 ? null : v / income;
    final day = compare?.cutDay;
    String perMonth(int v) => '${inr(_wholeRupees(v / months))}/month';
    final soFar = day == null ? '' : (months == 1 ? 'First $day days' : 'To day $day of $monthName');
    return (
      income: c.income,
      spent: c.spent,
      invested: c.invested,
      cashLeft: c.cashLeft,
      investedRatio: of(c.invested.value),
      cashLeftRatio: of(c.cashLeft.value),
      incomeCaption: months == 1 ? (day == null ? null : soFar) : perMonth(income),
      spentCaption: months == 1
          ? (day == null ? '${inr(summary.averagePerLoggedDay)}/day average' : '$soFar, like for like')
          : perMonth(c.spent.value),
      investedCaption: months == 1 ? '${inr(c.invested.value)} of income' : perMonth(c.invested.value),
      cashLeftCaption: '${inr(c.cashLeft.value, signed: true)} after spending and investing',
      note: months == 1
          ? (day == null ? null : 'Each month is compared on its first $day days: the usual is the middle of your last 6 months.')
          : 'Compared with the $months months before${day == null ? '' : ', with $monthName and its match both cut to day $day'}.',
    );
  }

  static int _wholeRupees(double paise) => (paise / 100).round() * 100;

  // ---- goal pace (spec Part 4c G1) ----

  GoalPlan get goalPlan => Goals.plan(goalProgress, investmentsForPlan, today);

  /// "1 of 2 goals is behind: ₹12,440 behind on …", or that all are on track. Null without goals.
  String? get goalsHeadline {
    final active = [for (final p in goalProgress) if (p.status != GoalStatus.done) p];
    if (goalProgress.isEmpty) return null;
    if (active.isEmpty) return 'Every goal is done';
    final behind = [for (final p in active) if (p.behind) p]..sort((a, b) => b.behindShare.compareTo(a.behindShare));
    if (behind.isEmpty) return active.length == 1 ? 'Your goal is on track' : 'All ${active.length} goals are on track';
    final worst = behind.first;
    final t = worst.targets.firstWhere((x) => x.clearlyBehind);
    final lead = active.length == 1 ? 'Behind' : '${behind.length} of ${active.length} goals ${behind.length == 1 ? 'is' : 'are'} behind';
    return '$lead: ${t.unit.format(-t.pace)} behind on ${worst.goal.name}';
  }

  /// "Goals need ₹6,370 a month + 0.65 g. You linked ₹3,300 a month lately."
  String get goalsNeedLine {
    final p = goalPlan;
    final grams = p.gramsPerMonth > 0 ? ' + ${MeasureUnit.grams.format(p.gramsPerMonth)}' : '';
    return 'Goals need ${inr(p.rupeesPerMonth)} a month$grams. You linked ${inr(p.linkedPerMonth)} a month lately.';
  }

  List<SpendShare> get spendShares {
    final cats = summary.spentByCategory; // already sorted, largest first
    final total = summary.spent;
    if (cats.isEmpty || total <= 0) return const [];
    final top = cats.values.first;
    return [
      for (final e in cats.entries) (name: e.key, amount: e.value, share: e.value / total, ofTop: e.value / top),
    ];
  }

  // ---- investing ----

  /// This month's investment against the monthly goal (0 when no goal).
  double get investGoalRatio => investGoal <= 0 ? 0 : investment.thisMonth / investGoal;

  bool get investGoalMet => investGoal > 0 && investGoalRatio >= 1;

  /// The one emergency-fund number (Invest card and Mindset runway agree).
  EmergencyCover get emergency {
    final r = mindset.runway;
    final ready = r.available && r.needMonthly > 0;
    final need = _wholeRupees(r.needMonthly.toDouble()); // shown in rupees; months use the exact figure
    final target = need * 6;
    return (
      ready: ready,
      buffer: r.coreBuffer,
      target: target,
      needMonthly: need,
      months: r.coreRunway ?? 0,
      ratio: !ready || target == 0 ? 0 : (r.coreBuffer / target).clamp(0, 1).toDouble(),
    );
  }

  /// Totals of the last [months] (1–6) months ending at the viewed month.
  PeriodTotals periodTotals(int months) {
    final n = months.clamp(1, trend.length);
    final ts = trend.skip(trend.length - n);
    return (
      months: n,
      income: ts.fold(0, (a, t) => a + t.income),
      spent: ts.fold(0, (a, t) => a + t.spent),
      invested: ts.fold(0, (a, t) => a + t.invested),
    );
  }

  /// Investment totals by category, largest first. Beyond [maxSlices] the
  /// smallest are folded into "Other" so the chart never needs more colours.
  List<Holding> investHoldings({int maxSlices = 6}) {
    final total = investment.total;
    if (total <= 0) return const [];
    final all = investment.byCategory.entries.toList();
    final out = <String, int>{};
    if (all.length <= maxSlices) {
      for (final e in all) {
        out[e.key] = e.value;
      }
    } else {
      final keep = all.where((e) => e.key != 'Other').take(maxSlices - 1);
      for (final e in keep) {
        out[e.key] = e.value;
      }
      out['Other'] = total - out.values.fold(0, (a, b) => a + b);
    }
    return [for (final e in out.entries) (name: e.key, amount: e.value, share: e.value / total)];
  }

  // ---- people ----

  /// People with any history, open balances first (already sorted by the ledger).
  List<PersonBalance> get peopleBalances => ledger.balances;

  // ---- insights ----

  /// How many insights there are of each level (levels with none are left out).
  Map<InsightLevel, int> get insightCounts {
    final m = <InsightLevel, int>{};
    for (final i in insights) {
      m[i.level] = (m[i.level] ?? 0) + 1;
    }
    return {for (final l in InsightLevel.values) if (m[l] != null) l: m[l]!};
  }

  /// Short summary sentence for the top of Insights.
  String get monthInOneLine {
    final s = summary;
    // Spec M3: investing and cash left are said apart, never as one "kept" figure.
    final String first;
    if (s.income <= 0) {
      first = 'No income logged yet';
    } else if (s.left < 0) {
      first = 'Spending and investing are ${inr(-s.left)} more than income';
    } else {
      first = 'You invested ${pctFine(s.invested / s.income)} and have ${pctFine(s.left / s.income)} of income left in cash';
    }
    String pace = '';
    if (s.limitTotal > 0 && s.isCurrentMonth) {
      pace = (s.pace ?? 0) <= 1.0 ? ', spending on pace' : ', spending ahead of pace';
    } else if (s.limitTotal > 0 && s.isPastMonth) {
      pace = s.spent <= s.limitTotal ? ', within the limit' : ', over the limit';
    }
    final urgent = [for (final i in insights) if (i.level == InsightLevel.risk || i.level == InsightLevel.watch) i.title];
    final String next;
    if (urgent.isEmpty) {
      next = 'Nothing needs you right now.';
    } else if (urgent.length == 1) {
      next = 'One thing needs you: ${urgent.first}.';
    } else {
      next = '${urgent.length} things need you. Start with “${urgent[0]}” and “${urgent[1]}”.';
    }
    return '$first$pace. $next';
  }
}

// ---- money mindset (Dashboard "Mindset analysis", Insights score card) ----

/// Filter chips above the mindset checks.
enum MindsetFilter { all, attention, wins, noData }

extension MindsetFilterX on MindsetFilter {
  String get label => const ['All', 'Needs attention', 'Wins', 'Not enough data'][index];

  bool matches(MetricResult r) => switch (this) {
        MindsetFilter.all => true,
        MindsetFilter.attention => r.available && (r.level == InsightLevel.risk || r.level == InsightLevel.watch),
        MindsetFilter.wins => r.available && r.level == InsightLevel.win,
        MindsetFilter.noData => !r.available,
      };
}

String _months(double? m) => m == null ? '—' : '${oneDecimal(m)} ${m == 1 ? 'month' : 'months'}';
String _n(int n, String one) => '$n ${n == 1 ? one : '${one}s'}';
String _signedPct(double? r) => r == null ? '—' : '${r > 0 ? '+' : r < 0 ? '−' : '±'}${pct(r.abs())}';
String _yearsText(double? y) => y == null || y >= 60 ? '60+' : '${y.round()}';

/// Display values of one mindset check: the short headline figure and a few key numbers.
extension MetricResultView on MetricResult {
  /// "52% kept", "0.7 months", "61/100" — '' when not available.
  String get keyValue {
    if (!available) return '';
    final r = this;
    return switch (r) {
      SavingsRateResult(:final rate) => rate == null ? '' : '${pct(rate)} kept',
      RunwayResult(:final coreRunway) => _months(coreRunway),
      RoomForErrorResult(:final score) => score == null ? '' : '$score/100',
      LifestyleCreepResult(:final spendGrowth) => 'Spending ${_signedPct(spendGrowth)}',
      WantsDriftResult(:final recent) => recent == null ? '' : 'Wants ${pct(recent)}',
      EnoughResult(:final enough, :final stableNoRaise, :final cvSpend) =>
        enough ? 'Enough' : (stableNoRaise ? 'Steady' : (cvSpend == null ? '' : '±${pct(cvSpend)}')),
      ImpulseResult(:final impulseDays) => _n(impulseDays.length, 'impulse day'),
      IncomeConcentrationResult(:final topShare) => topShare == null ? '' : 'Top ${pct(topShare)}',
      PayYourselfFirstResult(:final streak) => '$streak-month streak',
      DebtPressureResult(:final payTotal) => payTotal == 0 ? 'No debts' : 'Owe ${inrShort(payTotal)}',
      CompoundingResult(:final currentRun) => '$currentRun-month run',
      ConsciousSplitResult(:final needPct) => needPct == null ? '' : 'Needs ${pct(needPct)}',
      BarbellResult(:final growthShare) => growthShare == null ? '' : 'Growth ${pct(growthShare)}',
      WealthScoreResult(:final score) => score == null ? '' : '$score/100',
      _ => '',
    };
  }

  /// 2–4 labelled figures for "Your numbers".
  List<(String, String)> get numbers {
    if (!available) return const [];
    final r = this;
    return switch (r) {
      SavingsRateResult() => [
          ('Kept of income', r.rate == null ? '—' : pct(r.rate!)),
          ('Income, ${_n(r.months, 'month')}', inr(r.income)),
          ('Spent, ${_n(r.months, 'month')}', inr(r.spent)),
          ('Years to freedom', '${_yearsText(r.classicYears)}–${_yearsText(r.conservativeYears)} years'),
        ],
      RunwayResult() => [
          ('Safe money minus what you owe', inr(r.coreBuffer)),
          ('Essentials per month', inr(r.needMonthly)),
          ('Essentials covered', _months(r.coreRunway)),
          ('All spending, incl. growth', _months(r.fullRunway)),
        ],
      RoomForErrorResult() => [
          ('Runway', '${r.runwayPts.round()} of 45'),
          ('Savings', '${r.savingsPts.round()} of 25'),
          ('Low debt', '${r.debtPts.round()} of 20'),
          ('Income', '${r.incomePts.round()} of 10'),
        ],
      LifestyleCreepResult() => [
          ('Spending per month', '${inr(r.spendPrior)} → ${inr(r.spendRecent)}'),
          ('Income per month', '${inr(r.incomePrior)} → ${inr(r.incomeRecent)}'),
          ('Change in spending', _signedPct(r.spendGrowth)),
          ('Change in income', _signedPct(r.incomeGrowth)),
        ],
      WantsDriftResult() => [
          ('Wants, recent', r.recent == null ? '—' : '${pct(r.recent!)} of spending'),
          ('Wants, usual', r.baseline == null ? '—' : '${pct(r.baseline!)} of spending'),
          ('Wants of income', r.wantsOfIncome == null ? '—' : pct(r.wantsOfIncome!)),
          if (r.newNormal.isNotEmpty) ('Over budget 3 months', r.newNormal.join(', ')),
        ],
      EnoughResult() => [
          ('Months compared', '${r.months}'),
          ('Spending swings', r.cvSpend == null ? '—' : '±${pct(r.cvSpend!)}'),
          ('Income up, lifestyle steady', r.enough ? 'Yes' : 'No'),
        ],
      ImpulseResult() => [
          ('Logged days', '${r.loggedDays}'),
          ('Usual day', inr(r.median)),
          ('Impulse days', '${r.impulseDays.length}${r.impulseShare == null ? '' : ' · ${pct(r.impulseShare!)} of spending'}'),
          if (r.tailDays.isNotEmpty) ('Big essentials days', '${r.tailDays.length}'),
        ],
      IncomeConcentrationResult() => [
          ('Main source', '${r.topSource}${r.topShare == null ? '' : ' · ${pct(r.topShare!)}'}'),
          if (r.sideSource.isNotEmpty) ('Next source', '${r.sideSource} · ${pct(r.shares[r.sideSource] ?? 0)}'),
          ('Main source covers essentials + investing', r.covers ? 'Yes' : 'No'),
        ],
      PayYourselfFirstResult() => [
          ('Current streak', _n(r.streak, 'month')),
          ('Last 6 months', r.rate6 == null ? '—' : '${(r.rate6! * 6).round()} of 6'),
          ('Payday', 'Day ${r.payday}'),
          ('Goal, half by day ${r.payday + 6}', inr(r.goal)),
        ],
      DebtPressureResult() => [
          ('Fixed payments of income', r.foir == null ? '—' : pct(r.foir!)),
          ('You owe', inr(r.payTotal)),
          ('Owed to you', inr(r.recTotal)),
          if (r.recAged > 0) ('Owed for over 3 months', inr(r.recAged)),
        ],
      CompoundingResult() => [
          ('Current run', _n(r.currentRun, 'month')),
          ('Longest run', _n(r.longestRun, 'month')),
          ('Months with investing', r.consistency == null ? '—' : pct(r.consistency!)),
          ('Gaps', '${r.interruptions}'),
        ],
      ConsciousSplitResult() => [
          ('Needs', r.needPct == null ? '—' : '${pct(r.needPct!)} of income'),
          ('Wants', r.wantPct == null ? '—' : '${pct(r.wantPct!)} of income'),
          ('Kept', r.keptPct == null ? '—' : '${pct(r.keptPct!)} of income'),
          ('Invested', r.investedPct == null ? '—' : '${pct(r.investedPct!)} of income'),
        ],
      BarbellResult() => [
          ('Total invested', inr(r.total)),
          ('Safe and locked', r.safeShare == null ? '—' : pct(r.safeShare!)),
          ('Growth', r.growthShare == null ? '—' : pct(r.growthShare!)),
          if (r.topCat.isNotEmpty) ('Largest category', '${r.topCat} · ${pct(r.topCatShare ?? 0)}'),
        ],
      _ => const [],
    };
  }

  /// The source as a full link, for selectable text.
  String get sourceLink {
    final s = why.source;
    return s.startsWith('docs/') ? s : 'https://$s';
  }
}

extension WealthScoreView on WealthScoreResult {
  /// "Up 4 since last month" / "Down 2 …" / "Same as last month"; null when unknown.
  String? get deltaText => delta == null
      ? null
      : delta! > 0
          ? 'Up $delta since last month'
          : delta! < 0
              ? 'Down ${-delta!} since last month'
              : 'Same as last month';

  /// Shown instead of the score while there is not enough data.
  String get waitText => monthsToScore > 0
      ? 'Score appears after $monthsToScore more ${monthsToScore == 1 ? 'month' : 'months'} of logging.'
      : note;
}

extension ScoreComponentView on ScoreComponent {
  /// "65/100", or "Not enough data".
  String get figures => sub == null ? 'Not enough data' : '${sub!.round()}/100';
}

extension MindsetViewModel on AppController {
  /// A1–A13 in spec order (the score, A14, has its own card).
  List<MetricResult> get mindsetChecks => mindset.all.where((r) => r.metric != MindsetMetric.wealthScore).toList();
}

// ---------- Reconcile ----------

extension PendingPaymentView on PendingPayment {
  String get title => '${payee ?? 'Payment'} · ${inr(totalPaise)}';
  String get when => paidAt != null ? '${dayShort.format(paidAt!)}, ${timeShort.format(paidAt!)}' : dayShort.format(day);
}

extension ReconcileResultView on ReconcileResult {
  /// Why this card is shown, plus the mail that backs it.
  String hint({required bool connected}) {
    final why = switch (verdict) {
      Verdict.autoPaid => 'Confirmed by a bank mail.',
      Verdict.confirmPaid => 'A bank mail matches the amount and time.',
      Verdict.looksFailed => 'A bank mail says this payment failed.',
      Verdict.noEvidence => connected ? 'No matching bank mail yet.' : 'Did it go through?',
    };
    final ev = evidence;
    return ev == null ? why : '$why ${ev.party == null ? '' : '${ev.party} · '}${ev.line}';
  }
}

extension PaymentEvidenceView on PaymentEvidence {
  String get title => '${isDebit ? 'Paid' : 'Received'} ${inr(amountPaise)}${party == null ? '' : ' · $party'}';
  String? get party => payee ?? vpa;
  String get line =>
      '$senderLabel · ${dayShort.format(at)}, ${timeShort.format(at)}${upiRef == null ? '' : ' · ref $upiRef'}';
}

extension UnknownEntryView on Entry {
  String get unknownTitle => '${kind == EntryKind.expense ? 'Paid' : 'Received'} ${inr(amountPaise)}${payee == null ? '' : ' · $payee'}';
  String get unknownLine => '${dayShort.format(fromDayKey(day))} · $note${bankRef == null ? '' : ' · ref $bankRef'}';
}

extension PaidBackView on PaidBack {
  String get title => '${who.person.name} paid you ${inr(amountPaise)}';
  String get line => '${entry?.unknownLine ?? mail!.line}${payee == null ? '' : ' · $payee'}';
  String get owesLine {
    final first = who.person.name.split(RegExp(r'\s+')).first;
    return '$first owes you ${inr(who.owesYou)}. After this: ${inr(who.owesYou - amountPaise)}.';
  }
}

extension ReconcileStatusView on ReconcileController {
  /// Waiting for the user: payments to confirm, paid-back checks and Unknown to tag.
  /// Home's "Paid you back?" line: one name, or how many.
  String? get paidBackHomeLine {
    final p = paidBack;
    if (p.isEmpty) return null;
    return p.length == 1 ? '${p.single.title}?' : '${p.length} money-in mails look like repayments';
  }

  /// The ☰ button shows a dot: something to confirm or tag, or Gmail needs Connect.
  bool get menuDot => needsReconnect || waitingCount > 0;

  int get waitingCount {
    final offered = paidBack;
    final u = unknownShownFor(offered);
    return toConfirm.length + offered.length + u.entries.length + u.mails.length;
  }

  /// Unknown items not already offered as "Paid you back?".
  ({List<Entry> entries, List<PaymentEvidence> mails}) get unknownShown => unknownShownFor(paidBack);

  ({List<Entry> entries, List<PaymentEvidence> mails}) unknownShownFor(List<PaidBack> paidBack) {
    final offered = {for (final p in paidBack) p.key};
    return (
      entries: [for (final e in unknownEntries) if (!offered.contains('e${e.id}')) e],
      mails: [for (final m in newMails) if (!offered.contains('m${m.messageId}')) m],
    );
  }

  /// "Last synced 20 Dec, 10:42 AM · 1 confirmed · 2 saved as Unknown · 1 self transfer skipped".
  String get syncStatus {
    final last = lastSync;
    if (last == null) return 'Not synced yet';
    final r = lastResult;
    return [
      'Last synced ${dayShort.format(last)}, ${timeShort.format(last)}',
      if (r != null && r.confirmed > 0) '${r.confirmed} confirmed',
      if (r != null && r.saved > 0) '${r.saved} saved as Unknown',
      if (r != null && r.selfSkipped > 0) '${_n(r.selfSkipped, 'self transfer')} skipped',
    ].join(' · ');
  }
}
