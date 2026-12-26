import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/theme.dart';
import '../../models/categories.dart';
import '../../models/goals.dart';
import 'common.dart';

/// Bar colour of a target: amber for weight (gold, silver), invest blue for money.
Color unitColor(MeasureUnit u) => u == MeasureUnit.grams ? AppColors.warn : AppColors.invest;

/// "7 months left", "Date passed · still counting", "Done".
String goalWhen(GoalProgress p) => switch (p.status) {
      GoalStatus.done => 'Done',
      GoalStatus.missed => 'Date passed · later investments still count',
      GoalStatus.active => p.daysLeft < 31
          ? (p.daysLeft == 0 ? 'Last day' : p.daysLeft == 1 ? '1 day left' : '${p.daysLeft} days left')
          : (p.monthsLeft == 1 ? '1 month left' : '${p.monthsLeft} months left'),
    };

/// One target: name · have / target · bar · "44% · 0.65 g a month".
class GoalTargetRow extends StatelessWidget {
  final TargetProgress t;
  final bool showPace;
  const GoalTargetRow(this.t, {super.key, this.showPace = true});

  @override
  Widget build(BuildContext context) {
    final pace = t.reached
        ? 'Reached'
        : t.perMonth == null
            ? '${t.unit.format(t.remaining)} to go'
            : '${t.unit.format(t.perMonth!)} a month';
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
        Expanded(child: Text(t.category, style: AppText.rowLabel, overflow: TextOverflow.ellipsis)),
        const SizedBox(width: AppSpace.sm),
        Text.rich(
          TextSpan(children: [
            TextSpan(text: t.unit.format(t.have), style: const TextStyle(fontWeight: FontWeight.w600)),
            TextSpan(text: ' of ${t.unit.format(t.target)}', style: TextStyle(color: AppColors.muted)),
          ]),
          style: AppText.num,
        ),
      ]),
      const SizedBox(height: 6),
      ThinBar(ratio: t.fraction, color: t.reached ? AppColors.income : unitColor(t.unit)),
      if (showPace) ...[
        const SizedBox(height: 5),
        Text('${pct(t.fraction)} · $pace', style: AppText.label),
      ],
    ]);
  }
}

/// A goal with all its targets. Used on the Goals list and the Home board.
class GoalCard extends StatelessWidget {
  final GoalProgress p;
  final VoidCallback? onTap;

  /// Shown at the bottom right (the Goals list puts the Show on Home switch here).
  final Widget? trailing;
  final bool highlight;
  const GoalCard(this.p, {super.key, this.onTap, this.trailing, this.highlight = false});

  @override
  Widget build(BuildContext context) {
    final g = p.goal;
    return AppCard(
      onTap: onTap,
      highlight: highlight,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(g.name, style: AppText.cardTitle),
              const SizedBox(height: 2),
              Text('${dayShort.format(fromDayKey(g.startDay))} → ${dayShortYear.format(fromDayKey(g.targetDay))}',
                  style: AppText.label),
            ]),
          ),
          if (p.status != GoalStatus.active) ...[
            const SizedBox(width: AppSpace.sm),
            Tag(p.status == GoalStatus.done ? 'Done' : 'Date passed',
                color: p.status == GoalStatus.done ? AppColors.income : AppColors.warn),
          ],
        ]),
        const SizedBox(height: AppSpace.md),
        Gap(gap: AppSpace.md, [for (final t in p.targets) GoalTargetRow(t)]),
        const SizedBox(height: AppSpace.md),
        Divider(height: 1, color: AppColors.hairline),
        const SizedBox(height: AppSpace.sm),
        Row(children: [
          Expanded(child: Text(goalWhen(p), style: AppText.small)),
          ?trailing,
        ]),
      ]),
    );
  }
}
