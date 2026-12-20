import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../controllers/app_controller.dart';
import '../controllers/pay_controller.dart';
import '../controllers/quick_entry_controller.dart' show PersonRef;
import '../core/format.dart';
import '../core/theme.dart';
import '../models/entry.dart';
import 'widgets/paid_failed_buttons.dart';
import 'widgets/common.dart';
import 'widgets/split_editor.dart';

/// Details of one saved expense: confirm a pending payment, split it after the fact,
/// change or remove the split, or delete it.
Future<void> showExpenseSheet(BuildContext context, Entry e) => showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _ExpenseSheet(e.id!),
    );

class _ExpenseSheet extends StatefulWidget {
  final int id;
  const _ExpenseSheet(this.id);
  @override
  State<_ExpenseSheet> createState() => _ExpenseSheetState();
}

class _ExpenseSheetState extends State<_ExpenseSheet> {
  SplitDraft? _draft; // non-null while editing a split
  bool _busy = false;

  Entry? _entry(AppController app) => app.loadedEntries.where((x) => x.id == widget.id).firstOrNull;

  void _startSplit(AppController app, Entry e) {
    final d = SplitDraft();
    final parts = app.splitPartsOf(e);
    for (final p in parts) {
      final person = app.personById(p.personId);
      d.add(PersonRef(id: p.personId, name: person?.name ?? 'Someone', phone: person?.phone));
    }
    if (parts.isNotEmpty) {
      d.custom = true;
      d.customText[0] = rupeesText(e.amountPaise);
      for (var i = 0; i < parts.length; i++) {
        d.customText[i + 1] = rupeesText(parts[i].amountPaise);
      }
    }
    setState(() => _draft = d);
  }

  Future<void> _run(Future<void> Function() f, String done, {bool close = true}) async {
    setState(() => _busy = true);
    try {
      await f();
      if (!mounted) return;
      toast(context, done);
      if (close) Navigator.of(context).pop();
    } on ArgumentError catch (err) {
      if (mounted) toast(context, '${err.message}');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _saveSplit(AppController app, Entry e, int total) async {
    final d = _draft!;
    final s = d.shares(total);
    if (s.error != null) return toast(context, s.error!);
    if (s.mine == 0) return toast(context, 'Keep a share for yourself, or delete the expense');
    final newPeople = <Person>[];
    final shares = d.toShares(s.others, newPeople);
    await _run(() => app.splitExpense(e, s.mine, shares, newPeople: newPeople), 'Split saved');
  }

  Future<void> _delete(AppController app, Entry e, int parts) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete this expense?'),
        content: Text(parts == 0 ? '${e.category} · ${inr(e.amountPaise)}' : 'This also removes the $parts “owes you” ${parts == 1 ? 'share' : 'shares'} split from it.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), style: TextButton.styleFrom(foregroundColor: AppColors.expense), child: const Text('Delete')),
        ],
      ),
    );
    if (ok == true) await _run(() => app.deleteExpenseWithSplit(e), 'Deleted');
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppController>();
    final e = _entry(app);
    if (e == null) return const SizedBox(height: 120, child: Center(child: Text('This entry is no longer here.')));
    final parts = app.splitPartsOf(e);
    final total = app.originalTotalOf(e);
    final draft = _draft;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(16, 8, 16, 24), children: [
        Text('${dayShort.format(fromDayKey(e.day))} · ${e.category ?? 'Expense'}', style: AppText.small),
        Text(inr(total), style: AppText.cardTitle.copyWith(fontSize: 30)),
        Text([if (e.note.isNotEmpty) e.note, if (e.payee != null) e.payee!].join(' · ').ifEmpty('No note'), style: AppText.body),
        if (e.bankRef != null) Text('UPI ref ${e.bankRef}', style: AppText.small),
        if (e.pending) ...[
          const SizedBox(height: AppSpace.md),
          AppCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text('Waiting for confirmation', style: AppText.cardTitle),
              const SizedBox(height: AppSpace.xs),
              Text('The UPI app didn’t say if this went through. Check the app or your bank SMS.', style: AppText.small),
              const SizedBox(height: AppSpace.md),
              PaidFailedButtons(
                onPaid: _busy ? null : () => _run(() => app.markPaid(app.paymentOf(e)), 'Confirmed as paid'),
                onFailed: _busy ? null : () => _run(() => app.removeEntries(app.paymentOf(e)), 'Removed. Nothing was saved.'),
              ),
            ]),
          ),
        ],
        const SizedBox(height: AppSpace.md),
        if (draft != null)
          AppCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              CardTitle(parts.isEmpty ? 'Split this expense' : 'Change split'),
              SplitEditor(draft: draft, totalPaise: total, category: e.category ?? '', onChanged: () => setState(() {})),
              const SizedBox(height: AppSpace.md),
              Row(children: [
                Expanded(child: OutlinedButton(onPressed: () => setState(() => _draft = null), child: const Text('Cancel'))),
                const SizedBox(width: AppSpace.sm),
                Expanded(flex: 2, child: FilledButton(onPressed: _busy ? null : () => _saveSplit(app, e, total), child: const Text('Save split'))),
              ]),
            ]),
          )
        else if (parts.isNotEmpty)
          AppCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              CardTitle('Split', trailing: TextButton(onPressed: () => _startSplit(app, e), child: const Text('Change'))),
              PairRow(Text('You · expense', style: AppText.body), Text(inr(e.amountPaise), style: AppText.num)),
              for (final p in parts)
                PairRow(Text('${app.personById(p.personId)?.name ?? 'Someone'} owes you', style: AppText.body),
                    Text(inr(p.amountPaise), style: AppText.num.copyWith(color: AppColors.income))),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  onPressed: _busy ? null : () => _run(() => app.removeSplit(e), 'Split removed: back to ${inr(total)}'),
                  style: TextButton.styleFrom(foregroundColor: AppColors.expense),
                  child: const Text('Remove split'),
                ),
              ),
            ]),
          )
        else
          AppCard(
            onTap: () => _startSplit(app, e),
            child: Row(children: [
              Icon(Icons.call_split, color: AppColors.accent),
              const SizedBox(width: AppSpace.md),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Split this expense', style: AppText.cardTitle),
                  Text('Paid for others? Their share becomes “owes you”.', style: AppText.small),
                ]),
              ),
              Icon(Icons.chevron_right, color: AppColors.muted),
            ]),
          ),
        const SizedBox(height: AppSpace.md),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: _busy ? null : () => _delete(app, e, parts.length),
            style: TextButton.styleFrom(foregroundColor: AppColors.expense),
            icon: const Icon(Icons.delete_outline),
            label: const Text('Delete expense'),
          ),
        ),
      ]),
    );
  }
}

extension on String {
  String ifEmpty(String other) => isEmpty ? other : this;
}
