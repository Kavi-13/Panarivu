import '../core/format.dart';
import 'categories.dart';
import 'entry.dart';

/// One thing a goal needs: an amount of one investment type, in that type's unit
/// ([MeasureUnit]): paise for rupee types, milligrams for gram types (gold, silver).
class GoalTarget {
  final String category;
  final int amount;
  const GoalTarget({required this.category, required this.amount});

  @override
  bool operator ==(Object other) => other is GoalTarget && other.category == category && other.amount == amount;
  @override
  int get hashCode => Object.hash(category, amount);
}

/// A savings goal with a start and a target date ("Amma & Appa's 60th wedding":
/// 8 g gold + 250 g silver + ₹60,000 by 15 Aug 2027). Only investments linked to it
/// ([Entry.goalId]) between the two dates count.
class Goal {
  final int? id;
  final String name;
  final int startDay, targetDay; // day keys
  final bool onHome; // pinned to the Home board
  final List<GoalTarget> targets;

  const Goal(
      {this.id,
      required this.name,
      required this.startDay,
      required this.targetDay,
      this.onHome = false,
      this.targets = const []});

  Goal copyWith({int? id, String? name, int? startDay, int? targetDay, bool? onHome, List<GoalTarget>? targets}) => Goal(
        id: id ?? this.id,
        name: name ?? this.name,
        startDay: startDay ?? this.startDay,
        targetDay: targetDay ?? this.targetDay,
        onHome: onHome ?? this.onHome,
        targets: targets ?? this.targets,
      );

  bool needs(String category) => targets.any((t) => _same(t.category, category));
  /// Investments from the start date on count. After the target date they still count
  /// (the goal shows "Date passed" and keeps filling up).
  bool countsOn(int day) => day >= startDay;

  Map<String, Object?> toMap() => {
        'id': id,
        'name': name,
        'start_day': startDay,
        'target_day': targetDay,
        'on_home': onHome ? 1 : 0,
        'targets': [for (final t in targets) {'category': t.category, 'amount': t.amount}],
      };

  factory Goal.fromMap(Map<String, Object?> m) => Goal(
        id: m['id'] as int?,
        name: m['name'] as String,
        startDay: m['start_day'] as int,
        targetDay: m['target_day'] as int,
        onHome: (m['on_home'] as int? ?? 0) == 1,
        targets: [
          for (final t in (m['targets'] as List? ?? const []).cast<Map<String, Object?>>())
            GoalTarget(category: t['category'] as String, amount: t['amount'] as int),
        ],
      );
}

bool _same(String a, String b) => a.toLowerCase() == b.toLowerCase();

enum GoalStatus { active, done, missed }

/// What goals need a month (rupees, and milligrams apart) vs what was linked lately.
typedef GoalPlan = ({int rupeesPerMonth, int gramsPerMonth, int linkedPerMonth, int unlinkedPerMonth});

extension GoalPlanX on GoalPlan {
  /// Rupees a month the goals need beyond what is linked now (0 when covered).
  int get shortBy => rupeesPerMonth > linkedPerMonth ? rupeesPerMonth - linkedPerMonth : 0;

  /// All investing a month lately, linked or not.
  int get investsPerMonth => linkedPerMonth + unlinkedPerMonth;
}

/// Progress of one target. Amounts are in [unit] (paise or milligrams).
class TargetProgress {
  final String category;
  final MeasureUnit unit;
  final int target, have;

  /// What to put in each month to finish on time; 0 once reached, null after the date.
  final int? perMonth;

  /// Spec Part 4c G1: where a straight line from start to target date says you should be today.
  final int expected;

  /// Likely finish at the pace since the start date, and its range from the fastest and
  /// slowest of the last 3 complete months (null: not enough to say).
  final DateTime? likely, earliest, latest;

  const TargetProgress({
    required this.category,
    required this.unit,
    required this.target,
    required this.have,
    required this.perMonth,
    this.expected = 0,
    this.likely,
    this.earliest,
    this.latest,
  });

  int get remaining => have >= target ? 0 : target - have;
  double get fraction => target <= 0 ? 1 : (have / target).clamp(0.0, 1.0);
  bool get reached => have >= target;

  /// Ahead (+) or behind (−) the on-track line.
  int get pace => have - expected;
  bool get behind => !reached && pace < 0;

  /// Behind by more than 2% of the target: enough to call the goal behind.
  bool get clearlyBehind => behind && -pace * 50 > target;

  /// Position of the on-track line on the bar (0–1).
  double get expectedFraction => target <= 0 ? 1 : (expected / target).clamp(0.0, 1.0);
}

class GoalProgress {
  final Goal goal;
  final List<TargetProgress> targets;

  /// Whole months from today to the target date (at least 1 while the date is ahead; 0 after).
  final int monthsLeft;

  /// Days from today to the target date (negative once it has passed).
  final int daysLeft;
  final GoalStatus status;

  const GoalProgress(
      {required this.goal, required this.targets, required this.monthsLeft, required this.daysLeft, required this.status});

  /// Spec Part 4c G1: some target is behind the on-track line by more than 2% of it.
  bool get behind => status != GoalStatus.done && targets.any((x) => x.clearlyBehind);

  /// How far behind the furthest target is, as a share of its target (0 when none is behind).
  double get behindShare => targets.fold(0.0, (a, x) {
        final s = x.behind && x.target > 0 ? -x.pace / x.target : 0.0;
        return s > a ? s : a;
      });

  /// [investments] may hold any entries; only investments linked to [goal], in a target's
  /// category and on or after its start date count. Gram targets add up [Entry.quantityMg].
  static GoalProgress of(
      Goal goal, List<Entry> investments, MeasureUnit Function(String category) unitOf, DateTime today) {
    final t = dayKey(today);
    final ahead = t <= goal.targetDay;
    final months = ahead ? _wholeMonths(dateOnly(today), fromDayKey(goal.targetDay)).clamp(1, 1 << 30) : 0;
    final targets = [
      for (final target in goal.targets) _target(goal, target, investments, unitOf(target.category), months, ahead, t),
    ];
    final done = targets.isNotEmpty && targets.every((x) => x.reached);
    return GoalProgress(
      goal: goal,
      targets: targets,
      monthsLeft: months,
      daysLeft: goal.targetDay - t,
      status: done ? GoalStatus.done : (ahead ? GoalStatus.active : GoalStatus.missed),
    );
  }

  static TargetProgress _target(
      Goal g, GoalTarget target, List<Entry> investments, MeasureUnit unit, int months, bool ahead, int today) {
    var have = 0;
    final t = fromDayKey(today);
    // The last 3 complete months, only those that start on or after the goal's start month.
    final startMonth = fromDayKey(g.startDay);
    final firstRecent = DateTime(t.year, t.month - 3);
    // A month counts only from its 1st: a goal started on the 20th skips that part month.
    final from0 = DateTime(startMonth.year, startMonth.month + (startMonth.day == 1 ? 0 : 1));
    final recentStart = from0.isAfter(firstRecent) ? from0 : firstRecent;
    final recentFrom = dayKey(recentStart), recentTo = dayKey(DateTime(t.year, t.month)) - 1;
    final skip = (recentStart.year - firstRecent.year) * 12 + recentStart.month - firstRecent.month; // months before start
    final recent = [0, 0, 0]; // the last 3 complete months, oldest first
    for (final e in investments) {
      if (e.kind != EntryKind.investment || e.goalId != g.id || !g.countsOn(e.day)) continue;
      if (e.category == null || !_same(e.category!, target.category)) continue;
      final v = unit == MeasureUnit.grams ? (e.quantityMg ?? 0) : e.amountPaise;
      have += v;
      if (e.day >= recentFrom && e.day <= recentTo) {
        final d = fromDayKey(e.day);
        recent[(d.year - t.year) * 12 + d.month - t.month + 3] += v;
      }
    }
    final total = g.targetDay - g.startDay;
    final elapsed = (today - g.startDay).clamp(0, total);
    final step0 = unit == MeasureUnit.grams ? 10 : 100; // 0.01 g or ₹1
    final expected = total <= 0 ? target.amount : (target.amount * elapsed / total / step0).round() * step0;
    final left0 = have >= target.amount ? 0 : target.amount - have;
    DateTime? finishAt(double perMonth) =>
        perMonth <= 0 ? null : t.add(Duration(days: (left0 / perMonth * _daysPerMonth).round()));
    final sinceStart = today - g.startDay;
    final canSay = left0 > 0 && have > 0 && sinceStart >= 61;
    final window = skip >= 3 ? <int>[] : recent.sublist(skip);
    final fastest = window.isEmpty ? 0 : window.reduce((a, b) => a > b ? a : b);
    final slowest = window.isEmpty ? 0 : window.reduce((a, b) => a < b ? a : b);
    final likely = canSay ? finishAt(have / (sinceStart / _daysPerMonth)) : null;
    DateTime? notAfter(DateTime? d, DateTime? cap) => d == null || cap == null || !d.isAfter(cap) ? d : cap;
    DateTime? notBefore(DateTime? d, DateTime? floor) => d == null || floor == null || !d.isBefore(floor) ? d : floor;
    final left = have >= target.amount ? 0 : target.amount - have;
    // Round up to a step a person can act on: 0.01 g (10 mg) or ₹1 (100 paise).
    final step = unit == MeasureUnit.grams ? 10 : 100;
    final chunk = months * step; // integer ceiling: no doubles in money maths
    final perMonth = !ahead ? null : (left + chunk - 1) ~/ chunk * step;
    return TargetProgress(
      category: target.category,
      unit: unit,
      target: target.amount,
      have: have,
      perMonth: perMonth,
      expected: expected,
      likely: likely,
      // Kept around the likely date: earliest ≤ likely ≤ latest.
      earliest: notAfter(canSay && fastest > 0 ? finishAt(fastest.toDouble()) : null, likely),
      latest: notBefore(canSay && slowest > 0 ? finishAt(slowest.toDouble()) : null, likely),
    );
  }

  static const _daysPerMonth = 30.4375;

  /// Calendar months between two dates, a partly finished month not counted (26 Dec → 15 Aug = 7).
  static int _wholeMonths(DateTime from, DateTime to) {
    final m = (to.year - from.year) * 12 + to.month - from.month;
    return to.day < from.day ? m - 1 : m;
  }
}

class Goals {
  Goals._();

  /// Most goals the Home board shows.
  static const homeMax = 3;
  static const maxNameLength = 40;

  /// Goals pinned to Home, nearest target date first, at most [homeMax].
  static List<Goal> forHome(List<Goal> goals) =>
      ([...goals.where((g) => g.onHome)]..sort((a, b) => a.targetDay.compareTo(b.targetDay))).take(homeMax).toList();

  /// Goals an investment of [category] on [day] can be kept for: they need that category,
  /// have started by that day and are not finished ([done] ids). In the order given.
  static List<Goal> forInvestment(List<Goal> goals, String category, int day, {Set<int> done = const {}}) =>
      [for (final g in goals) if (g.needs(category) && g.countsOn(day) && !done.contains(g.id)) g];

  /// Spec Part 4c G1: what active goals need each month (rupees; grams apart) against the
  /// average linked to goals over the last 3 complete months.
  static GoalPlan plan(List<GoalProgress> progress, List<Entry> investments, DateTime today) {
    var rupees = 0, grams = 0;
    // "Linked" counts only money toward what "need" measures: rupee targets of active goals.
    final rupeeTargets = <int, Set<String>>{};
    for (final p in progress.where((p) => p.status == GoalStatus.active)) {
      for (final t in p.targets) {
        final need = t.perMonth ?? 0;
        if (t.unit == MeasureUnit.grams) {
          grams += need;
        } else {
          rupees += need;
          if (p.goal.id != null) (rupeeTargets[p.goal.id!] ??= {}).add(t.category.toLowerCase());
        }
      }
    }
    final from = dayKey(DateTime(today.year, today.month - 3)), to = dayKey(DateTime(today.year, today.month)) - 1;
    var linked = 0, all = 0;
    for (final e in investments) {
      if (e.kind != EntryKind.investment || e.day < from || e.day > to) continue;
      all += e.amountPaise;
      final cats = rupeeTargets[e.goalId];
      if (cats != null && e.category != null && cats.contains(e.category!.toLowerCase())) linked += e.amountPaise;
    }
    return (rupeesPerMonth: rupees, gramsPerMonth: grams, linkedPerMonth: linked ~/ 3, unlinkedPerMonth: (all - linked) ~/ 3);
  }

  /// Null when the goal can be saved; otherwise a short reason for the user.
  static String? check(Goal g) {
    if (g.name.trim().isEmpty) return 'Give the goal a name';
    if (g.name.trim().length > maxNameLength) return 'Keep the name to $maxNameLength characters';
    if (g.targetDay <= g.startDay) return 'The target date must be after the start date';
    if (g.targets.isEmpty) return 'Add at least one target';
    final seen = <String>{};
    for (final t in g.targets) {
      if (!seen.add(t.category.toLowerCase())) return 'Each category can be used once in a goal';
      if (t.amount <= 0) return 'Enter an amount for ${t.category}';
    }
    return null;
  }
}
