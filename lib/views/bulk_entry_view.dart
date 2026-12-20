import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../controllers/app_controller.dart';
import '../controllers/bulk_entry_controller.dart';
import '../controllers/link_options.dart';
import '../controllers/view_models.dart';
import '../core/format.dart';
import '../core/theme.dart';
import '../models/bulk_split.dart';
import '../models/categories.dart';
import 'widgets/amount_field.dart';
import 'widgets/common.dart';
import 'widgets/link_field.dart';
import 'widgets/month_bar.dart';

/// Pushes the bulk-entry screen for the month AppController is viewing.
Future<void> openBulkEntry(BuildContext context) =>
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const BulkEntryView()));

/// "Bulk entry": spread one monthly amount (salary) over the days of the month.
class BulkEntryView extends StatelessWidget {
  const BulkEntryView({super.key});

  @override
  Widget build(BuildContext context) => ChangeNotifierProvider(
        create: (ctx) => BulkEntryController(ctx.read<AppController>()),
        child: Scaffold(
          appBar: const MonthAppBar(prefix: 'Bulk entry ·'),
          body: ScreenList(children: [
            Padding(
              padding: EdgeInsets.symmetric(horizontal: AppSpace.xs),
              child: Text('Spread one monthly amount across the days — like salary ÷ days.', style: AppText.body),
            ),
            _FormCard(),
            _Preview(),
            _ReplaceNote(),
            _SaveButton(),
            _SavedSplits(),
          ]),
        ),
      );
}

/// Category, monthly amount and which days to split across.
class _FormCard extends StatelessWidget {
  const _FormCard();

  @override
  Widget build(BuildContext context) {
    context.watch<AppController>(); // month switches and saved splits
    final c = context.watch<BulkEntryController>();
    final month = c.month;
    return AppCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const CardTitle('Monthly income'),
        const SizedBox(height: AppSpace.md),
        Text('Income source', style: AppText.label),
        const SizedBox(height: AppSpace.xs),
        LinkField(
          target: LinkTarget.incomeSource,
          value: c.category,
          // "Salary" is offered before it exists; it is created on save.
          subtitle: c.app.masterNamed(MasterType.income, c.category) == null ? 'New · created when you save' : null,
          onSelected: (o) => c.setCategory(o.title),
        ),
        const SizedBox(height: AppSpace.md),
        Text('Monthly amount', style: AppText.label),
        const SizedBox(height: AppSpace.xs),
        AmountField(
          // Re-created when the month's splits change, so it shows the cleared text after a save.
          key: ValueKey(c.app.batchesInMonth.firstOrNull?.id),
          initial: c.amountText,
          hint: 'e.g. 28350',
          errorText: c.error,
          onChanged: c.setAmount,
        ),
        const SizedBox(height: AppSpace.md),
        Text('Split across', style: AppText.label),
        const SizedBox(height: AppSpace.xs),
        SegmentedButton<SplitRange>(
          segments: [
            ButtonSegment(
              value: SplitRange.wholeMonth,
              label: Text('Whole month (${c.daysInThisMonth} days)', textAlign: TextAlign.center),
            ),
            const ButtonSegment(value: SplitRange.fromDay, label: Text('From a day', textAlign: TextAlign.center)),
          ],
          selected: {c.range},
          showSelectedIcon: false,
          onSelectionChanged: (v) => c.setRange(v.first),
          style: segmentedStyle,
        ),
        if (c.range == SplitRange.fromDay) ...[
          const SizedBox(height: AppSpace.md),
          Text('Start on', style: AppText.label),
          const SizedBox(height: AppSpace.xs),
          DropdownButtonFormField<int>(
            key: ValueKey('${monthKey(month)}-${c.firstDay}'),
            initialValue: c.firstDay,
            isExpanded: true,
            menuMaxHeight: 360,
            dropdownColor: AppColors.surfaceHigh,
            items: [
              for (var d = 1; d <= c.daysInThisMonth; d++)
                DropdownMenuItem(value: d, child: Text(dayTitle.format(DateTime(month.year, month.month, d)))),
            ],
            onChanged: (v) => v == null ? null : c.setFromDay(v),
          ),
        ],
      ]),
    );
  }
}

/// Live "₹945 per day" preview, shown once the amount is valid.
class _Preview extends StatelessWidget {
  const _Preview();

  @override
  Widget build(BuildContext context) {
    context.watch<AppController>(); // month switches and saved splits
    final c = context.watch<BulkEntryController>();
    if (c.previewText.isEmpty) return const SizedBox.shrink();
    return AppCard(
      highlight: true,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('${c.category} · ${c.rangeText}', style: AppText.small),
        const SizedBox(height: 2),
        Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
          Flexible(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(inr(c.perDay), style: AppText.hero.copyWith(color: AppColors.income)),
            ),
          ),
          const SizedBox(width: 6),
          Text('per day', style: AppText.body.copyWith(color: AppColors.muted)),
        ]),
        Text(c.previewText, style: AppText.body),
        Text('${inr(c.amount!)} total over ${c.dayCount} ${c.dayCount == 1 ? 'day' : 'days'}', style: AppText.body),
        const SizedBox(height: AppSpace.md),
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(Icons.info_outline, size: 16, color: AppColors.muted),
          SizedBox(width: AppSpace.sm),
          Expanded(
            child: Text(
              "These entries count as income but don't mark days as logged — keep adding your spends daily.",
              style: AppText.label,
            ),
          ),
        ]),
      ]),
    );
  }
}

/// Warns that saving replaces the split already saved for this category and month.
class _ReplaceNote extends StatelessWidget {
  const _ReplaceNote();

  @override
  Widget build(BuildContext context) {
    context.watch<AppController>(); // month switches and saved splits
    final c = context.watch<BulkEntryController>();
    if (c.sameBatches.isEmpty) return const SizedBox.shrink();
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: AppSpace.md, vertical: AppSpace.sm),
      decoration: BoxDecoration(
        color: AppColors.warn.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(AppSpace.fieldRadius),
      ),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(Icons.warning_amber_rounded, size: 18, color: AppColors.warn),
        const SizedBox(width: AppSpace.sm),
        Expanded(
          child: Text(
            'This replaces the ${c.category} split already saved for ${c.app.monthName} (${inr(c.replacedTotal)}).',
            style: AppText.body.copyWith(fontSize: 13, color: AppColors.warn),
          ),
        ),
      ]),
    );
  }
}

class _SaveButton extends StatelessWidget {
  const _SaveButton();

  Future<void> _save(BuildContext context, BulkEntryController c) async {
    final total = c.amount;
    final int? n;
    try {
      n = await c.save();
    } catch (_) {
      if (context.mounted) toast(context, 'Could not save. Try again.');
      return;
    }
    if (n != null && total != null && context.mounted) {
      toast(context, 'Added ${inr(total)} across $n ${n == 1 ? 'day' : 'days'}');
    }
  }

  @override
  Widget build(BuildContext context) {
    context.watch<AppController>(); // month switches and saved splits
    final c = context.watch<BulkEntryController>();
    final n = c.dayCount;
    return FilledButton(
      onPressed: c.canSave ? () => _save(context, c) : null,
      child: c.saving
          ? Row(mainAxisSize: MainAxisSize.min, children: [
              SmallSpinner(color: AppColors.text),
              SizedBox(width: AppSpace.md),
              Text('Adding…'),
            ])
          : Text('Add to $n ${n == 1 ? 'day' : 'days'}'),
    );
  }
}

/// Splits already saved in this month, each removable as a whole.
class _SavedSplits extends StatelessWidget {
  const _SavedSplits();

  Future<void> _undo(BuildContext context, BulkEntryController c, Batch b) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Undo this split?'),
        content: Text('Removes ${b.category} from ${b.days} ${b.days == 1 ? 'day' : 'days'} (${b.range}), ${inr(b.total)} in all.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: TextButton.styleFrom(foregroundColor: AppColors.expense),
            child: const Text('Undo split'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      final n = await c.deleteBatch(b.id);
      if (context.mounted) toast(context, 'Removed ${b.category} from $n ${n == 1 ? 'day' : 'days'}');
    } catch (_) {
      if (context.mounted) toast(context, 'Could not undo. Try again.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppController>();
    final c = context.read<BulkEntryController>();
    final batches = app.batchesInMonth;
    return AppCard(
      padding: const EdgeInsets.fromLTRB(AppSpace.lg, AppSpace.lg, AppSpace.xs, AppSpace.sm),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        CardTitle('Saved splits in ${app.monthName}'),
        if (batches.isEmpty)
          const EmptyNote('No splits saved this month yet')
        else
          for (final b in batches)
            Padding(
              padding: const EdgeInsets.only(top: AppSpace.sm),
              child: Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      Dot(b.kind.color),
                      const SizedBox(width: AppSpace.sm),
                      Flexible(child: Text(b.category, style: AppText.rowLabel, overflow: TextOverflow.ellipsis)),
                    ]),
                    const SizedBox(height: 2),
                    Text('${b.figures} · ${b.range}', style: AppText.small),
                  ]),
                ),
                const SizedBox(width: AppSpace.sm),
                Text(inr(b.total), style: AppText.num.copyWith(color: b.kind.color)),
                IconButton(
                  tooltip: 'Undo split',
                  icon: Icon(Icons.delete_outline, size: 20, color: AppColors.muted),
                  onPressed: () => _undo(context, c, b),
                ),
              ]),
            ),
      ]),
    );
  }
}
