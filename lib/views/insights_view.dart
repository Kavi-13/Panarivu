import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../controllers/app_controller.dart';
import '../controllers/view_models.dart';
import '../core/format.dart';
import '../core/theme.dart';
import '../controllers/nav_controller.dart';
import 'goal_pace_view.dart';
import 'insight_detail_view.dart';
import 'reconcile_view.dart';
import 'insight_tabs.dart';
import 'widgets/common.dart';
import 'widgets/month_bar.dart';

/// Insights tab: "This month" (where the income went, where the money went, the 5 most
/// useful points), "Trends" (1 / 3 / 6 month charts) and "Mindset" (14 checks).
class InsightsView extends StatefulWidget {
  const InsightsView({super.key});

  /// Selected inner tab (0 This month, 1 Trends, 2 Mindset). Other screens set it to deep-link.
  static final section = ValueNotifier<int>(0);
  static const sections = ['This month', 'Trends', 'Mindset'];

  @override
  State<InsightsView> createState() => _InsightsViewState();
}

class _InsightsViewState extends State<InsightsView> with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(
    length: InsightsView.sections.length,
    vsync: this,
    initialIndex: InsightsView.section.value.clamp(0, InsightsView.sections.length - 1),
  );

  @override
  void initState() {
    super.initState();
    InsightsView.section.addListener(_fromOutside);
    _tabs.addListener(() => InsightsView.section.value = _tabs.index);
  }

  void _fromOutside() {
    final i = InsightsView.section.value.clamp(0, InsightsView.sections.length - 1);
    if (_tabs.index != i) _tabs.animateTo(i);
  }

  @override
  void dispose() {
    InsightsView.section.removeListener(_fromOutside);
    _tabs.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: const MonthAppBar(prefix: 'Insights ·'),
    body: Column(
      children: [
        AppTabBar(controller: _tabs, tabs: [for (final t in InsightsView.sections) Tab(text: t)]),
        Expanded(
          child: TabBarView(controller: _tabs, children: const [_ThisMonthTab(), OverviewTab(), MindsetTab()]),
        ),
      ],
    ),
  );
}

class _ThisMonthTab extends StatelessWidget {
  const _ThisMonthTab();

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppController>();
    final s = app.summary;
    final n = app.insights.length;
    return ScreenList(
      onRefresh: app.load,
      children: [
        const _Headline(),
        const _IncomeSplitCard(),
        if (s.untaggedSpent > 0) const _UntaggedStrip(),
        if (app.whatMovedTitle != null) const _WhatMovedCard(),
        CategoryCard(
          title: app.categoryTitle(app.monthCategories, months: 1),
          total: s.spent,
          rows: app.monthCategories,
          maxRows: 5,
        ),
        if (app.goalsHeadline != null) const _GoalsPaceCard(),
        AppCard(
          padding: EdgeInsets.zero,
          child: ListTile(
            minTileHeight: 56,
            title: Text(n > 0 ? 'More ($n)' : 'More', style: AppText.cardTitle),
            subtitle: Text(
              n > 0
                  ? '${[for (final e in app.insightCounts.entries) InsightDetailView.countLabel(e.key, e.value)].join(' · ')} · score'
                  : 'Score and 14 checks',
              style: AppText.small,
            ),
            trailing: Icon(Icons.chevron_right, color: AppColors.muted),
            onTap: () => openInsightDetail(context),
          ),
        ),
      ],
    );
  }
}

/// Spec M7: one sentence on what can be spent each day, coloured by cash left only.
class _Headline extends StatelessWidget {
  const _Headline();

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppController>();
    final h = app.headline;
    final color = h.tone?.color;
    final sub = app.headlineSubline;
    return AppCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(app.summary.isCurrentMonth ? 'Today' : app.monthName, style: AppText.small.copyWith(color: color)),
        const SizedBox(height: AppSpace.xs),
        Text(app.headlineText, style: AppText.cardTitle.copyWith(fontSize: 20, height: 1.3, color: color)),
        if (sub != null) ...[
          const SizedBox(height: AppSpace.xs),
          Text(sub, style: AppText.body.copyWith(color: AppColors.textSoft)),
        ],
      ]),
    );
  }
}

/// "Where your ₹X income went": one bar split into spent, invested and cash left (spec M3).
class _IncomeSplitCard extends StatelessWidget {
  const _IncomeSplitCard();

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppController>();
    final s = app.summary;
    final split = app.incomeSplit;
    if (s.income <= 0 && split.base <= 0) {
      return const AppCard(child: EmptyNote('Add income and spending to see where the month went.'));
    }
    Color colorOf(String label) => switch (label) {
      'Spent' => AppColors.expense,
      'Invested' => AppColors.invest,
      _ => app.leftLevel?.color ?? AppColors.income,
    };
    final parts = [for (final p in split.parts) if (p.amount > 0) p];
    return AppCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        CardTitle(app.incomeSplitTitle, trailing: Text(app.monthName, style: AppText.small)),
        const SizedBox(height: AppSpace.md),
        ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: SizedBox(
            height: 14,
            child: Row(children: [
              for (final p in parts)
                Expanded(
                  flex: (p.share * 1000).round().clamp(1, 1000),
                  child: Container(color: colorOf(p.label)),
                ),
            ]),
          ),
        ),
        const SizedBox(height: AppSpace.md),
        Gap(gap: AppSpace.sm, [
          for (final p in split.parts)
            Row(children: [
              Container(width: 10, height: 10, decoration: BoxDecoration(color: colorOf(p.label), shape: BoxShape.circle)),
              const SizedBox(width: AppSpace.sm),
              Expanded(child: Text(p.label, style: AppText.rowLabel)),
              Text(inr(p.amount), style: AppText.num),
              SizedBox(
                width: 56,
                child: Text(pctFine(p.share), textAlign: TextAlign.right, style: AppText.num.copyWith(color: AppColors.muted)),
              ),
            ]),
          if (split.overBy > 0)
            Text('Spending and investing are ${inr(split.overBy)} more than income this month.',
                style: AppText.body.copyWith(color: AppColors.expense)),
        ]),
      ]),
    );
  }
}

/// Spec Part 4c P0: spend that is counted but not tagged yet (bank-mail Unknown, pending UPI).
class _UntaggedStrip extends StatelessWidget {
  const _UntaggedStrip();

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppController>();
    final s = app.summary;
    final parts = [
      if (s.unknownSpent > 0) '${inr(s.unknownSpent)} from bank mails (Unknown)',
      if (s.pendingSpent > 0) '${inr(s.pendingSpent)} UPI not confirmed',
    ];
    return AppCard(
      highlight: true,
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(Icons.error_outline, color: AppColors.warn, size: 20),
        const SizedBox(width: AppSpace.md),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${inr(s.untaggedSpent)} of spend is not tagged yet', style: AppText.rowLabel),
            const SizedBox(height: 2),
            Text('${parts.join(' and ')}. Counted as spent until you tag them.', style: AppText.small),
          ]),
        ),
        TextButton(
          onPressed: () => s.unknownSpent > 0 ? openReconcile(context) : context.read<NavController>().go(AppTab.home),
          child: const Text('Tag now'),
        ),
      ]),
    );
  }
}

/// Spec Part 4c C2: spending above usual and the categories behind it.
class _WhatMovedCard extends StatelessWidget {
  const _WhatMovedCard();

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppController>();
    final moved = app.compare!.moved;
    return AppCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('WHAT MOVED', style: AppText.tag.copyWith(color: AppColors.warn, fontSize: 11, letterSpacing: 0.6)),
        const SizedBox(height: AppSpace.xs),
        Text(app.whatMovedTitle!, style: AppText.cardTitle.copyWith(height: 1.35)),
        const SizedBox(height: AppSpace.xs),
        Text(app.whatMovedBody, style: AppText.small),
        if (moved.isNotEmpty) ...[
          const SizedBox(height: AppSpace.sm),
          for (final m in moved)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(children: [
                Expanded(child: Text(m.name, style: AppText.num, overflow: TextOverflow.ellipsis)),
                Text('+${inr(m.increase)}', style: AppText.num),
                SizedBox(
                  width: 96,
                  child: Text('${pct(m.share)} of rise', textAlign: TextAlign.right, style: AppText.num.copyWith(color: AppColors.muted)),
                ),
              ]),
            ),
        ],
      ]),
    );
  }
}

/// Spec Part 4c G1: one line on goal pace, opening the Goal pace page.
class _GoalsPaceCard extends StatelessWidget {
  const _GoalsPaceCard();

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppController>();
    return AppCard(
      highlight: true,
      onTap: () => openGoalPace(context),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Text('GOALS', style: AppText.tag.copyWith(color: AppColors.invest, fontSize: 11, letterSpacing: 0.6))),
          Icon(Icons.chevron_right, color: AppColors.muted, size: 20),
        ]),
        const SizedBox(height: AppSpace.xs),
        Text(app.goalsHeadline!, style: AppText.cardTitle.copyWith(height: 1.35)),
        const SizedBox(height: AppSpace.xs),
        Text(app.goalsNeedLine, style: AppText.small),
      ]),
    );
  }
}
