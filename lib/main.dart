import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'app.dart';
import 'controllers/app_controller.dart';
import 'controllers/backup_controller.dart';
import 'controllers/contacts_controller.dart';
import 'controllers/lock_controller.dart';
import 'controllers/nav_controller.dart';
import 'controllers/reconcile_controller.dart';
import 'controllers/reminder_controller.dart';
import 'controllers/spend_alert_controller.dart';
import 'data/backup_files.dart';
import 'data/biometric_auth.dart';
import 'data/contacts_source.dart';
import 'data/gmail_source.dart';
import 'data/local_notification_scheduler.dart';
import 'data/qr_images.dart';
import 'data/upi_launcher.dart';
import 'data/secure_store.dart';
import 'data/sqflite_repository.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final repo = await SqfliteRepository.open();
  final app = AppController(repo);
  await app.loadPrefs(); // appearance, before the first frame
  final notifications = LocalNotificationScheduler(); // one plugin for reminders and alerts
  final reminders = ReminderController(app, notifications);
  final alerts = SpendAlertController(app, notifications);
  // App lock is read before the first frame, so a locked app never flashes its data.
  final lock = LockController(DeviceSecureStore(), DeviceBiometricAuth());
  await lock.init().catchError((Object e) => debugPrint('App lock init failed: $e'));
  final backup = BackupController(app, DeviceBackupFiles());
  final reconcile = ReconcileController(app, GmailSource());
  final loading = app.load();
  runApp(MultiProvider(
    providers: [
      ChangeNotifierProvider.value(value: app),
      ChangeNotifierProvider(create: (_) => NavController()),
      ChangeNotifierProvider.value(value: reminders),
      ChangeNotifierProvider.value(value: alerts),
      ChangeNotifierProvider.value(value: lock),
      ChangeNotifierProvider.value(value: backup),
      ChangeNotifierProvider.value(value: reconcile),
      ChangeNotifierProvider(create: (_) => ContactsController(DeviceContactsSource())),
    ],
    child: const BudgetApp(),
  ));
  // Reminders need the month's data for their message, and init() emits the launching
  // notification's day on openDay — so wait for the first frame, where AppShell subscribes.
  // Neither blocks the first frame.
  // Cache holds only short-lived copies (payment QR images, outgoing backups); clear leftovers.
  CacheDirs.sweep().catchError((Object _) {});
  DeviceUpiLauncher().sweepGallery();
  loading.then((_) => reconcile.init()).catchError((Object e) => debugPrint('Reconcile init failed: $e'));
  loading.then((_) => backup.init()).catchError((Object e) => debugPrint('Backup init failed: $e'));
  loading
      .then((_) => WidgetsBinding.instance.endOfFrame)
      .then((_) => reminders.init())
      .catchError((Object e) => debugPrint('Reminder init failed: $e'));
  loading
      .then((_) => WidgetsBinding.instance.endOfFrame)
      .then((_) => alerts.init())
      .catchError((Object e) => debugPrint('Spend alerts init failed: $e'));
}
