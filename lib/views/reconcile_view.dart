import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../controllers/link_options.dart';
import '../controllers/reconcile_controller.dart';
import '../controllers/view_models.dart';
import '../core/format.dart';
import '../core/theme.dart';
import '../models/categories.dart';
import '../models/reconcile/payment_email.dart';
import '../models/reconcile/reconciler.dart';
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
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(title: const Text('Reconcile payments')),
        body: Column(children: [
          AppTabBar(tabs: [Tab(text: 'To confirm (${confirm.length})'), Tab(text: 'Unknown (${c.unknown.length})')]),
          Expanded(
            child: TabBarView(children: [
              ScreenList(
                onRefresh: c.connected ? c.scan : null,
                children: [
                  _GmailCard(c: c),
                  if (c.error != null) Text(c.error!, style: AppText.small.copyWith(color: AppColors.expense)),
                  if (c.autoConfirmed.isNotEmpty)
                    AppCard(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                        CardTitle('Confirmed from bank mail'),
                        for (final r in c.autoConfirmed.take(5))
                          _PaymentTile(r: r, icon: Icons.check_circle, color: AppColors.income, line: r.hint(connected: true)),
                      ]),
                    ),
                  if (confirm.isEmpty && !c.busy) const EmptyNote('No payments waiting for confirmation.'),
                  for (final r in confirm) _ConfirmCard(r: r, c: c),
                ],
              ),
              ScreenList(
                onRefresh: c.connected ? c.scan : null,
                children: [
                  Text(
                    c.connected
                        ? 'Bank mails from the last 7 days with no entry in Panarivu. Tag each one, or ignore it.'
                        : 'Connect Gmail on the first tab to find payments you didn’t log.',
                    style: AppText.small,
                  ),
                  if (c.error != null) Text(c.error!, style: AppText.small.copyWith(color: AppColors.expense)),
                  if (c.connected && c.unknown.isEmpty && !c.busy) const EmptyNote('Every bank mail has an entry.'),
                  for (final ev in c.unknown) _UnknownCard(key: ValueKey(ev.messageId), ev: ev, c: c),
                ],
              ),
            ]),
          ),
        ]),
      ),
    );
  }
}

class _GmailCard extends StatelessWidget {
  const _GmailCard({required this.c});
  final ReconcileController c;

  @override
  Widget build(BuildContext context) {
    if (!c.available) {
      return AppCard(child: Text('Gmail checking is not set up in this build. Confirm each payment below by hand.', style: AppText.small));
    }
    return AppCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Icon(Icons.mail_outline, color: AppColors.primary),
          const SizedBox(width: AppSpace.sm),
          Expanded(child: Text(c.connected ? c.account! : 'Check payments with Gmail', style: AppText.cardTitle)),
          if (c.busy) const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
        ]),
        const SizedBox(height: AppSpace.xs),
        Text(
          c.connected
              ? 'Bank alert mails are read on this phone only. Panarivu keeps just each used mail’s id and date, '
                  'never its text.${c.lastScan == null ? '' : ' Last checked ${timeShort.format(c.lastScan!)}.'}'
              : 'Panarivu reads bank alert mails on this phone (read-only) and confirms payments that match by amount, '
                  'time and UPI ID or payee. Not every bank mails every UPI payment.',
          style: AppText.small,
        ),
        const SizedBox(height: AppSpace.md),
        if (c.connected)
          Row(children: [
            Expanded(child: FilledButton(onPressed: c.busy ? null : c.scan, child: const Text('Check now'))),
            const SizedBox(width: AppSpace.sm),
            OutlinedButton(onPressed: c.busy ? null : c.disconnect, child: const Text('Disconnect')),
          ])
        else
          FilledButton(onPressed: c.busy ? null : c.connect, child: const Text('Connect Gmail')),
      ]),
    );
  }
}

Future<void> _act(BuildContext context, ReconcileController c, Future<void> Function() f, String done) async {
  await f();
  if (context.mounted && c.error == null) toast(context, done);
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
          onPaid: c.busy ? null : () => _act(context, c, () => c.confirmPaid(r), 'Confirmed as paid'),
          onFailed: c.busy ? null : () => _act(context, c, () => c.markFailed(r), 'Removed. Nothing was saved.'),
        ),
      ]),
    );
  }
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

/// One bank mail with no entry: pick a category (money out) or an income source /
/// the person who paid you back (money in), then save. Or ignore it.
class _UnknownCard extends StatefulWidget {
  const _UnknownCard({super.key, required this.ev, required this.c});
  final PaymentEvidence ev;
  final ReconcileController c;

  @override
  State<_UnknownCard> createState() => _UnknownCardState();
}

class _UnknownCardState extends State<_UnknownCard> {
  _InKind _kind = _InKind.income;
  String? _category; // expense category or income source
  ({int? id, String name})? _person;

  UnknownTag? get _tag {
    if (widget.ev.isDebit) return _category == null ? null : AsExpense(_category!);
    if (_kind == _InKind.income) return _category == null ? null : AsIncome(_category!);
    final p = _person;
    return p == null ? null : AsRepayment(personId: p.id, name: p.name);
  }

  @override
  Widget build(BuildContext context) {
    final ev = widget.ev, c = widget.c, tag = _tag;
    return AppCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: Icon(ev.isDebit ? Icons.north_east : Icons.south_west, color: ev.isDebit ? AppColors.expense : AppColors.income),
          title: Text(ev.title),
          subtitle: Text(ev.line),
        ),
        if (!ev.isDebit) ...[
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
        if (ev.isDebit || _kind == _InKind.income)
          LinkField(
            target: LinkTargetX.of(ev.isDebit ? MasterType.expense : MasterType.income),
            value: _category,
            label: ev.isDebit ? 'Category' : 'Income source',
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
              onPressed: c.busy ? null : () => _act(context, c, () => c.ignore(ev), 'Ignored'),
              child: const Text('Ignore'),
            ),
          ),
          const SizedBox(width: AppSpace.sm),
          Expanded(
            flex: 2,
            child: FilledButton(
              onPressed: c.busy || tag == null ? null : () => _act(context, c, () => c.tag(ev, tag), 'Saved'),
              child: const Text('Save'),
            ),
          ),
        ]),
      ]),
    );
  }
}
