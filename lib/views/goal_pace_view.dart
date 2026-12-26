import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../controllers/app_controller.dart';
import '../controllers/view_models.dart';
import '../core/format.dart';
import '../core/theme.dart';
import '../models/categories.dart';
import '../models/goals.dart';
import 'goals_view.dart';
import 'widgets/common.dart';
import 'widgets/goal_card.dart';

void openGoalPace(BuildContext context) =>
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const GoalPaceView()));

/// Spec Part 4c G1: are goals on track, when will they likely finish, and what closes the gap.
class GoalPaceView extends StatelessWidget {
  const GoalPaceView({super.key});

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppController>();
    final plan = app.goalPlan;
    final active = [for (final p in app.goalProgress) if (p.status != GoalStatus.done) p]
      ..sort((a, b) => b.behindShare.compareTo(a.behindShare));
    final done = [for (final p in app.goalProgress) if (p.status == GoalStatus.done) p];
    return Scaffold(
      appBar: AppBar(toolbarHeight: 64, title: const Text('Goal pace')),
      body: ScreenList(onRefresh: app.load, children: [
        if (app.goalProgress.isEmpty)
          AppCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const EmptyNote('No goals yet.'),
              TextButton(onPressed: () => openGoals(context), child: const Text('Set a goal')),
            ]),
          )
        else
          _PlanCard(plan: plan),
        for (final p in [...active, ...done]) _PaceCard(p: p),
        if (app.goalProgress.isNotEmpty)
          Text(
            'The black tick is where a straight line from start to target date says you should be today. '
            'Grams count what you bought; there is no gold price yet.',
            style: AppText.label,
          ),
      ]),
    );
  }
}

class _PlanCard extends StatelessWidget {
  final GoalPlan plan;
  const _PlanCard({required this.plan});

  @override
  Widget build(BuildContext context) {
    final p = plan;
    final grams = p.gramsPerMonth > 0 ? ' + ${MeasureUnit.grams.format(p.gramsPerMonth)}' : '';
    Widget row(String l, String v) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(children: [
            Expanded(child: Text(l, style: AppText.body)),
            Text(v, style: AppText.num.copyWith(fontWeight: FontWeight.w600)),
          ]),
        );
    return AppCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(
          p.shortBy > 0 ? 'Your goals need ${inr(p.shortBy)} a month more than you link now' : 'What you link covers your goals',
          style: AppText.cardTitle.copyWith(height: 1.35),
        ),
        const SizedBox(height: AppSpace.sm),
        row('Goals need each month', '${inr(p.rupeesPerMonth)}$grams'),
        row('You linked (last 3 months)', '${inr(p.linkedPerMonth)} a month'),
        row('Not linked to any goal', '${inr(p.unlinkedPerMonth)} a month'),
        if (p.shortBy > 0 && p.unlinkedPerMonth >= p.shortBy) ...[
          const SizedBox(height: AppSpace.sm),
          Text(
            'You already invest ${inr(p.investsPerMonth)} a month. Linking ${inr(p.shortBy)} more of it to your goals '
            'closes the gap without new money.',
            style: AppText.body,
          ),
        ],
      ]),
    );
  }
}

class _PaceCard extends StatelessWidget {
  final GoalProgress p;
  const _PaceCard({required this.p});

  @override
  Widget build(BuildContext context) {
    final g = p.goal;
    final (tag, tagColor) = switch (p.status) {
      GoalStatus.done => ('Done', AppColors.income),
      GoalStatus.missed => ('Date passed', AppColors.warn),
      GoalStatus.active => p.behind ? ('Behind', AppColors.warn) : ('On track', AppColors.income),
    };
    return AppCard(
      onTap: () => openGoalEditor(context, goal: g),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(g.name, style: AppText.cardTitle),
              const SizedBox(height: 2),
              Text('${dayShort.format(fromDayKey(g.startDay))} → ${dayShortYear.format(fromDayKey(g.targetDay))} · ${goalWhen(p)}',
                  style: AppText.label),
            ]),
          ),
          const SizedBox(width: AppSpace.sm),
          Tag(tag, color: tagColor),
        ]),
        const SizedBox(height: AppSpace.md),
        Gap(gap: AppSpace.lg, [for (final t in p.targets) _TargetPace(t: t, active: p.status == GoalStatus.active)]),
      ]),
    );
  }
}

class _TargetPace extends StatelessWidget {
  final TargetProgress t;
  final bool active;
  const _TargetPace({required this.t, required this.active});

  @override
  Widget build(BuildContext context) {
    final u = t.unit;
    final paceText = t.reached
        ? 'Reached'
        : t.pace >= 0
            ? '${u.format(t.pace)} ahead of pace'
            : '${u.format(-t.pace)} behind pace';
    final paceColor = t.reached || t.pace >= 0 ? AppColors.income : AppColors.warn;
    String m(DateTime d) => monthYear.format(d);
    final range = t.earliest != null && t.latest != null
        ? ' (${m(t.earliest!)} – ${m(t.latest!)})'
        : t.earliest != null
            ? ' (${m(t.earliest!)} at the earliest)'
            : '';
    final detail = t.reached
        ? null
        : [
            if (active && t.perMonth != null) 'Needs ${u.format(t.perMonth!)} a month to finish on time.',
            if (t.likely != null) 'At your pace it finishes around ${m(t.likely!)}$range.',
          ].join(' ');
    return Semantics(
      label: '${t.category}: ${u.format(t.have)} of ${u.format(t.target)}, $paceText',
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(child: Text(t.category, style: AppText.rowLabel)),
          Text.rich(
            TextSpan(children: [
              TextSpan(text: u.format(t.have), style: const TextStyle(fontWeight: FontWeight.w600)),
              TextSpan(text: ' of ${u.format(t.target)}', style: TextStyle(color: AppColors.muted)),
            ]),
            style: AppText.num,
          ),
        ]),
        const SizedBox(height: 6),
        LayoutBuilder(builder: (context, box) {
          final x = box.maxWidth * t.expectedFraction;
          return SizedBox(
            height: 16,
            child: Stack(clipBehavior: Clip.none, alignment: Alignment.centerLeft, children: [
              ThinBar(ratio: t.fraction, color: t.reached ? AppColors.income : unitColor(u), height: 8),
              if (active && !t.reached)
                Positioned(left: (x - 1).clamp(0, box.maxWidth - 2), top: 0, bottom: 0, child: Container(width: 2, color: AppColors.text)),
            ]),
          );
        }),
        const SizedBox(height: 4),
        Text(paceText, style: AppText.small.copyWith(color: paceColor, fontWeight: FontWeight.w600)),
        if (detail != null && detail.isNotEmpty) ...[
          const SizedBox(height: 2),
          Text(detail, style: AppText.label.copyWith(height: 1.4)),
        ],
      ]),
    );
  }
}
