import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../controllers/link_options.dart';
import '../controllers/reconcile_controller.dart';
import '../controllers/view_models.dart';
import '../core/theme.dart';
import '../models/categories.dart';
import '../models/entry.dart';
import '../models/reconcile/reconciler.dart';
import 'bank_mail_settings_view.dart';
import 'widgets/common.dart';
import 'widgets/link_field.dart';
import 'widgets/paid_failed_buttons.dart';

Future<void> openReconcile(BuildContext context) {
  context.read<ReconcileController?>()?.checkIfStale();
  return Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ReconcileView()));
}

/// Two tabs: pending payments to confirm, and bank mails with no entry in Panarivu.
class ReconcileView extends StatelessWidget {
  const ReconcileView({super.key});

  @override
  Widget build(BuildContext context) {
    final c = context.watch<ReconcileController>();
    final confirm = c.toConfirm;
    final paidBack = c.paidBack;
    final unknown = c.unknownShownFor(paidBack);
    final unknownCount = unknown.entries.length + unknown.mails.length;
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(title: const Text('Reconcile payments'), actions: [
          IconButton(tooltip: 'Bank mail sync settings', icon: const Icon(Icons.tune), onPressed: () => openBankMailSettings(context)),
        ]),
        body: Column(children: [
          AppTabBar(tabs: [Tab(text: 'To confirm (${confirm.length + paidBack.length})'), Tab(text: 'Unknown ($unknownCount)')]),
          Expanded(
            child: TabBarView(children: [
              ScreenList(
                onRefresh: c.canSync ? c.scan : null,
                children: [
                  _SyncCard(c: c),
                  if (c.error != null) Text(c.error!, style: AppText.small.copyWith(color: AppColors.expense)),
                  if (c.autoConfirmed.isNotEmpty)
                    AppCard(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                        CardTitle('Confirmed from bank mail'),
                        for (final r in c.autoConfirmed.take(5))
                          _PaymentTile(r: r, icon: Icons.check_circle, color: AppColors.income, line: r.hint(connected: true)),
                      ]),
                    ),
                  if (paidBack.isNotEmpty) CardTitle('Paid you back?'),
                  for (final p in paidBack) _PaidBackCard(key: ValueKey('paid-${p.key}'), p: p, c: c),
                  if (confirm.isNotEmpty && paidBack.isNotEmpty) CardTitle('Did it go through?'),
                  if (confirm.isEmpty && paidBack.isEmpty && !c.busy) const EmptyNote('No payments waiting for confirmation.'),
                  for (final r in confirm) _ConfirmCard(r: r, c: c),
                ],
              ),
              ScreenList(
                onRefresh: c.canSync ? c.scan : null,
                children: [
                  Text(
                    'Bank mails with no entry in Panarivu. Mails older than an hour are saved as Unknown, so your totals '
                    'stay right; tag each one, or delete it. Self transfers are skipped.',
                    style: AppText.small,
                  ),
                  if (c.error != null) Text(c.error!, style: AppText.small.copyWith(color: AppColors.expense)),
                  if (unknownCount == 0 && !c.busy) const EmptyNote('Nothing to tag.'),
                  if (unknown.mails.isNotEmpty) CardTitle('New · last hour'),
                  for (final ev in unknown.mails)
                    _TagCard(
                      key: ValueKey('mail-${ev.messageId}'),
                      isDebit: ev.isDebit,
                      title: ev.title,
                      line: ev.line,
                      c: c,
                      onSave: (t) => c.tagNew(ev, t),
                      dismissLabel: 'Ignore',
                      dismissDone: 'Ignored',
                      onDismiss: () => c.ignoreNew(ev),
                    ),
                  if (unknown.entries.isNotEmpty) CardTitle('Unknown'),
                  for (final e in unknown.entries)
                    _TagCard(
                      key: ValueKey('entry-${e.id}'),
                      isDebit: e.kind == EntryKind.expense,
                      title: e.unknownTitle,
                      line: e.unknownLine,
                      c: c,
                      onSave: (t) => c.retag(e, t),
                      dismissLabel: 'Delete',
                      dismissDone: 'Deleted',
                      onDismiss: () => c.deleteUnknown(e),
                    ),
                ],
              ),
            ]),
          ),
        ]),
      ),
    );
  }
}

class _SyncCard extends StatelessWidget {
  const _SyncCard({required this.c});
  final ReconcileController c;

  @override
  Widget build(BuildContext context) {
    final String text;
    if (!c.available) {
      text = 'Bank mail sync is not set up in this build. Confirm each payment below by hand.';
    } else if (!c.enabled) {
      text = 'Bank mail sync is off. Turn it on to confirm payments from your bank\'s alert mails.';
    } else if (!c.connected) {
      text = 'Connect Gmail in bank mail sync settings.';
    } else {
      text = c.syncStatus;
    }
    return AppCard(
      child: Row(children: [
        Icon(Icons.mail_outline, color: AppColors.primary),
        const SizedBox(width: AppSpace.sm),
        Expanded(child: Text(text, style: AppText.small)),
        if (c.busy)
          const SmallSpinner()
        else if (c.canSync)
          TextButton(onPressed: c.scan, child: const Text('Sync now'))
        else if (c.available)
          TextButton(onPressed: () => openBankMailSettings(context), child: const Text('Settings')),
      ]),
    );
  }
}

Future<void> _act(BuildContext context, Future<bool> Function() f, String done) async {
  if (await f() && context.mounted) toast(context, done);
}

class _ConfirmCard extends StatelessWidget {
  const _ConfirmCard({required this.r, required this.c});
  final ReconcileResult r;
  final ReconcileController c;

  @override
  Widget build(BuildContext context) {
    final (icon, color) = switch (r.verdict) {
      Verdict.confirmPaid => (Icons.task_alt, AppColors.income),
      Verdict.looksFailed => (Icons.error_outline, AppColors.expense),
      _ => (Icons.schedule, AppColors.warn),
    };
    return AppCard(
      highlight: r.verdict != Verdict.noEvidence,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _PaymentTile(r: r, icon: icon, color: color, line: r.hint(connected: c.connected)),
        const SizedBox(height: AppSpace.sm),
        PaidFailedButtons(
          failedLikely: r.verdict == Verdict.looksFailed,
          onPaid: c.busy ? null : () => _act(context, () => c.confirmPaid(r), 'Confirmed as paid'),
          onFailed: c.busy ? null : () => _act(context, () => c.markFailed(r), 'Removed. Nothing was saved.'),
        ),
      ]),
    );
  }
}

/// "Ravi Kumar paid you ₹500?" with Not this / Yes, record repayment.
class _PaidBackCard extends StatelessWidget {
  const _PaidBackCard({super.key, required this.p, required this.c});
  final PaidBack p;
  final ReconcileController c;

  @override
  Widget build(BuildContext context) => AppCard(
        highlight: true,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: CircleAvatar(child: Text(p.who.person.initials)),
            title: Text(p.title),
            subtitle: Text('${p.line}\n${p.owesLine}'),
            isThreeLine: true,
          ),
          const SizedBox(height: AppSpace.sm),
          Row(children: [
            Expanded(
              child: OutlinedButton(onPressed: c.busy ? null : () => c.notPaidBack(p), child: const Text('Not this')),
            ),
            const SizedBox(width: AppSpace.sm),
            Expanded(
              flex: 2,
              child: FilledButton(
                onPressed: c.busy ? null : () => _act(context, () => c.confirmPaidBack(p), 'Repayment recorded'),
                child: const Text('Yes, record repayment'),
              ),
            ),
          ]),
        ]),
      );
}

class _PaymentTile extends StatelessWidget {
  const _PaymentTile({required this.r, required this.icon, required this.color, required this.line});
  final ReconcileResult r;
  final IconData icon;
  final Color color;
  final String line;

  @override
  Widget build(BuildContext context) => ListTile(
        contentPadding: EdgeInsets.zero,
        leading: Icon(icon, color: color),
        title: Text(r.payment.title),
        subtitle: Text('${r.payment.when}\n$line'),
        isThreeLine: true,
      );
}

enum _InKind { income, repayment }

/// One unknown transaction (a "New" mail or an "Unknown" entry): pick a category (money
/// out) or an income source / the person who paid you back (money in), then save.
class _TagCard extends StatefulWidget {
  const _TagCard({
    super.key,
    required this.isDebit,
    required this.title,
    required this.line,
    required this.c,
    required this.onSave,
    required this.dismissLabel,
    required this.dismissDone,
    required this.onDismiss,
  });
  final bool isDebit;
  final String title, line, dismissLabel, dismissDone;
  final ReconcileController c;
  final Future<bool> Function(UnknownTag) onSave;
  final Future<bool> Function() onDismiss;

  @override
  State<_TagCard> createState() => _TagCardState();
}

class _TagCardState extends State<_TagCard> {
  _InKind _kind = _InKind.income;
  String? _category; // expense category or income source
  ({int? id, String name})? _person;

  UnknownTag? get _tag {
    final c = _category;
    if (c != null && c == Categories.unknown) return null; // re-tagging to "Unknown" changes nothing
    if (widget.isDebit) return c == null ? null : AsExpense(c);
    if (_kind == _InKind.income) return c == null ? null : AsIncome(c);
    final p = _person;
    return p == null ? null : AsRepayment(personId: p.id, name: p.name);
  }

  @override
  Widget build(BuildContext context) {
    final w = widget, c = w.c, tag = _tag, debit = w.isDebit;
    return AppCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: Icon(debit ? Icons.north_east : Icons.south_west, color: debit ? AppColors.expense : AppColors.income),
          title: Text(w.title),
          subtitle: Text(w.line),
        ),
        if (!debit) ...[
          SizedBox(
            width: double.infinity,
            child: SegmentedButton<_InKind>(
              style: segmentedStyle,
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(value: _InKind.income, label: Text('Income')),
                ButtonSegment(value: _InKind.repayment, label: Text('Paid back to me')),
              ],
              selected: {_kind},
              onSelectionChanged: (s) => setState(() => _kind = s.first),
            ),
          ),
          const SizedBox(height: AppSpace.sm),
        ],
        if (debit || _kind == _InKind.income)
          LinkField(
            target: LinkTargetX.of(debit ? MasterType.expense : MasterType.income),
            value: _category,
            label: debit ? 'Category' : 'Income source',
            hint: 'Pick',
            onSelected: (o) => setState(() => _category = o.title),
          )
        else
          LinkField(
            target: LinkTarget.person,
            value: _person?.name,
            subtitle: _person != null && _person!.id == null ? 'New · added on save' : null,
            label: 'Who paid you back',
            hint: 'Name',
            onSelected: (o) => setState(() => _person = (id: o.id, name: o.title)),
            onClear: () => setState(() => _person = null),
          ),
        const SizedBox(height: AppSpace.sm),
        Row(children: [
          Expanded(
            child: OutlinedButton(
              onPressed: c.busy ? null : () => _act(context, w.onDismiss, w.dismissDone),
              child: Text(w.dismissLabel),
            ),
          ),
          const SizedBox(width: AppSpace.sm),
          Expanded(
            flex: 2,
            child: FilledButton(
              onPressed: c.busy || tag == null ? null : () => _act(context, () => w.onSave(tag), 'Saved'),
              child: const Text('Save'),
            ),
          ),
        ]),
      ]),
    );
  }
}
