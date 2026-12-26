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

/// Progress of one target. Amounts are in [unit] (paise or milligrams).
class TargetProgress {
  final String category;
  final MeasureUnit unit;
  final int target, have;

  /// What to put in each month to finish on time; 0 once reached, null after the date.
  final int? perMonth;

  const TargetProgress(
      {required this.category, required this.unit, required this.target, required this.have, required this.perMonth});

  int get remaining => have >= target ? 0 : target - have;
  double get fraction => target <= 0 ? 1 : (have / target).clamp(0.0, 1.0);
  bool get reached => have >= target;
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

  /// [investments] may hold any entries; only investments linked to [goal], in a target's
  /// category and on or after its start date count. Gram targets add up [Entry.quantityMg].
  static GoalProgress of(
      Goal goal, List<Entry> investments, MeasureUnit Function(String category) unitOf, DateTime today) {
    final t = dayKey(today);
    final ahead = t <= goal.targetDay;
    final months = ahead ? _wholeMonths(dateOnly(today), fromDayKey(goal.targetDay)).clamp(1, 1 << 30) : 0;
    final targets = [
      for (final target in goal.targets) _target(goal, target, investments, unitOf(target.category), months, ahead),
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
      Goal g, GoalTarget target, List<Entry> investments, MeasureUnit unit, int months, bool ahead) {
    var have = 0;
    for (final e in investments) {
      if (e.kind != EntryKind.investment || e.goalId != g.id || !g.countsOn(e.day)) continue;
      if (e.category == null || !_same(e.category!, target.category)) continue;
      have += unit == MeasureUnit.grams ? (e.quantityMg ?? 0) : e.amountPaise;
    }
    final left = have >= target.amount ? 0 : target.amount - have;
    // Round up to a step a person can act on: 0.01 g (10 mg) or ₹1 (100 paise).
    final step = unit == MeasureUnit.grams ? 10 : 100;
    final chunk = months * step; // integer ceiling: no doubles in money maths
    final perMonth = !ahead ? null : (left + chunk - 1) ~/ chunk * step;
    return TargetProgress(category: target.category, unit: unit, target: target.amount, have: have, perMonth: perMonth);
  }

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
