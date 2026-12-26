import 'package:material_ui/material_ui.dart';

import '../../controllers/view_models.dart';
import '../../core/theme.dart';
import '../../models/categories.dart';
import '../../models/entry.dart';
import '../../models/insights.dart';

/// The one card style used everywhere.
class AppCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final bool highlight;
  const AppCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(AppSpace.lg),
    this.onTap,
    this.onLongPress,
    this.highlight = false,
  });

  @override
  Widget build(BuildContext context) {
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(AppSpace.radius),
      side: BorderSide(color: highlight ? AppColors.highlightBorder : AppColors.hairline),
    );
    return Material(
      color: AppColors.surface,
      shape: shape,
      clipBehavior: Clip.antiAlias,
      child: InkWell(onTap: onTap, onLongPress: onLongPress, child: Padding(padding: padding, child: child)),
    );
  }
}

/// Card title row with optional trailing widget (link, total…).
class CardTitle extends StatelessWidget {
  final String title;
  final Widget? trailing;
  const CardTitle(this.title, {super.key, this.trailing});

  @override
  Widget build(BuildContext context) => Row(
        children: [
          Expanded(child: Text(title, style: AppText.cardTitle)),
          ?trailing,
        ],
      );
}

/// Label + big number tile (Income / Spent / Invested / Kept, KPIs).
class StatTile extends StatelessWidget {
  final String label;
  final String value;
  final Color? valueColor;
  final String? caption;

  /// Small widget under the value (e.g. a vs-usual chip).
  final Widget? badge;
  final VoidCallback? onTap;
  const StatTile({super.key, required this.label, required this.value, this.valueColor, this.caption, this.badge, this.onTap});

  @override
  Widget build(BuildContext context) => AppCard(
        onTap: onTap,
        padding: EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: AppText.label),
            SizedBox(height: AppSpace.xs),
            Text(value, style: AppText.value.copyWith(color: valueColor ?? AppColors.text)),
            if (badge != null) ...[SizedBox(height: AppSpace.xs), badge!],
            if (caption != null) ...[
              SizedBox(height: 2),
              Text(caption!, style: AppText.label),
            ],
          ],
        ),
      );
}

/// Two widgets side by side with a gap (tile rows).
class PairRow extends StatelessWidget {
  final Widget left, right;
  const PairRow(this.left, this.right, {super.key});
  @override
  Widget build(BuildContext context) => IntrinsicHeight(
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Expanded(child: left),
          SizedBox(width: AppSpace.sm),
          Expanded(child: right),
        ]),
      );
}

/// Thin rounded progress bar.
class ThinBar extends StatelessWidget {
  final double ratio;
  final Color? color; // default: bar colour
  final double height;
  const ThinBar({super.key, required this.ratio, this.color, this.height = 6});

  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: BorderRadius.circular(height / 2),
        child: SizedBox(
          height: height,
          child: LinearProgressIndicator(
            value: ratio.clamp(0, 1).toDouble(),
            backgroundColor: AppColors.surfaceHigh,
            valueColor: AlwaysStoppedAnimation(color ?? AppColors.bar),
          ),
        ),
      );
}

/// Budget status → bar colour: blue normal, amber at ≥95%, red over.
extension BudgetStatusStyle on BudgetStatus {
  Color get color => switch (this) {
        BudgetStatus.over => AppColors.expense,
        BudgetStatus.nearLimit => AppColors.warn,
        BudgetStatus.ok || BudgetStatus.noLimit => AppColors.bar,
      };
}

/// "Category      ₹spent / ₹limit" + bar + optional caption. Used on Home and Budgets.
class ProgressRow extends StatelessWidget {
  final String label;
  final String figures;
  final double ratio;
  final BudgetStatus status;
  final String? caption;
  final Widget? tag;
  final VoidCallback? onTap;
  const ProgressRow({
    super.key,
    required this.label,
    required this.figures,
    required this.ratio,
    required this.status,
    this.caption,
    this.tag,
    this.onTap,
  });

  /// Row for one category budget (Home and Budgets share the same figures and caption).
  ProgressRow.budget(BudgetLine line, {Key? key, Widget? tag, bool showCaption = true})
      : this(
          key: key,
          label: line.category.name,
          figures: line.figures,
          ratio: line.ratio,
          status: line.status,
          caption: showCaption ? line.caption : null,
          tag: tag,
        );

  @override
  Widget build(BuildContext context) {
    final over = status == BudgetStatus.over;
    final textColor = over ? AppColors.expense : AppColors.muted;
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(children: [
          Expanded(
            child: Row(children: [
              Flexible(child: Text(label, style: AppText.rowLabel, overflow: TextOverflow.ellipsis)),
              if (tag != null) ...[const SizedBox(width: AppSpace.sm), tag!],
            ]),
          ),
          const SizedBox(width: AppSpace.sm),
          Text(figures, style: AppText.num.copyWith(color: textColor)),
        ]),
        const SizedBox(height: 6),
        ThinBar(ratio: ratio, color: status.color),
        if (caption != null) ...[
          const SizedBox(height: 5),
          Text(caption!, style: AppText.label.copyWith(color: textColor)),
        ],
      ],
    );
    return onTap == null
        ? content
        : InkWell(onTap: onTap, borderRadius: BorderRadius.circular(8), child: Padding(padding: const EdgeInsets.symmetric(vertical: 4), child: content));
  }
}

/// Small coloured label. Status meaning always comes with text (never colour alone).
class Tag extends StatelessWidget {
  final String text;
  final Color color;
  final IconData? icon;
  const Tag(this.text, {super.key, required this.color, this.icon});

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(color: color.withValues(alpha: 0.16), borderRadius: BorderRadius.circular(8)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          if (icon != null) ...[Icon(icon, size: 13, color: color), const SizedBox(width: 4)],
          Text(text, style: AppText.tag.copyWith(color: color)),
        ]),
      );
}

/// Insight level → label, colour, icon (one mapping for the whole app).
extension InsightLevelStyle on InsightLevel {
  String get label => const ['Risk', 'Watch', 'Tip', 'Win'][index];
  Color get color => [AppColors.expense, AppColors.warn, AppColors.accent, AppColors.income][index];
  IconData get icon => const [Icons.warning_amber_rounded, Icons.visibility_outlined, Icons.lightbulb_outline, Icons.check_rounded][index];
  Tag get tag => Tag(label, color: color, icon: icon);
}

/// Need/Want → label, colour and tag (one mapping for the whole app).
extension NeedStyle on Need {
  String get label => this == Need.need ? 'Need' : 'Want';
  Color get color => this == Need.need ? AppColors.accent : AppColors.warn;
  Tag get tag => Tag(label, color: color);
  String get hint => this == Need.need
      ? 'Needs: things you must pay for (rent, groceries, bills).'
      : 'Wants: nice to have (outings, shopping).';
}

/// The EMI / loan flag on an expense category ([BudgetCategory.isObligation]).
abstract final class ObligationStyle {
  static const label = 'EMI / loan repayment';
  static const hint = 'Counts toward your loan-to-income check';
  static Tag get tag => Tag('EMI', color: AppColors.receivable);
}

/// Investment liquidity → label and a one-line explanation (one mapping for the whole app).
extension LiquidityStyle on Liquidity {
  String get label => const ['Liquid', 'Growth', 'Locked'][index];
  String get hint => const [
        'Safe and at hand in an emergency (savings, FD, emergency fund).',
        'Can be sold any time, but the value goes up and down (stocks, funds, gold).',
        'Locked in for years (PPF, NPS).',
      ][index];
}

/// Shown next to a category that is archived (hidden from pickers).
Tag get archivedTag => Tag('Archived', color: AppColors.muted);

/// Entry kind → colour and short label.
extension EntryKindStyle on EntryKind {
  Color get color => switch (this) {
        EntryKind.expense => AppColors.expense,
        EntryKind.income || EntryKind.repayment => AppColors.income,
        EntryKind.investment => AppColors.invest,
        EntryKind.lent => AppColors.receivable,
        EntryKind.borrowed || EntryKind.paidBack => AppColors.warn,
      };
  String get label => const ['Expense', 'Income', 'Repayment', 'Investment', 'Receivable', 'Payable', 'Paid back'][index];
}

/// Colour dot used in section headers and legends.
class Dot extends StatelessWidget {
  final Color color;
  final double size;
  const Dot(this.color, {super.key, this.size = 8});
  @override
  Widget build(BuildContext context) =>
      Container(width: size, height: size, decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(size / 4)));
}

/// Chart legend: always present for ≥2 series.
class Legend extends StatelessWidget {
  final List<(String, Color)> items;
  const Legend(this.items, {super.key});
  @override
  Widget build(BuildContext context) => Wrap(
        spacing: 14,
        runSpacing: 6,
        children: [
          for (final (label, color) in items)
            Row(mainAxisSize: MainAxisSize.min, children: [Dot(color, size: 10), const SizedBox(width: 6), Text(label, style: AppText.label.copyWith(color: AppColors.textSoft))]),
        ],
      );
}

/// Circle with initials for a person.
class Avatar extends StatelessWidget {
  final String initials;
  final double size;
  const Avatar(this.initials, {super.key, this.size = 28});
  @override
  Widget build(BuildContext context) => CircleAvatar(
        radius: size / 2,
        backgroundColor: AppColors.avatarBg,
        child: Text(initials, style: TextStyle(fontSize: size * 0.4, fontWeight: FontWeight.w700, color: AppColors.avatarText)),
      );
}

/// Muted one-line message for empty lists.
class EmptyNote extends StatelessWidget {
  final String text;
  const EmptyNote(this.text, {super.key});
  @override
  Widget build(BuildContext context) =>
      Padding(padding: const EdgeInsets.symmetric(vertical: 24), child: Center(child: Text(text, style: AppText.small, textAlign: TextAlign.center)));
}

/// Vertical list of children with the standard gap (screen bodies).
class Gap extends StatelessWidget {
  final List<Widget> children;
  final double gap;
  const Gap(this.children, {super.key, this.gap = AppSpace.md});
  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < children.length; i++) ...[if (i > 0) SizedBox(height: gap), children[i]],
        ],
      );
}

/// Standard scrollable screen body with pull-to-refresh.
class ScreenList extends StatelessWidget {
  final List<Widget> children;
  final Future<void> Function()? onRefresh;
  const ScreenList({super.key, required this.children, this.onRefresh});
  @override
  Widget build(BuildContext context) {
    final list = ListView(padding: AppSpace.page, children: [Gap(children)]);
    return onRefresh == null ? list : RefreshIndicator(onRefresh: onRefresh!, child: list);
  }
}

/// Shared look for two-option SegmentedButtons (row mode, Need/Want), 44px tall.
ButtonStyle get segmentedStyle => SegmentedButton.styleFrom(
  minimumSize: const Size(44, 44),
  selectedBackgroundColor: AppColors.selected,
  selectedForegroundColor: AppColors.text,
  foregroundColor: AppColors.textSoft,
  side: BorderSide(color: AppColors.outline),
);

/// Inline busy indicator for a row or button (18 px).
class SmallSpinner extends StatelessWidget {
  final Color? color;
  const SmallSpinner({super.key, this.color});
  @override
  Widget build(BuildContext context) =>
      SizedBox.square(dimension: AppSpace.lg + 2, child: CircularProgressIndicator(strokeWidth: 2, color: color));
}

/// The app's tab strip (Insights, Reconcile). [controller] null → DefaultTabController.
class AppTabBar extends StatelessWidget {
  final List<Widget> tabs;
  final TabController? controller;
  const AppTabBar({super.key, required this.tabs, this.controller});
  @override
  Widget build(BuildContext context) => TabBar(
        controller: controller,
        labelColor: AppColors.text,
        unselectedLabelColor: AppColors.muted,
        indicatorColor: AppColors.accent,
        dividerColor: AppColors.hairline,
        labelStyle: AppText.rowLabel.copyWith(fontWeight: FontWeight.w600),
        unselectedLabelStyle: AppText.rowLabel,
        tabs: tabs,
      );
}

/// Shows a snackbar (one helper for feedback messages).
void toast(BuildContext context, String message) =>
    ScaffoldMessenger.of(context)..hideCurrentSnackBar()..showSnackBar(SnackBar(content: Text(message)));
