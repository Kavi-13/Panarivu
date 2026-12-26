import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../controllers/app_controller.dart';
import '../controllers/nav_controller.dart';
import '../controllers/view_models.dart';
import '../core/format.dart';
import '../core/theme.dart';
import '../models/investment_summary.dart';
import 'widgets/bar_chart.dart';
import 'widgets/common.dart';
import 'widgets/data_table_sheet.dart';
import 'widgets/split_bar.dart';
import 'goals_view.dart';

/// What you have put in (never market prices), emergency fund and holdings.
class InvestView extends StatelessWidget {
  const InvestView({super.key});

  /// Categorical colours in a fixed order (never cycled; extra slices fold into "Other").
  static List<Color> get _sliceColors => [
    AppColors.chartIncome,
    AppColors.income,
    AppColors.accent,
    AppColors.warn,
    AppColors.chartExpense,
    AppColors.faint,
  ];

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppController>();
    final inv = app.investment;
    final holdings = app.investHoldings(maxSlices: _sliceColors.length);
    final entries = inv.thisMonthEntries;
    return Scaffold(
      appBar: AppBar(toolbarHeight: 64, title: const Text('Investments')),
      body: ScreenList(
        onRefresh: app.load,
        children: [
          _HeroCard(inv: inv),
          AppCard(
            onTap: () => openGoals(context),
            child: Row(children: [
              Icon(Icons.flag_outlined, color: AppColors.invest),
              const SizedBox(width: AppSpace.md),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Goals', style: AppText.cardTitle),
                  Text(
                      app.goals.isEmpty
                          ? 'Save toward a date: money, gold or silver grams'
                          : '${app.goals.length} ${app.goals.length == 1 ? 'goal' : 'goals'} · ${app.homeGoals.length} on Home',
                      style: AppText.small),
                ]),
              ),
              Icon(Icons.chevron_right, color: AppColors.muted),
            ]),
          ),
          _EmergencyCard(cover: app.emergency),
          AppCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const CardTitle('Where it sits'),
              const SizedBox(height: AppSpace.md),
              if (holdings.isEmpty)
                const EmptyNote('Nothing invested yet.')
              else ...[
                SplitBar([for (var i = 0; i < holdings.length; i++) (holdings[i].share, _sliceColors[i])]),
                const SizedBox(height: AppSpace.md),
                Gap(gap: AppSpace.sm, [
                  for (var i = 0; i < holdings.length; i++)
                    Row(children: [
                      Dot(_sliceColors[i], size: 10),
                      const SizedBox(width: AppSpace.sm),
                      Expanded(child: Text(holdings[i].name, style: AppText.num, overflow: TextOverflow.ellipsis)),
                      Text(inr(holdings[i].amount), style: AppText.num),
                      SizedBox(
                        width: 48,
                        child: Text(pct(holdings[i].share), textAlign: TextAlign.right, style: AppText.num.copyWith(color: AppColors.muted)),
                      ),
                    ]),
                ]),
              ],
            ]),
          ),
          AppCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              const CardTitle('This month'),
              if (entries.isEmpty) ...[
                const EmptyNote('No investments logged this month.'),
                Center(
                  child: TextButton(
                    onPressed: () => context.read<NavController>().go(AppTab.home),
                    child: const Text('Add investment'),
                  ),
                ),
              ] else
                for (final e in entries)
                  Container(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    decoration: BoxDecoration(border: Border(top: BorderSide(color: AppColors.hairline))),
                    child: Row(children: [
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(e.category ?? 'Other', style: AppText.num),
                          Text(
                            e.note.isEmpty ? dayShort.format(fromDayKey(e.day)) : '${dayShort.format(fromDayKey(e.day))} · ${e.note}',
                            style: AppText.label,
                          ),
                        ]),
                      ),
                      Text(inr(e.amountPaise), style: AppText.num.copyWith(fontWeight: FontWeight.w600, color: AppColors.invest)),
                    ]),
                  ),
            ]),
          ),
          Padding(
            padding: EdgeInsets.symmetric(horizontal: AppSpace.xs),
            child: Text('Shows what you put in, not daily prices.', style: AppText.label),
          ),
        ],
      ),
    );
  }
}

class _HeroCard extends StatelessWidget {
  final InvestmentSummary inv;
  const _HeroCard({required this.inv});

  @override
  Widget build(BuildContext context) {
    final streak = inv.streak;
    String tip(int v, DateTime m) => '${monthShort.format(m)}: ${inr(v)}';
    return AppCard(
      highlight: true,
      padding: const EdgeInsets.all(AppSpace.xl),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Total you have put in', style: AppText.small),
        Text(inr(inv.total), style: AppText.hero),
        const SizedBox(height: AppSpace.sm),
        Wrap(spacing: AppSpace.sm, runSpacing: AppSpace.xs, crossAxisAlignment: WrapCrossAlignment.center, children: [
          if (streak > 0) Tag(streak == 1 ? '1 month in a row' : '$streak months in a row', color: AppColors.income),
          Text('${inr(inv.thisMonth)} this month', style: AppText.body),
        ]),
        const SizedBox(height: AppSpace.lg),
        BarChart(
          height: 96,
          barWidth: 0,
          colors: [AppColors.chartIncome],
          groups: [
            for (final t in inv.lastSix) BarGroup(monthShort.format(t.month), [t.invested], tooltip: tip(t.invested, t.month)),
          ],
        ),
        ViewAsTable(
          title: 'Invested, last 6 months',
          columns: const ['Month', 'Invested'],
          rows: [for (final t in inv.lastSix) [monthTitle.format(t.month), inr(t.invested)]],
        ),
      ]),
    );
  }
}

class _EmergencyCard extends StatelessWidget {
  final EmergencyCover cover;
  const _EmergencyCard({required this.cover});

  @override
  Widget build(BuildContext context) {
    final c = cover;
    final months = c.months.toStringAsFixed(1);
    return AppCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        CardTitle(
          c.ready ? 'Liquid savings cover $months months' : 'Emergency fund first',
          trailing: c.ready ? Text(pct(c.ratio), style: AppText.num.copyWith(fontWeight: FontWeight.w600)) : null,
        ),
        const SizedBox(height: AppSpace.md),
        ThinBar(ratio: c.ratio, color: AppColors.income, height: 8),
        const SizedBox(height: AppSpace.sm),
        Text(
          c.ready
              ? '${inr(c.buffer)} of ${inr(c.target)}: six months of your usual needs (${inr(c.needMonthly)} a month). '
                  'Counts every investment type marked Liquid, less what you owe.'
              : 'Your cover appears after two complete months with income. It counts every investment type marked Liquid.',
          style: AppText.small,
        ),
      ]),
    );
  }
}
