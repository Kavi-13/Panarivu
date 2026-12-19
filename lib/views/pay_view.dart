import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:provider/provider.dart';

import '../controllers/app_controller.dart';
import '../controllers/link_options.dart';
import '../controllers/pay_controller.dart';
import '../core/format.dart';
import '../core/theme.dart';
import '../data/qr_images.dart';
import '../data/upi_launcher.dart';
import '../models/entry.dart';
import '../models/upi.dart';
import 'widgets/amount_field.dart';
import 'widgets/common.dart';
import 'widgets/link_field.dart';
import 'widgets/split_editor.dart';

/// Opens Pay & log. [upi] and [images] are swappable for tests and screenshots.
Future<void> openPay(BuildContext context, {UpiLauncher? upi, QrImages? images, bool scanner = true}) async {
  final app = context.read<AppController>();
  // Payments are saved on today: load this month so the flow can find them again.
  await app.showMonthOf(app.today);
  if (!context.mounted) return;
  await Navigator.of(context).push(MaterialPageRoute(
    builder: (_) => ChangeNotifierProvider(
      create: (_) => PayController(app, upi ?? DeviceUpiLauncher(), images ?? CacheQrImages())..loadApps(),
      child: PayView(scanner: scanner),
    ),
  ));
}

class PayView extends StatelessWidget {
  final bool scanner;
  const PayView({super.key, this.scanner = true});

  @override
  Widget build(BuildContext context) {
    final c = context.watch<PayController>();
    if (c.stage == PayStage.closed) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!context.mounted) return;
        toast(context, c.message ?? 'Saved as pending');
        Navigator.of(context).pop();
      });
    }
    return PopScope(
      canPop: c.stage != PayStage.paying && c.stage != PayStage.ask,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && c.stage == PayStage.details) c.back();
      },
      child: switch (c.stage) {
        PayStage.pick => _PickPayee(scanner: scanner),
        PayStage.details => const _Details(),
        PayStage.paying || PayStage.closed => const _Waiting(),
        PayStage.paid => const _Paid(),
        PayStage.ask => const _Ask(),
      },
    );
  }
}

// ---------- 1 · scan or pick ----------

class _PickPayee extends StatelessWidget {
  final bool scanner;
  const _PickPayee({required this.scanner});

  Future<void> _enterUpiId(BuildContext context, PayController c) async {
    final id = TextEditingController(), name = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Pay a UPI ID'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: id, autofocus: true, keyboardType: TextInputType.emailAddress, decoration: const InputDecoration(labelText: 'UPI ID', hintText: 'name@bank')),
          const SizedBox(height: AppSpace.md),
          TextField(controller: name, decoration: const InputDecoration(labelText: 'Name (optional)')),
          const SizedBox(height: AppSpace.md),
          Text('A person’s UPI ID can be declined by the UPI app’s safety checks. Shop QR codes work best.', style: AppText.small),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Next')),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    if (!UpiPayee.validVpa(id.text)) {
      toast(context, 'That doesn’t look like a UPI ID (name@bank)');
      return;
    }
    c.choose(UpiPayee.manual(id.text, name.text));
  }

  @override
  Widget build(BuildContext context) {
    final c = context.read<PayController>();
    final recent = context.watch<AppController>().recentPayees;
    return Scaffold(
      appBar: AppBar(title: const Text('Pay & log')),
      body: ListView(padding: AppSpace.page.copyWith(bottom: 24), children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(20),
          child: SizedBox(
            height: 300,
            child: scanner
                ? Stack(fit: StackFit.expand, children: [
                    MobileScanner(
                      onDetect: (capture) {
                        for (final b in capture.barcodes) {
                          final raw = b.rawValue;
                          if (raw != null && c.scanned(raw)) return;
                        }
                      },
                      errorBuilder: (context, error) => const _ScannerNote('Camera not available. Allow camera access in Android settings, or pick a payee below.'),
                    ),
                    const _ScanFrame(),
                  ])
                : const _ScannerNote('Point at the shop’s UPI QR'),
          ),
        ),
        const SizedBox(height: AppSpace.lg),
        if (recent.isNotEmpty) ...[
          Padding(padding: const EdgeInsets.only(left: 4, bottom: AppSpace.sm), child: Text('Recent payees', style: AppText.label)),
          AppCard(
            padding: const EdgeInsets.symmetric(horizontal: AppSpace.lg, vertical: AppSpace.xs),
            child: Column(children: [
              for (final r in recent.take(6))
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Avatar(initialsOf(r.payee.name)),
                  title: Text(r.payee.name),
                  subtitle: Text('${r.payee.vpa} · last ${inr(r.lastPaise)}', overflow: TextOverflow.ellipsis),
                  trailing: r.category == null ? null : Text(r.category!, style: AppText.small),
                  onTap: () => c.choose(r.payee, category: r.category),
                ),
            ]),
          ),
          const SizedBox(height: AppSpace.md),
        ],
        OutlinedButton.icon(
          onPressed: () => _enterUpiId(context, c),
          icon: const Icon(Icons.alternate_email),
          label: const Text('Enter UPI ID instead'),
        ),
      ]),
    );
  }
}

class _ScanFrame extends StatelessWidget {
  const _ScanFrame();
  @override
  Widget build(BuildContext context) => IgnorePointer(
        child: Center(
          child: Container(
            width: 210,
            height: 210,
            decoration: BoxDecoration(border: Border.all(color: Brand.cyan, width: 3), borderRadius: BorderRadius.circular(16)),
          ),
        ),
      );
}

class _ScannerNote extends StatelessWidget {
  final String text;
  const _ScannerNote(this.text);
  @override
  Widget build(BuildContext context) => ColoredBox(
        color: const Color(0xFF14181D),
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(AppSpace.xl),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              const Icon(Icons.qr_code_scanner, color: Color(0xFF1BADD6), size: 48),
              const SizedBox(height: AppSpace.md),
              Text(text, textAlign: TextAlign.center, style: const TextStyle(color: Color(0xFFD3DAE1))),
            ]),
          ),
        ),
      );
}

// ---------- 2 · amount, category, note, split ----------

class _Details extends StatelessWidget {
  const _Details();

  Future<void> _otherApp(BuildContext context, PayController c) async {
    final apps = c.apps;
    if (apps.isEmpty) return c.pay();
    final pkg = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
          const ListTile(title: Text('Pay with')),
          for (final a in apps)
            ListTile(
              leading: const Icon(Icons.account_balance_wallet_outlined),
              title: Text(a.name),
              subtitle: Text(a.takesImage ? 'QR opens straight in the app' : 'Opens the app: Scan → Gallery → newest QR'),
              trailing: a.package == c.defaultApp?.package ? Icon(Icons.check, color: AppColors.accent) : null,
              onTap: () => Navigator.pop(ctx, a.package),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: Text('The app you pick is remembered for next time.', style: AppText.small),
          ),
        ])),
      ),
    );
    if (pkg != null) await c.pay(package: pkg);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.watch<PayController>();
    final app = context.watch<AppController>();
    final p = c.payee!;
    final cat = c.category;
    final budget = cat == null ? null : app.summary.budgetOf(cat);
    final upiApp = c.defaultApp;
    final problem = c.problem;
    final msg = c.message;
    if (msg != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (context.mounted && c.message == msg) {
          toast(context, msg);
          c.message = null;
        }
      });
    }
    return Scaffold(
      appBar: AppBar(
        leading: BackButton(onPressed: c.back),
        title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(p.name, overflow: TextOverflow.ellipsis),
          Text(p.vpa, style: AppText.small, overflow: TextOverflow.ellipsis),
        ]),
      ),
      body: ListView(padding: AppSpace.page.copyWith(bottom: 24), children: [
        AppCard(
          child: c.amountFixed
              ? Column(children: [
                  Text('Amount (set by the QR)', style: AppText.small),
                  Text(inr(c.amount!), style: AppText.cardTitle.copyWith(fontSize: 36)),
                ])
              : AmountField(initial: c.amountText, onChanged: c.setAmount, autofocus: true),
        ),
        const SizedBox(height: AppSpace.md),
        LinkField(
          target: LinkTarget.expenseCategory,
          label: 'Category',
          value: cat,
          subtitle: cat == null
              ? null
              : budget == null || budget.limit == 0
                  ? 'No limit set'
                  : '${inr(budget.spent)} of ${inr(budget.limit)}${app.lastCategoryFor(p.vpa) == cat ? ' · used last time' : ''}',
          hint: 'Pick a category',
          onSelected: (o) => c.setCategory(o.title),
        ),
        const SizedBox(height: AppSpace.md),
        TextFormField(
          initialValue: c.note,
          decoration: const InputDecoration(labelText: 'Note', hintText: 'e.g. Team dinner'),
          onChanged: c.setNote,
        ),
        const SizedBox(height: AppSpace.md),
        AppCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Split this payment'),
              subtitle: const Text('Others’ shares become “owes you”'),
              value: c.splitOn,
              onChanged: c.toggleSplit,
            ),
            if (c.splitOn)
              SplitEditor(draft: c.split, totalPaise: c.amount, category: cat ?? 'pick a category', onChanged: () => c.toggleSplit(true)),
          ]),
        ),
        const SizedBox(height: AppSpace.lg),
        FilledButton(
          onPressed: problem == null ? () => _payTapped(context, c, upiApp?.name) : null,
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(54)),
          child: Text(problem ?? 'Pay ${inr(c.amount ?? 0)} with ${upiApp?.name ?? 'UPI app'}'),
        ),
        const SizedBox(height: AppSpace.sm),
        Row(children: [
          Expanded(
              child: Text(
                  [
                    c.viaGallery
                        ? 'Opens ${upiApp?.name ?? 'your UPI app'}: tap Scan → Gallery → the newest QR.'
                        : 'Opens ${upiApp?.name ?? 'your UPI app'} with a payment QR.',
                    if (c.typeAmountInApp) 'Type ${inr(c.amount ?? 0)} there (shop QR).',
                    'Pay, then come back.',
                  ].join(' '),
                  style: AppText.small)),
          TextButton(onPressed: problem == null ? () => _otherApp(context, c) : null, child: const Text('Other UPI app')),
        ]),
      ]),
    );
  }
}

class _Waiting extends StatelessWidget {
  const _Waiting();
  @override
  Widget build(BuildContext context) => Scaffold(
        body: Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const CircularProgressIndicator(),
            const SizedBox(height: AppSpace.lg),
            Text('Finish the payment in the UPI app', style: AppText.body.copyWith(color: AppColors.text)),
          ]),
        ),
      );
}

// ---------- 3 · paid ----------

class _Paid extends StatelessWidget {
  const _Paid();

  static Widget _line(String label, String amount, Color? color) => Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpace.xs),
        child: Row(children: [
          Expanded(child: Text(label, style: AppText.body)),
          Text(amount, style: color == null ? AppText.num : AppText.num.copyWith(color: color)),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final c = context.watch<PayController>();
    final app = context.watch<AppController>();
    final saved = c.saved;
    final expense = saved.where((e) => e.kind == EntryKind.expense).firstOrNull;
    final shares = saved.where((e) => e.kind == EntryKind.lent).toList();
    final total = c.savedTotal;
    final budget = c.category == null ? null : app.summary.budgetOf(c.category!);
    final ref = saved.firstOrNull?.upiRef;
    return Scaffold(
      body: SafeArea(
        child: ListView(padding: const EdgeInsets.fromLTRB(16, 32, 16, 24), children: [
          Center(child: CircleAvatar(radius: 36, backgroundColor: AppColors.income, child: const Icon(Icons.check, color: Colors.white, size: 38))),
          const SizedBox(height: AppSpace.md),
          Text('Paid ${inr(total)}', textAlign: TextAlign.center, style: AppText.cardTitle.copyWith(fontSize: 26)),
          Text('to ${c.payee?.name ?? ''}', textAlign: TextAlign.center, style: AppText.small),
          if (ref != null && !ref.startsWith('BT')) Text('UPI ref $ref', textAlign: TextAlign.center, style: AppText.small),
          const SizedBox(height: AppSpace.lg),
          AppCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              const CardTitle('Saved to your book'),
              if (expense != null) _line('Expense · ${expense.category}', inr(expense.amountPaise), null),
              for (final s in shares) _line('${app.personById(s.personId)?.name ?? 'Someone'} owes you', inr(s.amountPaise), AppColors.income),
            ]),
          ),
          if (budget != null && budget.limit > 0) ...[
            const SizedBox(height: AppSpace.md),
            AppCard(child: Text('${c.category} now ${inr(budget.spent)} of ${inr(budget.limit)}', style: AppText.body)),
          ],
          const SizedBox(height: AppSpace.xl),
          Row(children: [
            Expanded(
              child: OutlinedButton(
                onPressed: c.busy
                    ? null
                    : () async {
                  await c.undo();
                  if (context.mounted) {
                    toast(context, 'Removed from your book. The UPI payment itself is not reversed.');
                    Navigator.of(context).pop();
                  }
                },
                child: const Text('Undo'),
              ),
            ),
            const SizedBox(width: AppSpace.md),
            Expanded(flex: 2, child: FilledButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Done'))),
          ]),
        ]),
      ),
    );
  }
}

// ---------- 4 · did it go through? ----------

class _Ask extends StatelessWidget {
  const _Ask();

  @override
  Widget build(BuildContext context) {
    final c = context.watch<PayController>();
    final on = !c.busy;
    return Scaffold(
      body: SafeArea(
        child: ListView(padding: const EdgeInsets.fromLTRB(16, 48, 16, 24), children: [
          Center(child: CircleAvatar(radius: 36, backgroundColor: AppColors.warn.withValues(alpha: .15), child: Icon(Icons.schedule, color: AppColors.warn, size: 36))),
          const SizedBox(height: AppSpace.md),
          Text('Did the payment go through?', textAlign: TextAlign.center, style: AppText.cardTitle.copyWith(fontSize: 22)),
          const SizedBox(height: AppSpace.sm),
          Text('${inr(c.amount ?? 0)} to ${c.payee?.name ?? 'the payee'}. The UPI app doesn’t tell us the result, so check it there or in your bank SMS.',
              textAlign: TextAlign.center, style: AppText.body),
          const SizedBox(height: AppSpace.xl),
          FilledButton(onPressed: on ? () => c.answer(true) : null, style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(54)), child: const Text('Yes, it was paid')),
          const SizedBox(height: AppSpace.sm),
          OutlinedButton(onPressed: on ? () => c.answer(false) : null, style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(54)), child: const Text('No, it failed')),
          TextButton(onPressed: on ? () => c.answer(null) : null, child: const Text('Not sure: save as pending')),
          const SizedBox(height: AppSpace.md),
          Text('“Not sure” keeps it on Home as pending, counted as spent, until you confirm it.', textAlign: TextAlign.center, style: AppText.small),
        ]),
      ),
    );
  }
}

/// Gallery-route apps (Paytm, PhonePe on some phones) refuse a shared QR image, so they open
/// on their home screen. Say the three steps first, so the user knows what to tap there.
Future<void> _payTapped(BuildContext context, PayController c, String? appName) async {
  if (c.viaGallery) {
    final app = appName ?? 'your UPI app';
    final go = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('In $app, scan the QR from your gallery'),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('$app doesn\'t take the QR directly. We save it to your gallery, then open $app.', style: AppText.body),
          const SizedBox(height: AppSpace.md),
          Text('1. Tap Scan QR', style: AppText.rowLabel),
          Text('2. Tap the gallery icon', style: AppText.rowLabel),
          Text('3. Pick the newest QR (Panarivu folder)', style: AppText.rowLabel),
          const SizedBox(height: AppSpace.md),
          Text('Pay, then come back. The QR is deleted from your gallery afterwards.', style: AppText.small),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text('Open $app')),
        ],
      ),
    );
    if (go != true) return;
  }
  await c.pay();
}
