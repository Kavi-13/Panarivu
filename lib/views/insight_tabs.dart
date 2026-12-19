import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../controllers/app_controller.dart';
import '../controllers/view_models.dart';
import '../core/format.dart';
import '../core/theme.dart';
import '../models/month_summary.dart';
import 'widgets/bar_chart.dart';
import 'widgets/common.dart';
import 'widgets/data_table_sheet.dart';
import 'widgets/mindset_metric_card.dart';
import 'widgets/mindset_score_card.dart';

/// Insights → "Trends": KPIs and charts for the viewed month and the 3 / 6 months
/// ending at it.
class OverviewTab extends StatefulWidget {
  const OverviewTab({super.key});
  @override
  State<OverviewTab> createState() => _OverviewTabState();
}

class _OverviewTabState extends State<OverviewTab> with AutomaticKeepAliveClientMixin {
  static const _periods = [(1, 'Month'), (3, '3 months'), (6, '6 months')];
  int _months = 1;

  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final app = context.watch<AppController>();
    final s = app.summary;
    final p = app.periodTotals(_months);
    final kept = p.keptRatio;
    return ScreenList(
      onRefresh: app.load,
      children: [
        const SizedBox(height: AppSpace.xs),
        Wrap(spacing: AppSpace.sm, children: [
          for (final (n, label) in _periods)
            ChoiceChip(
              label: Text(label),
              selected: _months == n,
              onSelected: (_) => setState(() => _months = n),
            ),
        ]),
        PairRow(
          StatTile(label: 'Real income', value: inr(p.income), caption: _months == 1 ? null : 'Last $_months months'),
          StatTile(
            label: 'Real expenses',
            value: inr(p.spent),
            caption: _months == 1 ? '${inr(s.averagePerLoggedDay)}/day average' : '${inr(p.spentPerMonth)}/month average',
          ),
        ),
        PairRow(
          StatTile(
            label: 'Net cash flow',
            value: inr(p.net, signed: true),
            valueColor: p.net < 0 ? AppColors.expense : null,
            caption: 'Before investing',
          ),
          StatTile(
            label: 'Savings rate',
            value: kept == null ? '—' : pct(kept),
            valueColor: kept != null && kept < 0 ? AppColors.expense : null,
            caption: 'Goal 20%+',
          ),
        ),
        _TrendCard(trend: app.trend, summary: s),
        CategoryCard(total: s.spent, shares: app.spendShares),
        _DailyCard(summary: s),
      ],
    );
  }

}

/// Insights → "Mindset": the 14 money-mindset checks with a filter.
class MindsetTab extends StatefulWidget {
  const MindsetTab({super.key});
  @override
  State<MindsetTab> createState() => _MindsetTabState();
}

class _MindsetTabState extends State<MindsetTab> with AutomaticKeepAliveClientMixin {
  MindsetFilter _filter = MindsetFilter.all;

  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final app = context.watch<AppController>();
    final checks = [for (final r in app.mindsetChecks) if (_filter.matches(r)) r];
    return ScreenList(
      onRefresh: app.load,
      children: [
        const SizedBox(height: AppSpace.xs),
        Text(
          '14 checks based on Housel, Naval, Buffett & Munger, Bogle, Taleb and behavioural finance. '
          'Calculated on your phone from your own entries.',
          style: AppText.small,
        ),
        MindsetScoreCard(score: app.mindset.score),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          clipBehavior: Clip.none,
          child: Row(children: [
            for (final f in MindsetFilter.values) ...[
              if (f.index > 0) const SizedBox(width: AppSpace.sm),
              ChoiceChip(
                label: Text(f.label),
                selected: _filter == f,
                onSelected: (_) => setState(() => _filter = f),
              ),
            ],
          ]),
        ),
        if (checks.isEmpty)
          const EmptyNote('No checks match this filter.')
        else
          for (final r in checks) MindsetMetricCard(key: ValueKey(r.metric), result: r),
        Text('Tap a check to see why it says this, how it is worked out and your numbers.',
            style: AppText.label, textAlign: TextAlign.center),
      ],
    );
  }
}

class _TrendCard extends StatelessWidget {
  final List<MonthTotal> trend;
  final MonthSummary summary;
  const _TrendCard({required this.trend, required this.summary});

  @override
  Widget build(BuildContext context) {
    String tip(MonthTotal t) => '${monthShort.format(t.month)}: income ${inr(t.income)} · spent ${inr(t.spent)}';
    return AppCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const CardTitle('Income vs expense, 6 months'),
        const SizedBox(height: AppSpace.sm),
        Legend([('Income', AppColors.chartIncome), ('Expense', AppColors.chartExpense)]),
        const SizedBox(height: AppSpace.md),
        BarChart(
          colors: [AppColors.chartIncome, AppColors.chartExpense],
          groups: [for (final t in trend) BarGroup(monthShort.format(t.month), [t.income, t.spent], tooltip: tip(t))],
        ),
        if (summary.isCurrentMonth) ...[
          const SizedBox(height: AppSpace.sm),
          Text(
            '${monthShort.format(summary.month)} is to date (${summary.today.day} ${summary.today.day == 1 ? 'day' : 'days'})',
            style: AppText.label,
          ),
        ],
        ViewAsTable(
          title: 'Income vs expense, 6 months',
          columns: const ['Month', 'Income', 'Spent'],
          rows: [for (final t in trend) [monthTitle.format(t.month), inr(t.income), inr(t.spent)]],
        ),
      ]),
    );
  }
}

/// "Where the money went": spend by category with bars. Insights → This month and Trends.
class CategoryCard extends StatefulWidget {
  final int total;
  final List<SpendShare> shares;

  /// Show only this many rows, with "Show all N" (This month); null shows all (Trends).
  final int? maxRows;
  const CategoryCard({super.key, required this.total, required this.shares, this.maxRows});

  @override
  State<CategoryCard> createState() => _CategoryCardState();
}

class _CategoryCardState extends State<CategoryCard> {
  bool _all = false;

  @override
  Widget build(BuildContext context) {
    final total = widget.total;
    final max = widget.maxRows;
    final cut = !_all && max != null && widget.shares.length > max;
    final cats = cut ? widget.shares.take(max).toList() : widget.shares;
    return AppCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        CardTitle('Where the money went', trailing: Text(inr(total), style: AppText.small)),
        const SizedBox(height: AppSpace.md),
        if (cats.isEmpty)
          const EmptyNote('No spending logged this month.')
        else
          Gap(gap: AppSpace.sm, [
            for (final e in cats)
              Semantics(
                label: '${e.name}: ${inr(e.amount)}, ${pct(e.share)}',
                excludeSemantics: true,
                child: Row(children: [
                  SizedBox(width: 112, child: Text(e.name, style: AppText.num, overflow: TextOverflow.ellipsis)),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: FractionallySizedBox(
                        widthFactor: e.ofTop.clamp(0.02, 1).toDouble(),
                        child: Container(
                          height: 10,
                          decoration: BoxDecoration(
                            color: AppColors.chartExpense,
                            borderRadius: BorderRadius.horizontal(right: Radius.circular(4)),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Text.rich(
                    TextSpan(children: [
                      TextSpan(text: inr(e.amount)),
                      TextSpan(text: ' ${pct(e.share)}', style: AppText.num.copyWith(color: AppColors.muted)),
                    ]),
                    style: AppText.num,
                  ),
                ]),
              ),
            if (cut)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  onPressed: () => setState(() => _all = true),
                  child: Text('Show all ${widget.shares.length}'),
                ),
              ),
          ]),
      ]),
    );
  }
}

class _DailyCard extends StatelessWidget {
  final MonthSummary summary;
  const _DailyCard({required this.summary});

  static const _labelDays = {1, 8, 15, 22, 29};

  @override
  Widget build(BuildContext context) {
    final s = summary;
    final mon = monthShort.format(s.month);
    final pace = s.pacePerDay;
    String status(DayState d) => switch (d) {
          DayState.missed => 'Missed',
          DayState.noSpend => 'No spend',
          DayState.logged => 'Logged',
          DayState.future => '—',
        };
    final days = [for (var d = 1; d <= s.daysInThisMonth; d++) d];
    return AppCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const CardTitle('Daily spend vs budget pace'),
        const SizedBox(height: AppSpace.sm),
        Legend([
          ('Spent', AppColors.chartExpense),
          if (pace > 0) ('Pace ${inr(pace)}/day', AppColors.textSoft),
          ('Missed', AppColors.expense),
        ]),
        const SizedBox(height: AppSpace.md),
        BarChart(
          barWidth: 0,
          colors: [AppColors.chartExpense],
          referenceValue: pace > 0 ? pace : null,
          groups: [
            for (final d in days)
              BarGroup(
                _labelDays.contains(d) ? '$d' : '',
                [s.dailySpent[d] ?? 0],
                marker: s.dayState(d) == DayState.missed,
                tooltip: s.dayState(d) == DayState.missed ? '$d $mon · not logged' : '$d $mon · ${inr(s.dailySpent[d] ?? 0)}',
              ),
          ],
        ),
        const SizedBox(height: AppSpace.sm),
        Text('Average ${inr(s.averagePerLoggedDay)}/day on logged days', style: AppText.label),
        ViewAsTable(
          title: 'Daily spend, ${monthTitle.format(s.month)}',
          columns: const ['Day', 'Spent', 'Status'],
          rows: [
            for (final d in days)
              if (s.dayState(d) != DayState.future) ['$d $mon', inr(s.dailySpent[d] ?? 0), status(s.dayState(d))],
          ],
        ),
      ]),
    );
  }
}
