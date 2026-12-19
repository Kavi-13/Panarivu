import 'package:flutter/foundation.dart';

import '../core/format.dart';
import '../data/reminder_scheduler.dart';
import '../data/repository.dart';
import '../models/month_money.dart';
import 'app_controller.dart';

/// Spending alerts (spec M6): after the data changes, asks [SpendAlerts.check]
/// whether a threshold or the pace alert is due, records it and shows it.
/// The app is offline, so alerts are checked when entries change, never in the background.
class SpendAlertController extends ChangeNotifier {
  final AppController app;
  final ReminderScheduler scheduler;

  SpendAlertController(this.app, this.scheduler);

  /// Notification ids kept apart from the daily reminder's.
  static const alertId = 7101;

  bool enabled = true;

  /// False when alerts are on but Android blocks notifications.
  bool permissionGranted = true;

  bool _loaded = false;
  bool _checking = false;
  bool _again = false;
  bool _disposed = false;

  Future<void> init() async {
    enabled = await app.repo.getInt(SettingKeys.spendAlerts, fallback: 1) == 1;
    if (enabled) permissionGranted = await scheduler.hasPermission();
    _loaded = true;
    app.addListener(_onAppChanged);
    await check();
    _notify();
  }

  void _onAppChanged() {
    if (!app.loading && app.hasData) check();
  }

  /// Turns alerts on (asking for notification permission) or off.
  Future<void> setEnabled(bool on) async {
    await app.repo.setInt(SettingKeys.spendAlerts, on ? 1 : 0);
    enabled = on;
    if (on) {
      permissionGranted = await scheduler.requestPermission();
      await check();
    }
    _notify();
  }

  /// Re-reads permission when the app comes back (it may have been allowed in settings).
  Future<void> onResume() async {
    if (_loaded && enabled) {
      permissionGranted = await scheduler.hasPermission();
      _notify();
    }
  }

  /// Runs the rule once; a call while one is running queues one more pass.
  Future<void> check() async {
    if (!_loaded || !enabled || _disposed) return;
    if (_checking) {
      _again = true;
      return;
    }
    _checking = true;
    try {
      do {
        _again = false;
        await _checkOnce();
      } while (_again && !_disposed);
    } catch (e) {
      debugPrint('Spend alert check failed: $e');
    } finally {
      _checking = false;
    }
  }

  Future<void> _checkOnce() async {
    final m = app.summary;
    if (!m.isCurrentMonth) return;
    final r = app.repo;
    final levelKey = SettingKeys.alertLevel(monthKey(m.month));
    final alert = SpendAlerts.check(
      month: m,
      firedLevel: await r.getInt(levelKey),
      lastPushDay: await r.getInt(SettingKeys.alertLastPush),
      lastPaceDay: await r.getInt(SettingKeys.alertLastPace),
    );
    if (alert == null) return;
    if (alert.push) {
      if (!await scheduler.hasPermission()) {
        permissionGranted = false;
        _notify();
        return; // keep it pending; shown once notifications are allowed
      }
      await scheduler.showAlert(id: alertId, title: alert.title, body: alert.body);
      final today = dayKey(m.today);
      await r.setInt(SettingKeys.alertLastPush, today);
      if (alert.isPace) await r.setInt(SettingKeys.alertLastPace, today);
    }
    final level = alert.level;
    if (level != null) await r.setInt(levelKey, level);
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    app.removeListener(_onAppChanged);
    super.dispose();
  }
}
