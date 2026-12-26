import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../controllers/app_controller.dart';
import '../controllers/view_models.dart';
import '../core/format.dart';
import '../core/theme.dart';
import '../models/month_summary.dart';
import '../models/usual.dart';
import 'widgets/bar_chart.dart';
import 'widgets/common.dart';
import 'widgets/compare_chip.dart';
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
    final t = app.trendTiles(_months);
    final invested = t.investedRatio, cash = t.cashLeftRatio;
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
          StatTile(label: 'Income', value: inr(t.income.value), badge: VersusChip(t.income, upIsGood: true), caption: t.incomeCaption),
          StatTile(label: 'Spent', value: inr(t.spent.value), badge: VersusChip(t.spent), caption: t.spentCaption),
        ),
        PairRow(
          StatTile(
            label: 'Invested',
            value: invested == null ? '—' : pct(invested),
            badge: VersusChip(t.invested, upIsGood: true),
            caption: t.investedCaption,
          ),
          StatTile(
            label: 'Cash left',
            value: cash == null ? '—' : pctFine(cash),
            valueColor: cash != null && cash < 0.05 ? AppColors.expense : null,
            badge: VersusChip(t.cashLeft, upIsGood: true),
            caption: t.cashLeftCaption,
          ),
        ),
        if (t.note != null) Text(t.note!, style: AppText.label),
        if (t.spent.versus == Versus.notEnough)
          Text(_months == 1 ? 'Chips appear once you have 3 months with entries.' : 'Chips appear once the $_months months before all have entries.',
              style: AppText.label),
        Text('Invested and cash left are shown apart: investing is kept for later, cash is what you can use now.',
            style: AppText.label),
        _TrendCard(trend: app.trend, summary: s),
        Builder(builder: (_) {
          final rows = app.periodCategories(_months);
          return CategoryCard(
            title: app.categoryTitle(rows, months: _months),
            subtitle: 'Mini bars: last 6 months, this month last',
            total: rows.fold(0, (a, r) => a + r.amount),
            rows: rows,
          );
        }),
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

/// Spend by category with bars, titled with its finding (spec Part 4c C4). On This month each
/// row has its vs-usual chip; on Trends also a trend line and last-6-months mini bars.
class CategoryCard extends StatefulWidget {
  final String title;
  final String? subtitle;
  final int total;
  final List<CategoryRow> rows;

  /// Show only this many rows, with "Show all N" (This month); null shows all (Trends).
  final int? maxRows;
  const CategoryCard({super.key, required this.title, this.subtitle, required this.total, required this.rows, this.maxRows});

  @override
  State<CategoryCard> createState() => _CategoryCardState();
}

class _CategoryCardState extends State<CategoryCard> {
  bool _all = false;

  @override
  Widget build(BuildContext context) {
    final max = widget.maxRows;
    final cut = !_all && max != null && widget.rows.length > max;
    final rows = cut ? widget.rows.take(max).toList() : widget.rows;
    return AppCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        CardTitle(widget.title, trailing: Text(inr(widget.total), style: AppText.small)),
        if (widget.subtitle != null) ...[
          const SizedBox(height: 2),
          Text(widget.subtitle!, style: AppText.label),
        ],
        const SizedBox(height: AppSpace.md),
        if (rows.isEmpty)
          const EmptyNote('No spending logged for this period.')
        else
          Gap(gap: AppSpace.md, [
            for (final e in rows) _CategoryRowView(e),
            if (cut)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  onPressed: () => setState(() => _all = true),
                  child: Text('Show all ${widget.rows.length}'),
                ),
              ),
          ]),
      ]),
    );
  }
}

class _CategoryRowView extends StatelessWidget {
  final CategoryRow e;
  const _CategoryRowView(this.e);

  @override
  Widget build(BuildContext context) {
    final vs = e.vs;
    final bars = e.bars;
    final label = '${e.name}: ${inr(e.amount)}, ${pct(e.share)} of spending'
        '${vs != null && vs.label.isNotEmpty ? ', ${vs.label}' : ''}${e.trend != null ? ', ${e.trend}' : ''}';
    return Semantics(
      label: label,
      excludeSemantics: true,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(child: Text(e.name, style: AppText.num, overflow: TextOverflow.ellipsis)),
          if (vs != null) ...[VersusChip(vs), const SizedBox(width: AppSpace.sm)],
          if (bars != null) ...[_MiniBars(bars), const SizedBox(width: AppSpace.sm)],
          Text.rich(
            TextSpan(children: [
              TextSpan(text: inr(e.amount)),
              TextSpan(text: ' ${pct(e.share)}', style: AppText.num.copyWith(color: AppColors.muted)),
            ]),
            style: AppText.num,
          ),
        ]),
        if (e.trend != null) ...[
          const SizedBox(height: 2),
          Text(e.trend!, style: AppText.label.copyWith(color: e.trend!.startsWith('Rising') || e.trend!.startsWith('Up') ? AppColors.warn : null)),
        ],
        const SizedBox(height: 5),
        Align(
          alignment: Alignment.centerLeft,
          child: FractionallySizedBox(
            widthFactor: e.ofTop.clamp(0.02, 1).toDouble(),
            child: Container(
              height: 6,
              decoration: BoxDecoration(color: AppColors.chartExpense, borderRadius: BorderRadius.circular(3)),
            ),
          ),
        ),
      ]),
    );
  }
}

/// Six tiny bars, the last (this month) in the chart colour.
class _MiniBars extends StatelessWidget {
  final List<int> values;
  const _MiniBars(this.values);

  @override
  Widget build(BuildContext context) {
    final top = values.fold(0, (a, v) => v > a ? v : a);
    return SizedBox(
      height: 24,
      child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
        for (var i = 0; i < values.length; i++) ...[
          if (i > 0) const SizedBox(width: 2),
          Container(
            width: 5,
            height: top == 0 ? 2 : (22 * values[i] / top).clamp(2, 22).toDouble(),
            decoration: BoxDecoration(
              color: i == values.length - 1 ? AppColors.chartExpense : AppColors.surfaceHigh,
              borderRadius: BorderRadius.circular(1.5),
            ),
          ),
        ],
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
