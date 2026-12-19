import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import '../core/theme.dart';
import '../models/reminder_plan.dart';
import 'reminder_scheduler.dart';

/// The real [ReminderScheduler]: one-off, inexact (battery-friendly) notifications
/// through flutter_local_notifications. No exact-alarm permission is needed.
class LocalNotificationScheduler implements ReminderScheduler {
  static const _channelId = 'daily_reminder';
  static const _channelName = 'Daily reminder';
  static const _icon = 'ic_stat_ta'; // res/drawable/ic_stat_ta.xml (white, monochrome)
  static const _fallbackZone = 'Asia/Kolkata';
  static const _alertChannelId = 'spend_alerts';
  static const _alertChannelName = 'Spending alerts';
  static const _alertChannelDesc = 'When spending reaches 50, 75, 90 or 100% of the month\'s limit';

  final FlutterLocalNotificationsPlugin _plugin;
  final _taps = StreamController<String>.broadcast();
  Future<void>? _init;

  LocalNotificationScheduler([FlutterLocalNotificationsPlugin? plugin])
      : _plugin = plugin ?? FlutterLocalNotificationsPlugin();

  AndroidFlutterLocalNotificationsPlugin? get _android =>
      _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();

  @override
  Future<void> init() => _init ??= _doInit();

  Future<void> _doInit() async {
    tzdata.initializeTimeZones();
    try {
      final info = await FlutterTimezone.getLocalTimezone();
      tz.setLocalLocation(tz.getLocation(info.identifier));
    } catch (e) {
      debugPrint('Reminder: device time zone unknown ($e), using $_fallbackZone');
      tz.setLocalLocation(tz.getLocation(_fallbackZone));
    }
    await _plugin.initialize(
      settings: const InitializationSettings(android: AndroidInitializationSettings(_icon)),
      onDidReceiveNotificationResponse: (r) {
        final p = r.payload;
        if (p != null) _taps.add(p);
      },
    );
    await _android?.createNotificationChannel(const AndroidNotificationChannel(
      _channelId,
      _channelName,
      description: 'Evening reminder to log the day\'s spends',
      importance: Importance.defaultImportance,
    ));
    await _android?.createNotificationChannel(const AndroidNotificationChannel(
      _alertChannelId,
      _alertChannelName,
      description: _alertChannelDesc,
      importance: Importance.high,
    ));
  }

  NotificationDetails _details(PlannedReminder r) => NotificationDetails(
        android: AndroidNotificationDetails(
          _channelId,
          _channelName,
          channelDescription: 'Evening reminder to log the day\'s spends',
          icon: _icon,
          color: Brand.navy,
          importance: Importance.defaultImportance,
          priority: Priority.defaultPriority,
          styleInformation: BigTextStyleInformation(r.body),
          category: AndroidNotificationCategory.reminder,
        ),
      );

  @override
  Future<bool> requestPermission() async {
    await init();
    final android = _android;
    if (android == null) return false;
    return await android.requestNotificationsPermission() ?? await hasPermission();
  }

  @override
  Future<bool> hasPermission() async {
    await init();
    return await _android?.areNotificationsEnabled() ?? false;
  }

  @override
  Future<void> replaceAll(List<PlannedReminder> reminders) async {
    await init();
    await _cancelReminders();
    for (final r in reminders) {
      await _plugin.zonedSchedule(
        id: r.id,
        scheduledDate: tz.TZDateTime.from(r.at, tz.local),
        notificationDetails: _details(r),
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        title: r.title,
        body: r.body,
        payload: r.payload,
      );
    }
  }

  /// Cancels scheduled reminders and any reminder already on screen (the day is now
  /// logged, or reminders were turned off). Spend alerts on screen are left alone.
  Future<void> _cancelReminders() async {
    for (final p in await _plugin.pendingNotificationRequests()) {
      await _plugin.cancel(id: p.id);
    }
    try {
      for (final a in await _plugin.getActiveNotifications()) {
        final id = a.id;
        if (id != null && a.channelId == _channelId) await _plugin.cancel(id: id);
      }
    } catch (e) {
      debugPrint('Reminder: could not read active notifications ($e)');
    }
  }

  @override
  Future<void> showAlert({required int id, required String title, required String body}) async {
    await init();
    await _plugin.show(
      id: id,
      title: title,
      body: body,
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(
          _alertChannelId,
          _alertChannelName,
          channelDescription: _alertChannelDesc,
          icon: _icon,
          color: Brand.navy,
          importance: Importance.high,
          priority: Priority.high,
          styleInformation: BigTextStyleInformation(body),
          category: AndroidNotificationCategory.status,
        ),
      ),
      payload: 'alert',
    );
  }

  @override
  Future<void> cancelAll() async {
    await init();
    await _cancelReminders();
  }

  @override
  Stream<String> get taps => _taps.stream;

  bool _launchRead = false;

  @override
  Future<String?> launchPayload() async {
    if (_launchRead) return null;
    _launchRead = true;
    await init();
    final d = await _plugin.getNotificationAppLaunchDetails();
    return d?.didNotificationLaunchApp == true ? d!.notificationResponse?.payload : null;
  }

  /// No plugin exposes the battery-optimisation screen without extra permissions,
  /// so this opens the app's notification settings (Android falls back to App info,
  /// which has the Battery entry).
  @override
  Future<bool> openBatterySettings() async {
    await init();
    return await _android?.openAppNotificationSettings() ?? false;
  }
}
