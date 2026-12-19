import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../controllers/app_controller.dart';
import '../controllers/view_models.dart';
import '../core/format.dart';
import '../core/theme.dart';
import 'insight_detail_view.dart';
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
        TabBar(
          controller: _tabs,
          labelColor: AppColors.text,
          unselectedLabelColor: AppColors.muted,
          indicatorColor: AppColors.accent,
          dividerColor: AppColors.hairline,
          labelStyle: AppText.rowLabel.copyWith(fontWeight: FontWeight.w600),
          unselectedLabelStyle: AppText.rowLabel,
          tabs: [for (final t in InsightsView.sections) Tab(text: t)],
        ),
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
        CategoryCard(total: s.spent, shares: app.spendShares, maxRows: 5),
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
        CardTitle(s.income > 0 ? 'Where your ${inr(s.income)} went' : 'Income vs expense',
            trailing: Text(app.monthName, style: AppText.small)),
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
