import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../controllers/app_controller.dart';
import '../controllers/nav_controller.dart';
import '../controllers/view_models.dart';
import '../core/theme.dart';
import '../models/insights.dart';
import 'insight_tabs.dart';
import 'widgets/common.dart';
import 'widgets/mindset_metric_card.dart';
import 'widgets/month_bar.dart';
import 'widgets/mindset_score_card.dart';

/// Insights tab: "Overview" (charts), "Mindset" (14 checks) and "Notes" (rule-based
/// notes on the viewed month, most urgent first). Month arrows at the top.
class InsightsView extends StatefulWidget {
  const InsightsView({super.key});

  /// Selected inner tab (0 Overview, 1 Mindset, 2 Notes). Other screens set it to deep-link.
  static final section = ValueNotifier<int>(0);
  static const sections = ['Overview', 'Mindset', 'Notes'];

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
          child: TabBarView(controller: _tabs, children: const [OverviewTab(), MindsetTab(), _NotesTab()]),
        ),
      ],
    ),
  );
}

class _NotesTab extends StatelessWidget {
  const _NotesTab();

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

  static void _seeAllChecks() => InsightsView.section.value = 1;

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppController>();
    final payday = Align(
      alignment: Alignment.centerLeft,
      child: Tooltip(
        message: 'Used to check if you invest before spending',
        child: ActionChip(
          avatar: Icon(Icons.event_outlined, size: 16, color: AppColors.textSoft),
          label: Text('Payday: ${app.payday}'),
          onPressed: () => _pickPayday(context, app),
        ),
      ),
    );
    return ScreenList(
      onRefresh: app.load,
      children: app.insights.isEmpty
          ? [payday, const EmptyNote('Add a few days of entries to see insights.')]
          : [
              payday,
              MindsetScoreCard(score: app.mindset.score, compact: true, onMore: _seeAllChecks),
              AppCard(
                highlight: true,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const CardTitle('Your month in one line'),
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
              Center(
                child: TextButton.icon(
                  onPressed: _seeAllChecks,
                  icon: const Icon(Icons.insights_outlined, size: 18),
                  label: const Text('See all 14 checks'),
                ),
              ),
            ],
    );
  }
}
