import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../controllers/reconcile_controller.dart';
import '../controllers/view_models.dart';
import '../core/format.dart';
import '../core/theme.dart';
import 'widgets/common.dart';

Future<void> openBankMailSettings(BuildContext context) =>
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => const BankMailSettingsView()));

/// Settings → Bank mail sync: on/off, Gmail account, sender mail IDs, self transfer
/// names / UPI IDs, "Sync from" date and the last sync.
class BankMailSettingsView extends StatefulWidget {
  const BankMailSettingsView({super.key});

  @override
  State<BankMailSettingsView> createState() => _BankMailSettingsViewState();
}

class _BankMailSettingsViewState extends State<BankMailSettingsView> {
  late final TextEditingController _senders, _self;

  @override
  void initState() {
    super.initState();
    final c = context.read<ReconcileController>();
    _senders = TextEditingController(text: c.senders.join(', '));
    _self = TextEditingController(text: c.self.join(', '));
  }

  @override
  void dispose() {
    _senders.dispose();
    _self.dispose();
    super.dispose();
  }

  Future<void> _save(Future<bool> Function() f, String done) async {
    if (await f() && mounted) toast(context, done);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.watch<ReconcileController>();
    final on = c.enabled;
    if (_senders.text.isEmpty && c.senders.isNotEmpty) _senders.text = c.senders.join(', '); // filled on first switch-on
    return Scaffold(
      appBar: AppBar(title: const Text('Bank mail sync')),
      body: ScreenList(children: [
        AppCard(
          padding: EdgeInsets.zero,
          child: Column(children: [
            SwitchListTile(
              secondary: const Icon(Icons.mail_outline),
              title: const Text('Bank mail sync'),
              subtitle: Text(!c.available
                  ? 'Not set up in this build.'
                  : 'Reads your bank\'s alert mails in Gmail on this phone (read-only) to confirm UPI payments and catch ones you didn\'t log.'),
              value: on,
              onChanged: c.available && !c.busy ? (v) => _save(() => c.setEnabled(v), v ? 'Bank mail sync is on' : 'Bank mail sync is off') : null,
            ),
            if (on) ...[
              Divider(height: 1, color: AppColors.hairline),
              ListTile(
                leading: const Icon(Icons.account_circle_outlined),
                title: Text(c.connected ? c.account! : 'Gmail not connected'),
                trailing: c.connected
                    ? TextButton(onPressed: c.busy ? null : c.disconnect, child: const Text('Disconnect'))
                    : FilledButton(onPressed: c.busy ? null : c.connect, style: AppButtons.compactFilled, child: const Text('Connect')),
              ),
            ],
          ]),
        ),
        if (c.error != null) Text(c.error!, style: AppText.small.copyWith(color: AppColors.expense)),
        if (on) ...[
          AppCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              CardTitle('Sender mail IDs'),
              const SizedBox(height: AppSpace.xs),
              Text('Only mail from these addresses is read. Separate with commas.', style: AppText.small),
              const SizedBox(height: AppSpace.sm),
              TextField(
                controller: _senders,
                keyboardType: TextInputType.emailAddress,
                decoration: const InputDecoration(hintText: 'alerts@hdfcbank.bank.in'),
              ),
              const SizedBox(height: AppSpace.sm),
              Align(
                alignment: Alignment.centerRight,
                child: FilledButton(
                  onPressed: c.busy ? null : () => _save(() => c.saveSenders(_senders.text), 'Senders saved'),
                  child: const Text('Save senders'),
                ),
              ),
            ]),
          ),
          AppCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              CardTitle('Self transfers'),
              const SizedBox(height: AppSpace.xs),
              Text('Your own names (exactly as the bank writes them) and UPI IDs, separated by commas. Mails to or from them are skipped, '
                  'so moving money between your accounts is not counted as income or spending.', style: AppText.small),
              const SizedBox(height: AppSpace.sm),
              TextField(controller: _self, decoration: const InputDecoration(hintText: 'Your name as the bank writes it, you@okaxis')),
              const SizedBox(height: AppSpace.sm),
              Align(
                alignment: Alignment.centerRight,
                child: FilledButton(
                  onPressed: c.busy ? null : () => _save(() => c.saveSelf(_self.text), 'Self transfers saved'),
                  child: const Text('Save'),
                ),
              ),
            ]),
          ),
          AppCard(
            padding: EdgeInsets.zero,
            child: Column(children: [
              ListTile(
                leading: const Icon(Icons.event_outlined),
                title: const Text('Sync from'),
                subtitle: Text('Mail before this date is never read. Up to 3 months back '
                    '(from ${dayShort.format(c.earliestSyncFrom)}).'),
                trailing: Text(c.syncFrom == null ? 'Not set' : dayShort.format(c.syncFromShown), style: AppText.num),
                onTap: c.busy
                    ? null
                    : () async {
                        final d = await showDatePicker(
                          context: context,
                          initialDate: c.syncFromShown,
                          firstDate: c.earliestSyncFrom,
                          lastDate: c.today,
                        );
                        if (d != null) await _save(() => c.setSyncFrom(d), 'Syncing from ${dayShort.format(d)}');
                      },
              ),
              Divider(height: 1, color: AppColors.hairline),
              ListTile(
                leading: c.busy ? const SmallSpinner() : const Icon(Icons.sync),
                title: Text(c.syncStatus),
                trailing: TextButton(
                  onPressed: c.canSync && !c.busy ? () => _save(c.scan, 'Synced') : null,
                  child: const Text('Sync now'),
                ),
              ),
            ]),
          ),
        ],
      ]),
    );
  }
}
