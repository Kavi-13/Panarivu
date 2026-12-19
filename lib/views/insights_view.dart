import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../controllers/app_controller.dart';
import '../controllers/nav_controller.dart';
import '../controllers/view_models.dart';
import '../core/format.dart';
import '../core/theme.dart';
import '../models/insights.dart';
import 'insight_tabs.dart';
import 'widgets/common.dart';
import 'widgets/mindset_metric_card.dart';
import 'widgets/month_bar.dart';
import 'widgets/mindset_score_card.dart';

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

  static String _countLabel(InsightLevel l, int n) => switch (l) {
    InsightLevel.risk => n == 1 ? '1 risk' : '$n risks',
    InsightLevel.watch => '$n to watch',
    InsightLevel.tip => n == 1 ? '1 tip' : '$n tips',
    InsightLevel.win => n == 1 ? '1 win' : '$n wins',
  };

  Future<void> _pickPayday(BuildContext context, AppController app) async {
    final d = await showPaydayPicker(context, app.payday);
    if (d != null) await app.setPayday(d);
  }

  static void _seeAllChecks() => InsightsView.section.value = 2;

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppController>();
    final s = app.summary;
    return ScreenList(
      onRefresh: app.load,
      children: [
        const _IncomeSplitCard(),
        CategoryCard(total: s.spent, shares: app.spendShares),
        if (app.insights.isEmpty)
          const EmptyNote('Add a few days of entries to see what to act on.')
        else ...[
          AppCard(
            highlight: true,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                CardTitle('${app.insights.length} things for ${app.monthName}'),
                const SizedBox(height: AppSpace.sm),
                Text(app.monthInOneLine, style: AppText.body),
                const SizedBox(height: AppSpace.md),
                Wrap(
                  spacing: AppSpace.sm,
                  runSpacing: AppSpace.sm,
                  children: [for (final e in app.insightCounts.entries) Tag(_countLabel(e.key, e.value), color: e.key.color)],
                ),
              ],
            ),
          ),
          for (final i in app.insights)
            AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Align(alignment: Alignment.centerLeft, child: i.level.tag),
                  const SizedBox(height: AppSpace.sm),
                  Text(i.title, style: AppText.cardTitle),
                  const SizedBox(height: AppSpace.xs),
                  Text(i.body, style: AppText.body),
                  if (i.why.isNotEmpty || i.actionLabel.isNotEmpty) ...[
                    const SizedBox(height: AppSpace.md),
                    WhyExpander(
                      i.why,
                      action: i.actionLabel.isEmpty
                          ? null
                          : OutlinedButton(
                              style: OutlinedButton.styleFrom(minimumSize: const Size(44, 44)),
                              onPressed: () => context.read<NavController>().handle(i.action),
                              child: Text(i.actionLabel),
                            ),
                    ),
                  ],
                ],
              ),
            ),
        ],
        MindsetScoreCard(score: app.mindset.score, compact: true, onMore: _seeAllChecks),
        Wrap(
          spacing: AppSpace.sm,
          runSpacing: AppSpace.sm,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            TextButton.icon(
              onPressed: _seeAllChecks,
              icon: const Icon(Icons.insights_outlined, size: 18),
              label: const Text('See all 14 checks'),
            ),
            Tooltip(
              message: 'Used to check if you invest before spending',
              child: ActionChip(
                avatar: Icon(Icons.event_outlined, size: 16, color: AppColors.textSoft),
                label: Text('Payday: ${app.payday}'),
                onPressed: () => _pickPayday(context, app),
              ),
            ),
          ],
        ),
      ],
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
                style: AppText.body.copyWith(color: AppColors.expense))
          else if (s.isCurrentMonth && s.income > 0)
            Text(
              s.left > 0
                  ? '${inr(s.left)} cash left for ${s.daysLeft} ${s.daysLeft == 1 ? 'day' : 'days'}, '
                      'about ${inr(app.leftPerDay)} a day. Investments are separate.'
                  : 'No cash left from this month\'s income. Investments are separate.',
              style: AppText.small,
            ),
        ]),
      ]),
    );
  }
}
