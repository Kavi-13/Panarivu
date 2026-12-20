import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../controllers/app_controller.dart';
import '../controllers/backup_controller.dart';
import '../controllers/lock_controller.dart';
import '../controllers/reconcile_controller.dart';
import '../controllers/reminder_controller.dart';
import '../controllers/spend_alert_controller.dart';
import '../controllers/view_models.dart';
import '../core/format.dart';
import '../core/theme.dart';
import '../models/backup.dart';
import 'bank_mail_settings_view.dart';
import 'lock_screen.dart' show outsideApp;
import 'widgets/amount_field.dart';
import 'widgets/common.dart';
import 'widgets/mindset_metric_card.dart' show showPaydayPicker;
import 'widgets/pin_pad.dart';

Future<void> openSettings(BuildContext context) =>
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => const SettingsView()));

/// Appearance, payday and investment goal. Every value is saved on the phone.
class SettingsView extends StatelessWidget {
  const SettingsView({super.key});

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppController>();
    final reminders = context.watch<ReminderController?>();
    final backup = context.watch<BackupController?>();
    final lock = context.watch<LockController?>();
    final alerts = context.watch<SpendAlertController?>();
    final mail = context.watch<ReconcileController?>();
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ScreenList(children: [
        AppCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            CardTitle('Appearance'),
            const SizedBox(height: AppSpace.xs),
            Text('Light is the TechInsight AI look. System follows your phone\'s dark mode.',
                style: AppText.small),
            const SizedBox(height: AppSpace.md),
            SizedBox(
              width: double.infinity,
              child: SegmentedButton<ThemePref>(
                style: segmentedStyle,
                showSelectedIcon: false,
                segments: [
                  for (final p in [ThemePref.light, ThemePref.dark, ThemePref.system])
                    ButtonSegment(
                      value: p,
                      icon: Icon(switch (p) {
                        ThemePref.light => Icons.light_mode_outlined,
                        ThemePref.dark => Icons.dark_mode_outlined,
                        ThemePref.system => Icons.phone_android,
                      }),
                      label: Text(p.label, maxLines: 1, overflow: TextOverflow.ellipsis),
                    ),
                ],
                selected: {app.themePref},
                onSelectionChanged: (s) => app.setThemePref(s.first),
              ),
            ),
          ]),
        ),
        AppCard(
          padding: EdgeInsets.zero,
          child: Column(children: [
            ListTile(
              leading: const Icon(Icons.event_available_outlined),
              title: const Text('Payday'),
              subtitle: const Text('Used to check if you invest before spending'),
              trailing: Text('Day ${app.payday}', style: AppText.num),
              onTap: () async {
                final d = await showPaydayPicker(context, app.payday);
                if (d != null) await app.setPayday(d);
              },
            ),
            Divider(height: 1, color: AppColors.hairline),
            ListTile(
              leading: const Icon(Icons.savings_outlined),
              title: const Text('Monthly investment goal'),
              subtitle: const Text('Pay yourself first, before spending'),
              trailing: Text(app.investGoal > 0 ? inr(app.investGoal) : 'Not set', style: AppText.num),
              onTap: () async {
                final v = await askAmount(context, title: 'Monthly investment goal', current: app.investGoal);
                if (v != null) await app.setInvestGoal(v);
              },
            ),
          ]),
        ),
        _LimitsCard(app: app, alerts: alerts),
        if (mail != null)
          AppCard(
            padding: EdgeInsets.zero,
            child: ListTile(
              leading: const Icon(Icons.mail_outline),
              title: const Text('Bank mail sync'),
              subtitle: Text(mail.enabled ? mail.syncStatus : 'Off'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => openBankMailSettings(context),
            ),
          ),
        if (reminders != null) _ReminderCard(reminders),
        if (backup != null) _BackupCard(backup),
        if (backup != null) _ExcelCard(backup),
        if (lock != null) _LockCard(lock),
      ]),
    );
  }
}

/// Settings → Spending limit and alerts (spec M2, M6).
class _LimitsCard extends StatelessWidget {
  const _LimitsCard({required this.app, required this.alerts});
  final AppController app;
  final SpendAlertController? alerts;

  @override
  Widget build(BuildContext context) {
    final s = app.summary;
    final hasBudgets = s.budgetTotal > 0;
    final a = alerts;
    return AppCard(
      padding: EdgeInsets.zero,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SwitchListTile(
          secondary: const Icon(Icons.auto_awesome_outlined),
          title: const Text('Auto limit from income'),
          subtitle: Text(hasBudgets
              ? 'Off this month: your budgets are the limit.'
              : 'When no budgets are set: income minus investing (at least 20%) and a 10% cash buffer.'
                  '${s.limitIsAuto ? ' This month: ${inr(s.limitTotal)}.' : ''}'),
          value: app.autoLimitOn,
          onChanged: app.setAutoLimit,
        ),
        if (a != null) ...[
          Divider(height: 1, color: AppColors.hairline),
          SwitchListTile(
            secondary: const Icon(Icons.notification_important_outlined),
            title: const Text('Spending alerts'),
            subtitle: const Text('At 50, 75, 90 and 100% of the month\'s limit, and when spending runs ahead of pace. '
                'At most one a day.'),
            value: a.enabled,
            onChanged: a.setEnabled,
          ),
          if (a.enabled && !a.permissionGranted)
            Padding(
              padding: const EdgeInsets.fromLTRB(AppSpace.lg, 0, AppSpace.lg, AppSpace.lg),
              child: Text('Notifications are blocked for Panarivu. Allow them in Android settings to get alerts.',
                  style: AppText.small.copyWith(color: AppColors.warn)),
            ),
        ],
      ]),
    );
  }
}

/// Settings → Download as Excel: the viewed month or everything, saved or shared.
class _ExcelCard extends StatefulWidget {
  const _ExcelCard(this.backup);
  final BackupController backup;
  @override
  State<_ExcelCard> createState() => _ExcelCardState();
}

class _ExcelCardState extends State<_ExcelCard> {
  bool _all = false;

  Future<void> _run(BackupTarget target) async {
    try {
      final ok = await widget.backup.exportExcel(allData: _all, target: target);
      if (ok && mounted) toast(context, target == BackupTarget.save ? 'Excel file saved' : 'Excel file shared');
    } catch (_) {
      if (mounted) toast(context, 'Could not make the Excel file. Try again.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppController>();
    final busy = widget.backup.busy;
    return AppCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        CardTitle('Download as Excel'),
        const SizedBox(height: AppSpace.xs),
        Text('A summary per month, every entry, and spend by category. Opens in Excel, Google Sheets or WPS.',
            style: AppText.small),
        const SizedBox(height: AppSpace.md),
        SizedBox(
          width: double.infinity,
          child: SegmentedButton<bool>(
            style: segmentedStyle,
            showSelectedIcon: false,
            segments: [
              ButtonSegment(value: false, label: Text(monthTitle.format(app.month), maxLines: 1, overflow: TextOverflow.ellipsis)),
              const ButtonSegment(value: true, label: Text('All data')),
            ],
            selected: {_all},
            onSelectionChanged: (v) => setState(() => _all = v.first),
          ),
        ),
        const SizedBox(height: AppSpace.md),
        Row(children: [
          Expanded(
            child: FilledButton.icon(
              onPressed: busy ? null : () => _run(BackupTarget.save),
              icon: const Icon(Icons.download_outlined),
              label: const Text('Download'),
            ),
          ),
          const SizedBox(width: AppSpace.sm),
          Expanded(
            child: OutlinedButton.icon(
              onPressed: busy ? null : () => _run(BackupTarget.share),
              icon: const Icon(Icons.share_outlined),
              label: const Text('Share'),
            ),
          ),
        ]),
      ]),
    );
  }
}

/// Settings → Daily reminder: on/off, time, weekdays, next-morning nudge.
class _ReminderCard extends StatelessWidget {
  final ReminderController reminders;
  const _ReminderCard(this.reminders);

  Future<void> _toggle(BuildContext context, bool on) async {
    final ok = await reminders.setEnabled(on);
    if (!context.mounted) return;
    if (!ok) {
      toast(context, 'Notifications are blocked. Allow them in Android settings.');
    } else if (on && !reminders.batteryTipShown) {
      await _batteryTip(context);
    }
  }

  Future<void> _batteryTip(BuildContext context) async {
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Keep reminders on time'),
        content: const Text('Some phones (Xiaomi, Oppo, Vivo, Realme, Samsung) stop reminders to save battery. '
            'Allow Panarivu to run in background: Settings → Battery → No restrictions.'),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.pop(ctx);
              reminders.openBatterySettings();
            },
            child: const Text('Open settings'),
          ),
          FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('OK')),
        ],
      ),
    );
    await reminders.markBatteryTipShown();
  }

  Future<void> _pickTime(BuildContext context) async {
    final m = reminders.settings.minuteOfDay;
    final t = await showTimePicker(context: context, initialTime: TimeOfDay(hour: m ~/ 60, minute: m % 60));
    if (t != null) await reminders.setTime(t.hour * 60 + t.minute);
  }

  @override
  Widget build(BuildContext context) {
    final s = reminders.settings;
    final next = reminders.nextLabel;
    return AppCard(
      padding: EdgeInsets.zero,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SwitchListTile(
          secondary: const Icon(Icons.notifications_active_outlined),
          title: const Text('Daily reminder'),
          subtitle: const Text("A nudge to log the day's spends. Skipped on days you already logged."),
          value: s.enabled,
          onChanged: (on) => _toggle(context, on),
        ),
        if (s.enabled) ...[
          Divider(height: 1, color: AppColors.hairline),
          ListTile(
            leading: const Icon(Icons.schedule),
            title: const Text('Time'),
            trailing: Text(reminders.timeLabel, style: AppText.num),
            onTap: () => _pickTime(context),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(AppSpace.lg, 0, AppSpace.lg, AppSpace.sm),
            child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
              for (var d = 1; d <= 7; d++)
                FilterChip(
                  label: Text(weekdayLetters[d - 1]),
                  padding: const EdgeInsets.symmetric(horizontal: AppSpace.xs),
                  labelPadding: const EdgeInsets.symmetric(horizontal: AppSpace.xs),
                  tooltip: weekdayNames[d - 1],
                  showCheckmark: false,
                  selected: s.weekdays.contains(d),
                  onSelected: (on) => reminders.setWeekdays(on ? {...s.weekdays, d} : ({...s.weekdays}..remove(d))),
                ),
            ]),
          ),
          Divider(height: 1, color: AppColors.hairline),
          SwitchListTile(
            secondary: const Icon(Icons.wb_sunny_outlined),
            title: const Text('Remind me the next morning if I missed a day'),
            value: s.missedNudge,
            onChanged: reminders.setMissedNudge,
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(AppSpace.lg, 0, AppSpace.lg, AppSpace.lg),
            child: Text(next ?? (s.weekdays.isEmpty ? 'Pick at least one day.' : 'No reminder planned yet.'),
                style: AppText.small),
          ),
        ],
      ]),
    );
  }
}

/// Settings → Backup: download / share a backup file, restore from one.
class _BackupCard extends StatelessWidget {
  final BackupController backup;
  const _BackupCard(this.backup);

  Future<void> _export(BuildContext context, BackupTarget target) => downloadBackup(context, backup, target);

  Future<void> _restore(BuildContext context) async {
    final choice = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: Icon(Icons.warning_amber_rounded, color: AppColors.warn),
        title: const Text('Restore from a backup?'),
        content: const Text('Restoring REPLACES ALL data on this phone (entries, people, categories, budgets) '
            'with the backup file. This cannot be undone.\n\n'
            'Download a backup of your current data first, in case you need it again.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(ctx, 'backup'), child: const Text('Download backup first')),
          FilledButton(onPressed: () => Navigator.pop(ctx, 'pick'), child: const Text('Choose file')),
        ],
      ),
    );
    if (!context.mounted || choice == null) return;
    if (choice == 'backup') return _export(context, BackupTarget.save);

    final RestorePreview? preview;
    try {
      preview = await outsideApp(context, backup.pickRestore);
    } on BackupError catch (e) {
      if (context.mounted) await _message(context, 'Can\'t restore this file', e.message);
      return;
    } catch (e) {
      if (context.mounted) await _message(context, 'Can\'t restore this file', 'The file could not be read ($e).');
      return;
    }
    if (preview == null || !context.mounted) return;

    final range = preview.dateRange;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Replace all data?'),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('This backup has:', style: AppText.body),
          const SizedBox(height: AppSpace.sm),
          for (final (label, n) in [
            ('Entries', preview!.entries),
            ('People', preview.people),
            ('Categories, sources & types', preview.categories),
            ('Monthly budgets', preview.budgets),
          ])
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Row(children: [
                Expanded(child: Text(label, style: AppText.body)),
                Text('$n', style: AppText.num),
              ]),
            ),
          const SizedBox(height: AppSpace.sm),
          if (range != null) Text(range, style: AppText.small),
          Text('Backup made ${preview.exportedLabel}', style: AppText.small),
          const SizedBox(height: AppSpace.md),
          Text('Everything on this phone now will be replaced.',
              style: AppText.small.copyWith(color: AppColors.expense, fontWeight: FontWeight.w600)),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.expense, foregroundColor: AppColors.onPrimary),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Replace all data'),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    try {
      await backup.restore(preview);
      if (context.mounted) toast(context, 'Restored ${preview.entries} entries.');
    } catch (e) {
      if (context.mounted) await _message(context, 'Restore failed', 'Nothing was changed. ($e)');
    }
  }

  static Future<void> _message(BuildContext context, String title, String body) => showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(title),
          content: Text(body),
          actions: [FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('OK'))],
        ),
      );

  @override
  Widget build(BuildContext context) {
    final busy = backup.busy;
    return AppCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        CardTitle('Backup', trailing: Text('Last backup: ${backup.lastBackupLabel}', style: AppText.small)),
        const SizedBox(height: AppSpace.xs),
        Text('One file with all your entries, people, categories, budgets and settings. '
            'Save it to Drive or Files to move to a new phone or recover after a reset.',
            style: AppText.small),
        const SizedBox(height: AppSpace.md),
        FilledButton.icon(
          onPressed: busy ? null : () => _export(context, BackupTarget.save),
          icon: const Icon(Icons.download),
          label: const Text('Download backup'),
        ),
        const SizedBox(height: AppSpace.sm),
        Row(children: [
          Expanded(
            child: OutlinedButton.icon(
              onPressed: busy ? null : () => _export(context, BackupTarget.share),
              icon: const Icon(Icons.share_outlined, size: 18),
              label: const Text('Share'),
            ),
          ),
          const SizedBox(width: AppSpace.sm),
          Expanded(
            child: OutlinedButton.icon(
              onPressed: busy ? null : () => _restore(context),
              icon: const Icon(Icons.restore, size: 18),
              label: const Text('Restore', maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
          ),
        ]),
        const SizedBox(height: AppSpace.md),
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(Icons.lock_open_outlined, size: 16, color: AppColors.muted),
          const SizedBox(width: AppSpace.sm),
          Expanded(
            child: Text('The file is not encrypted. Anyone who opens it can read your money data, '
                'so store it somewhere private.', style: AppText.label),
          ),
        ]),
      ]),
    );
  }
}

/// Settings → App lock: PIN on/off, fingerprint, when to lock, change PIN.
class _LockCard extends StatelessWidget {
  final LockController lock;
  const _LockCard(this.lock);

  /// Asks for a new PIN twice. Returns it, or null if the user backed out.
  static Future<String?> _newPin(BuildContext context) async {
    final first = await askPin(context, title: 'Set a PIN', message: 'Choose a 4–6 digit PIN to open Panarivu.');
    if (first == null || !context.mounted) return null;
    return askPin(context,
        title: 'Confirm PIN',
        message: 'Enter the same PIN again.',
        length: first.length,
        check: (p) async => p == first ? null : "PINs don't match. Try again.");
  }

  /// Checks the current PIN (wrong tries count towards the cooldown).
  Future<String?> _checkCurrent(String pin) async => switch (await lock.verifyPin(pin)) {
        PinCheck.ok => null,
        PinCheck.coolingDown => 'Too many wrong tries. Wait ${lock.cooldownLeft.inSeconds + 1} s.',
        PinCheck.wrong => lock.coolingDown ? 'Too many wrong tries. Wait 30 s.' : 'Wrong PIN',
      };

  Future<void> _toggle(BuildContext context, bool on) async {
    if (on) {
      final pin = await _newPin(context);
      if (pin == null) return;
      final err = await lock.setPin(pin, confirm: pin);
      if (context.mounted) toast(context, err ?? 'App lock is on.');
    } else {
      await askPin(context,
          title: 'Turn off app lock',
          message: 'Enter your PIN.',
          length: lock.pinLength,
          check: (p) async => await lock.disable(p)
              ? null
              : (lock.coolingDown ? 'Too many wrong tries. Wait 30 s.' : 'Wrong PIN'));
    }
  }

  Future<void> _changePin(BuildContext context) async {
    final current =
        await askPin(context, title: 'Change PIN', message: 'Enter your current PIN.', length: lock.pinLength, check: _checkCurrent);
    if (current == null || !context.mounted) return;
    final pin = await _newPin(context);
    if (pin == null) return;
    final err = await lock.setPin(pin, confirm: pin, currentPin: current);
    if (context.mounted) toast(context, err ?? 'PIN changed.');
  }

  Future<void> _biometrics(BuildContext context, bool on) async {
    final ok = await lock.setBiometricsEnabled(on);
    if (!ok && on && context.mounted) toast(context, 'Fingerprint was not confirmed.');
  }

  Future<void> _pickLockAfter(BuildContext context) async {
    final v = await showDialog<LockAfter>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('Lock after leaving the app'),
        children: [
          for (final a in LockAfter.values)
            ListTile(
              title: Text(a.label),
              trailing: a == lock.lockAfter ? Icon(Icons.check, color: AppColors.primary) : null,
              onTap: () => Navigator.pop(ctx, a),
            ),
        ],
      ),
    );
    if (v != null) await lock.setLockAfter(v);
  }

  @override
  Widget build(BuildContext context) {
    return AppCard(
      padding: EdgeInsets.zero,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SwitchListTile(
          secondary: const Icon(Icons.lock_outline),
          title: const Text('App lock'),
          subtitle: const Text('Ask for a PIN when you open the app'),
          value: lock.enabled,
          onChanged: (on) => _toggle(context, on),
        ),
        if (lock.enabled) ...[
          if (lock.biometricsAvailable) ...[
            Divider(height: 1, color: AppColors.hairline),
            SwitchListTile(
              secondary: const Icon(Icons.fingerprint),
              title: const Text('Unlock with fingerprint'),
              value: lock.biometricsEnabled,
              onChanged: (on) => _biometrics(context, on),
            ),
          ],
          Divider(height: 1, color: AppColors.hairline),
          ListTile(
            leading: const Icon(Icons.timer_outlined),
            title: const Text('Lock after'),
            trailing: Text(lock.lockAfter.short, style: AppText.num),
            onTap: () => _pickLockAfter(context),
          ),
          Divider(height: 1, color: AppColors.hairline),
          ListTile(
            leading: const Icon(Icons.password),
            title: const Text('Change PIN'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => _changePin(context),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(AppSpace.lg, 0, AppSpace.lg, AppSpace.lg),
            child: Text('Forgot your PIN? The only way back in is clearing the app\'s data in Android settings, '
                'which deletes everything. Download a backup first.', style: AppText.small),
          ),
        ],
        const _AboutCard(),
      ]),
    );
  }
}

/// The app, who made it and who owns it.
class _AboutCard extends StatelessWidget {
  const _AboutCard();

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return AppCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        // the logo carries the Tamil name and "Intelligent Finance Tracker · by TechInsight AI"
        Image.asset(dark ? 'assets/brand/logo_h_dark.png' : 'assets/brand/logo_h.png', height: 96, semanticLabel: 'Panarivu, Intelligent Finance Tracker'),
        const SizedBox(height: AppSpace.md),
        Row(children: [
          Image.asset('assets/brand/ta_mark.png', width: 36, height: 36, semanticLabel: 'TechInsight AI logo'),
          const SizedBox(width: AppSpace.sm),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Made by TechInsight AI', style: AppText.body.copyWith(color: AppColors.text)),
              Text('Your data stays on this phone.', style: AppText.small),
            ]),
          ),
        ]),
        const SizedBox(height: AppSpace.md),
        Text('© 2026 Kaviraj P R and TechInsight AI. All rights reserved.', style: AppText.small),
      ]),
    );
  }
}

/// Saves (or shares) a backup file and says how it went. Used by Settings and the Home nudge.
Future<void> downloadBackup(BuildContext context, BackupController backup, [BackupTarget target = BackupTarget.save]) async {
  try {
    final ok = await outsideApp(context, () => backup.exportBackup(target: target));
    if (context.mounted && ok) toast(context, 'Backup saved. Keep the file somewhere private.');
  } catch (e) {
    if (context.mounted) toast(context, 'Could not save the backup: $e');
  }
}
