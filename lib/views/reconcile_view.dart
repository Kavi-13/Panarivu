import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../controllers/reconcile_controller.dart';
import '../core/format.dart';
import '../core/theme.dart';
import '../models/reconcile/reconciler.dart';
import 'widgets/common.dart';

Future<void> openReconcile(BuildContext context) {
  final c = context.read<ReconcileController?>();
  if (c != null && c.connected && !c.busy) c.scan();
  return Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ReconcileView()));
}

/// Pending payments checked against payment mails in Gmail: sure matches are
/// confirmed automatically, the rest wait for one tap.
class ReconcileView extends StatelessWidget {
  const ReconcileView({super.key});

  @override
  Widget build(BuildContext context) {
    final c = context.watch<ReconcileController>();
    final open = c.open;
    return Scaffold(
      appBar: AppBar(title: const Text('Reconcile payments')),
      body: ScreenList(
        onRefresh: c.connected ? c.scan : null,
        children: [
          _GmailCard(c: c),
          if (c.error != null) Text(c.error!, style: AppText.small.copyWith(color: AppColors.expense)),
          if (c.autoConfirmed.isNotEmpty)
            AppCard(
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                CardTitle('Confirmed from Gmail'),
                for (final r in c.autoConfirmed.take(5))
                  _Row(r: r, icon: Icons.check_circle, color: AppColors.income, line: _evidenceLine(r)),
              ]),
            ),
          if (open.isEmpty && !c.busy) const EmptyNote('No payments waiting for confirmation.'),
          for (final r in open) _ResultCard(r: r, c: c),
        ],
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
              ? 'Bank and UPI payment mails are read on this phone only, to match pending payments. '
                  'Nothing is stored or sent anywhere.${c.lastScan == null ? '' : ' Last checked ${timeShort.format(c.lastScan!)}.'}'
              : 'Panarivu reads payment alerts from your bank on this phone (read-only) and confirms payments that match '
                  'by amount, time and payee. Not every bank emails every UPI payment.',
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

class _ResultCard extends StatelessWidget {
  const _ResultCard({required this.r, required this.c});
  final ReconcileResult r;
  final ReconcileController c;

  @override
  Widget build(BuildContext context) {
    final (icon, color, hint) = switch (r.verdict) {
      Verdict.confirmPaid => (Icons.task_alt, AppColors.income, 'A payment mail matches the amount and time.'),
      Verdict.looksFailed => (Icons.error_outline, AppColors.expense, 'A mail says this payment failed.'),
      _ => (Icons.schedule, AppColors.warn, c.connected ? 'No matching mail yet.' : 'Did it go through?'),
    };
    Future<void> act(Future<void> Function() f, String done) async {
      await f();
      if (context.mounted && c.error == null) toast(context, done);
    }

    return AppCard(
      highlight: r.verdict != Verdict.noEvidence,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _Row(r: r, icon: icon, color: color, line: r.evidence == null ? hint : '$hint ${_evidenceLine(r)}'),
        const SizedBox(height: AppSpace.sm),
        Row(children: [
          Expanded(
            child: (r.verdict == Verdict.looksFailed ? OutlinedButton.new : FilledButton.new)(
              onPressed: c.busy ? null : () => act(() => c.confirmPaid(r), 'Confirmed as paid'),
              child: const Text('It was paid'),
            ),
          ),
          const SizedBox(width: AppSpace.sm),
          Expanded(
            child: (r.verdict == Verdict.looksFailed ? FilledButton.new : OutlinedButton.new)(
              onPressed: c.busy ? null : () => act(() => c.markFailed(r), 'Removed. Nothing was saved.'),
              style: ButtonStyle(foregroundColor: r.verdict == Verdict.looksFailed ? null : WidgetStatePropertyAll(AppColors.expense)),
              child: const Text('It failed'),
            ),
          ),
        ]),
      ]),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({required this.r, required this.icon, required this.color, required this.line});
  final ReconcileResult r;
  final IconData icon;
  final Color color;
  final String line;

  @override
  Widget build(BuildContext context) {
    final p = r.payment;
    final when = p.paidAt != null ? '${dayShort.format(p.paidAt!)}, ${timeShort.format(p.paidAt!)}' : dayShort.format(p.day);
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Icon(icon, color: color),
      title: Text('${p.payee ?? 'Payment'} · ${inr(p.totalPaise)}'),
      subtitle: Text('$when\n$line'),
      isThreeLine: true,
    );
  }
}

String _evidenceLine(ReconcileResult r) {
  final ev = r.evidence;
  if (ev == null) return '';
  final who = ev.payee ?? ev.vpa;
  return 'Mail at ${timeShort.format(ev.at)}${who == null ? '' : ' · $who'}${ev.upiRef == null ? '' : ' · ref ${ev.upiRef}'}';
}
