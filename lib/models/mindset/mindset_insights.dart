import '../../core/format.dart';
import '../insights.dart';
import 'score.dart';

/// Turns a [MindsetReport] into feed [Insight]s and merges them with the plain
/// [InsightEngine] rules (spec Part 4: ordering and de-duplication).
class MindsetInsights {
  MindsetInsights._();

  /// At most this many insights at a time (spec Part 4.2).
  static const maxFeed = 5;

  /// Order inside one level. Risks follow "invert": runway, debt, savings first.
  static final _priority = <String>[
    // Liquidity first, then overspending (spec Part 4b ordering).
    InsightIds.cashLeft,
    InsightIds.spendPace,
    InsightIds.spendShare,
    MindsetMetric.runway.id,
    MindsetMetric.debtPressure.id,
    MindsetMetric.savingsRate.id,
    InsightIds.overspent,
    MindsetMetric.incomeConcentration.id,
    MindsetMetric.lifestyleCreep.id,
    MindsetMetric.wantsDrift.id,
    MindsetMetric.impulseDays.id,
    InsightIds.budgetsFull,
    MindsetMetric.consciousSplit.id,
    MindsetMetric.payYourselfFirst.id,
    MindsetMetric.compounding.id,
    MindsetMetric.barbell.id,
    MindsetMetric.roomForError.id,
    MindsetMetric.enough.id,
    InsightIds.receivablesSummary,
    InsightIds.receivable,
    InsightIds.weekday,
    InsightIds.incomeConcentration,
    InsightIds.missedDays,
    InsightIds.investGoalPending,
    InsightIds.investGoalMet,
    InsightIds.keptTarget,
    InsightIds.noSpend,
  ];

  static int _rank(String id) {
    final i = _priority.indexOf(id);
    return i < 0 ? _priority.length : i;
  }

  /// One metric result as a feed card (null when it has nothing to say).
  static Insight? toInsight(MetricResult r) {
    if (!r.hasMessage) return null;
    final (label, action) = switch (r) {
      RunwayResult() || PayYourselfFirstResult() || CompoundingResult() || BarbellResult() =>
        ('See investments', InsightAction.invest),
      DebtPressureResult(:final foir) when (foir ?? 0) >= 0.40 => ('See budgets', InsightAction.budgets),
      DebtPressureResult(:final payTotal, :final recTotal) when payTotal > 0 || recTotal > 0 =>
        ('See people', InsightAction.people),
      LifestyleCreepResult() || WantsDriftResult() || ImpulseResult() || ConsciousSplitResult() =>
        ('See budgets', InsightAction.budgets),
      _ => ('', InsightAction.none),
    };
    return Insight(r.level!, r.title, r.body,
        id: r.metric.id, why: r.why.line, actionLabel: label, action: action);
  }

  /// The Insights feed: mindset metrics merged with the plain rules, risks first,
  /// overlaps removed, at most [max] items and one per algorithm.
  static List<Insight> feed({required MindsetReport report, required List<Insight> legacy, int max = maxFeed}) {
    final r = report;
    final skip = <MindsetMetric>{MindsetMetric.wealthScore}; // the score is a card of its own
    // A4 and A6 share the raise maths: show only one.
    if (r.lifestyleCreep.hasMessage) skip.add(MindsetMetric.enough);
    // A3 subsumes A2 at the same level: keep A2's concrete months; A3 lives in the score card.
    if (r.runway.hasMessage && r.roomForError.level == r.runway.level) skip.add(MindsetMetric.roomForError);

    final out = <Insight>[
      for (final m in r.all)
        if (!skip.contains(m.metric)) ?toInsight(m),
    ];

    // Plain rules the mindset metrics replace or overlap with.
    final drop = <String>{
      if (r.incomeConcentration.available) InsightIds.incomeConcentration, // A8 replaces it
      if (r.savingsRate.available) ...[InsightIds.overspent, InsightIds.keptTarget], // A1 covers it
      if (r.payYourselfFirst.level == InsightLevel.win) InsightIds.investGoalMet, // A9's streak says it
      if (r.impulseDays.hasMessage) InsightIds.weekday, // both are about spiky days
    };
    final receivables = legacy.where((i) => i.id == InsightIds.receivable).toList();
    out.addAll(legacy.where((i) => !drop.contains(i.id) && !(receivables.length > 3 && i.id == InsightIds.receivable)));
    if (receivables.length > 3) {
      // A10's totals line replaces the per-person lines once more than 3 people qualify.
      final open = r.debtPressure.recTotal;
      out.add(Insight(
        InsightLevel.watch,
        '${receivables.length} people owe you for over 30 days',
        '${open > 0 ? '${inr(open)} is still open with friends. ' : ''}'
            'Small, old loans are the ones that get forgotten.',
        actionLabel: 'See people',
        action: InsightAction.people,
        id: InsightIds.receivablesSummary,
        why: MindsetMetric.debtPressure.principle.line,
      ));
    }

    out.sort((a, b) {
      final l = a.level.index.compareTo(b.level.index);
      return l != 0 ? l : _rank(a.id).compareTo(_rank(b.id));
    });
    return out.length <= max ? out : out.sublist(0, max);
  }
}
