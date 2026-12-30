// Renders real-app screenshots for the design canvas (not part of the test suite).
// Run: flutter test tool/screenshots/screens_test.dart --update-goldens
import 'dart:io';

import 'package:budget_tracker/app.dart';
import 'package:budget_tracker/controllers/app_controller.dart';
import 'package:budget_tracker/controllers/backup_controller.dart';
import 'package:budget_tracker/controllers/lock_controller.dart';
import 'package:budget_tracker/controllers/nav_controller.dart';
import 'package:budget_tracker/controllers/reminder_controller.dart';
import 'package:budget_tracker/controllers/spend_alert_controller.dart';
import 'package:budget_tracker/core/format.dart';
import 'package:budget_tracker/data/backup_files.dart';
import 'package:budget_tracker/data/biometric_auth.dart';
import 'package:budget_tracker/data/memory_repository.dart';
import 'package:budget_tracker/data/secure_store.dart';
import 'package:budget_tracker/data/reminder_scheduler.dart';
import 'package:budget_tracker/data/repository.dart';
import 'package:budget_tracker/models/bulk_split.dart';
import 'package:budget_tracker/models/entry.dart';
import 'package:budget_tracker/models/goals.dart';
import 'package:budget_tracker/models/categories.dart';
import 'package:budget_tracker/models/split.dart';
import 'package:budget_tracker/views/bulk_entry_view.dart';
import 'package:budget_tracker/views/insights_view.dart';
import 'package:budget_tracker/views/goals_view.dart';
import 'package:budget_tracker/controllers/reconcile_controller.dart';
import 'package:budget_tracker/data/gmail_source.dart';
import 'package:budget_tracker/models/reconcile/payment_email.dart';
import 'package:budget_tracker/models/upi.dart';
import 'package:budget_tracker/views/reconcile_view.dart';
import 'package:budget_tracker/views/bank_mail_settings_view.dart';
import 'package:budget_tracker/views/expense_sheet.dart';
import 'package:budget_tracker/views/pay_view.dart';
import 'package:budget_tracker/views/person_view.dart';
import 'package:budget_tracker/views/remind_view.dart';
import 'package:budget_tracker/data/whatsapp_launcher.dart';
import 'package:budget_tracker/controllers/pay_controller.dart';
import 'package:budget_tracker/controllers/quick_entry_controller.dart' show PersonRef;
import 'package:budget_tracker/data/qr_images.dart';
import 'package:budget_tracker/data/upi_launcher.dart';
import 'package:budget_tracker/views/widgets/link_field.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../test/support/fixtures.dart';

const _w = 412.0, _h = 1400.0, _hTall = 4400.0;

Future<void> _loadFonts() async {
  final geist = FontLoader('Geist');
  for (final w in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
    geist.addFont(rootBundle.load('assets/fonts/Geist-$w.ttf'));
  }
  await geist.load();
  final icons = FontLoader('MaterialIcons');
  icons.addFont(Future.value(ByteData.sublistView(File(
          'build/app/intermediates/flutter/debug/flutter_assets/fonts/MaterialIcons-Regular.otf')
      .readAsBytesSync())));
  await icons.load();
}

/// Six months of history before the sample November, so trends and the score have data.
Future<void> _seedHistory(BudgetRepository repo) async {
  var batch = 1;
  for (var m = 5; m >= 1; m--) {
    final month = addMonths(DateTime(2026, 11), -m);
    final days = daysInMonth(month);
    await repo.saveEntries([
      ...BulkSplit.entries(totalPaise: rs(28350), month: month, kind: EntryKind.income, category: 'Salary', batchId: batch++),
      inc(15000, DateTime(month.year, month.month, 2), 'AU'),
      inv(7500, DateTime(month.year, month.month, 2), 'Mutual fund SIP'),
      inv(2000, DateTime(month.year, month.month, 15), 'Emergency fund'),
      for (var d = 1; d <= days; d++)
        if (d % 9 != 0) exp(d % 7 == 0 ? 2400 : 420 + (d * 37) % 300, DateTime(month.year, month.month, d),
            ['Food & groceries', 'Transport', 'Family', 'Outing', 'Shopping', 'Recharge & bills'][d % 6]),
    ]);
  }
}

Future<AppController> _app() async {
  final repo = MemoryRepository();
  await seedSample(repo);
  await _seedHistory(repo);
  await repo.setInt(SettingKeys.investGoal, rs(7500));
  final app = AppController(repo, clock: () => DateTime(2026, 11, 24))..themePref = ThemePref.system; // follow the test's platform brightness
  await app.load();
  return app;
}

/// Same provider tree as main.dart; reminders use the fake scheduler (no plugin in tests).
Widget _shell(AppController app, NavController nav,
        [ReminderController? reminders, LockController? lock, BackupController? backup]) =>
    MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: app),
        ChangeNotifierProvider.value(value: nav),
        ChangeNotifierProvider.value(value: reminders ?? ReminderController(app, FakeReminderScheduler())),
        if (lock != null) ChangeNotifierProvider.value(value: lock),
        if (backup != null) ChangeNotifierProvider.value(value: backup),
      ],
      child: const BudgetApp(),
    );

/// Reminder controller at the sample's "now" (24 Nov 2026, 10 am), optionally switched on.
Future<ReminderController> _reminders(AppController app, {bool on = false}) async {
  final r = ReminderController(app, FakeReminderScheduler(), clock: () => DateTime(2026, 11, 24, 10));
  await r.init();
  if (on) {
    await r.markBatteryTipShown(); // skip the one-time dialog
    await r.setEnabled(true);
    await r.setWeekdays({1, 2, 3, 4, 5});
    await r.setMissedNudge(true);
  }
  return r;
}

/// App lock with a 4-digit PIN and fingerprint on (fakes: no plugins in tests).
Future<LockController> _lock({bool locked = false}) async {
  final l = LockController(MemorySecureStore(), FakeBiometricAuth(), iterations: 10, hashInBackground: false);
  await l.init();
  await l.setPin('2580', confirm: '2580');
  await l.setBiometricsEnabled(true);
  if (locked) l.lock();
  return l;
}

/// Backup controller whose last backup was 3 days before the sample's "now".
Future<BackupController> _backup(AppController app, {bool never = false}) async {
  final b = BackupController(app, FakeBackupFiles(), clock: () => DateTime(2026, 11, 24, 10));
  if (!never) await app.repo.setInt(SettingKeys.lastBackupAt, DateTime(2026, 11, 21, 20).millisecondsSinceEpoch);
  await b.init();
  return b;
}

void main() {
  for (final dark in [false, true]) {
    testWidgets('${dark ? 'dark' : 'light'} settings', (tester) async {
      tester.view
        ..physicalSize = const Size(_w * 2, 1800)
        ..devicePixelRatio = 2;
      tester.platformDispatcher.platformBrightnessTestValue = dark ? Brightness.dark : Brightness.light;
      addTearDown(() {
        tester.view.reset();
        tester.platformDispatcher.clearPlatformBrightnessTestValue();
      });
      late AppController app;
      await tester.runAsync(() async => app = await _app());
      await tester.pumpWidget(_shell(app, NavController()));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Menu'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Settings'));
      await tester.pumpAndSettle();
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('out/${dark ? 'dark' : 'light'}_9_settings.png'));
    });

    testWidgets('${dark ? 'dark' : 'light'} settings with reminder on', (tester) async {
      tester.view
        ..physicalSize = const Size(_w * 2, 2200)
        ..devicePixelRatio = 2;
      tester.platformDispatcher.platformBrightnessTestValue = dark ? Brightness.dark : Brightness.light;
      addTearDown(() {
        tester.view.reset();
        tester.platformDispatcher.clearPlatformBrightnessTestValue();
      });
      late AppController app;
      late ReminderController reminders;
      await tester.runAsync(() async {
        app = await _app();
        reminders = await _reminders(app, on: true);
      });
      await tester.pumpWidget(_shell(app, NavController(), reminders));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Menu'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Settings'));
      await tester.pumpAndSettle();
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('out/${dark ? 'dark' : 'light'}_9b_settings_reminder.png'));
    });
  }
  setUpAll(_loadFonts);

  // Backup + app lock (added by the backup-lock work).
  for (final dark in [false, true]) {
    final mode = dark ? 'dark' : 'light';
    void view(WidgetTester tester, double h) {
      tester.view
        ..physicalSize = Size(_w * 2, h * 2)
        ..devicePixelRatio = 2;
      tester.platformDispatcher.platformBrightnessTestValue = dark ? Brightness.dark : Brightness.light;
      addTearDown(() {
        tester.view.reset();
        tester.platformDispatcher.clearPlatformBrightnessTestValue();
      });
    }

    testWidgets('$mode settings backup + app lock', (tester) async {
      view(tester, 1900);
      late AppController app;
      late LockController lock;
      late BackupController backup;
      await tester.runAsync(() async {
        app = await _app();
        lock = await _lock();
        backup = await _backup(app);
      });
      await tester.pumpWidget(_shell(app, NavController(), null, lock, backup));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Menu'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Settings'));
      await tester.pumpAndSettle();
      await tester.drag(find.byType(ListView).last, const Offset(0, -500));
      await tester.pumpAndSettle();
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('out/${mode}_9c_settings_backup_lock.png'));
    });

    testWidgets('$mode restore warning', (tester) async {
      view(tester, 900);
      late AppController app;
      late BackupController backup;
      await tester.runAsync(() async {
        app = await _app();
        backup = await _backup(app);
      });
      await tester.pumpWidget(_shell(app, NavController(), null, null, backup));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Menu'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Settings'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.text('Restore'), 200, scrollable: find.byType(Scrollable).last);
      await tester.tap(find.text('Restore'));
      await tester.pumpAndSettle();
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('out/${mode}_9d_restore_warning.png'));
    });

    testWidgets('$mode home backup nudge', (tester) async {
      view(tester, 900);
      late AppController app;
      late BackupController backup;
      await tester.runAsync(() async {
        app = await _app();
        backup = await _backup(app, never: true);
      });
      await tester.pumpWidget(_shell(app, NavController(), null, null, backup));
      await tester.pumpAndSettle();
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('out/${mode}_1b_home_backup_nudge.png'));
    });

    testWidgets('$mode lock screen', (tester) async {
      view(tester, 915);
      late AppController app;
      late LockController lock;
      await tester.runAsync(() async {
        app = await _app();
        lock = await _lock(locked: true);
      });
      await tester.pumpWidget(_shell(app, NavController(), null, lock));
      await tester.pump();
      // two digits typed, one wrong try shown
      await tester.runAsync(() => lock.verifyPin('1111'));
      await tester.pump();
      await tester.tap(find.bySemanticsLabel('2'));
      await tester.tap(find.bySemanticsLabel('5'));
      await tester.pumpAndSettle();
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('out/${mode}_10_lock_screen.png'));
    });

    testWidgets('$mode set PIN', (tester) async {
      view(tester, 915);
      late AppController app;
      await tester.runAsync(() async => app = await _app());
      final lock = LockController(MemorySecureStore(), FakeBiometricAuth(), iterations: 10, hashInBackground: false);
      await tester.runAsync(lock.init);
      await tester.pumpWidget(_shell(app, NavController(), null, lock));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Menu'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Settings'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.text('App lock'), 200, scrollable: find.byType(Scrollable).last);
      await tester.tap(find.text('App lock'));
      await tester.pumpAndSettle();
      for (final d in ['1', '9', '7', '3']) {
        await tester.tap(find.bySemanticsLabel(d));
      }
      await tester.pumpAndSettle();
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('out/${mode}_10b_set_pin.png'));
    });
  }

  for (final dark in [false, true]) {
    final mode = dark ? 'dark' : 'light';
    for (final tab in AppTab.values) {
      testWidgets('$mode ${tab.name}', (tester) async {
        tester.view
          ..physicalSize = const Size(_w * 2, _h * 2)
          ..devicePixelRatio = 2;
        tester.platformDispatcher.platformBrightnessTestValue = dark ? Brightness.dark : Brightness.light;
        addTearDown(() {
          tester.view.reset();
          tester.platformDispatcher.clearPlatformBrightnessTestValue();
        });
        late AppController app;
        await tester.runAsync(() async => app = await _app());
        final nav = NavController()..go(tab);
        await tester.pumpWidget(_shell(app, nav));
        await tester.pumpAndSettle();
        await expectLater(find.byType(MaterialApp), matchesGoldenFile('out/${mode}_${tab.index + 1}_${tab.name}.png'));
      });
    }

    testWidgets('$mode insights mindset', (tester) async {
      tester.view
        ..physicalSize = const Size(_w * 2, _hTall * 2)
        ..devicePixelRatio = 2;
      tester.platformDispatcher.platformBrightnessTestValue = dark ? Brightness.dark : Brightness.light;
      addTearDown(() {
        tester.view.reset();
        tester.platformDispatcher.clearPlatformBrightnessTestValue();
        InsightsView.section.value = 0;
      });
      late AppController app;
      await tester.runAsync(() async => app = await _app());
      await tester.pumpWidget(_shell(app, NavController()..go(AppTab.insights)));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Mindset'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Savings rate').last); // expand A1 to show the details
      await tester.pumpAndSettle();
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('out/${mode}_2b_insights_mindset.png'));
    });

    testWidgets('$mode quick entry', (tester) async {
      tester.view
        ..physicalSize = const Size(_w * 2, _h * 2)
        ..devicePixelRatio = 2;
      tester.platformDispatcher.platformBrightnessTestValue = dark ? Brightness.dark : Brightness.light;
      addTearDown(() {
        tester.view.reset();
        tester.platformDispatcher.clearPlatformBrightnessTestValue();
      });
      late AppController app;
      await tester.runAsync(() async => app = await _app());
      await tester.pumpWidget(_shell(app, NavController()));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Quick entry for today'));
      await tester.pumpAndSettle();
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('out/${mode}_6_quick_entry.png'));
    });

    testWidgets('$mode bulk entry', (tester) async {
      tester.view
        ..physicalSize = const Size(_w * 2, _h * 2)
        ..devicePixelRatio = 2;
      tester.platformDispatcher.platformBrightnessTestValue = dark ? Brightness.dark : Brightness.light;
      addTearDown(() {
        tester.view.reset();
        tester.platformDispatcher.clearPlatformBrightnessTestValue();
      });
      late AppController app;
      await tester.runAsync(() async => app = await _app());
      await tester.pumpWidget(_shell(app, NavController()));
      await tester.pumpAndSettle();
      final ctx = tester.element(find.byType(Scaffold).first);
      openBulkEntry(ctx);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, '28350');
      await tester.pumpAndSettle();
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('out/${mode}_7_bulk_entry.png'));
    });
  }

  // Link field search sheet (added by the link-field work).
  for (final dark in [false, true]) {
    final mode = dark ? 'dark' : 'light';
    final searchField = find.byWidgetPredicate((w) => w is TextField && w.decoration?.hintText == 'Search or type a new name');

    Future<void> openCategoryLink(WidgetTester tester, Future<AppController> Function() make) async {
      tester.view
        ..physicalSize = const Size(_w * 2, _h * 2)
        ..devicePixelRatio = 2;
      tester.platformDispatcher.platformBrightnessTestValue = dark ? Brightness.dark : Brightness.light;
      addTearDown(() {
        tester.view.reset();
        tester.platformDispatcher.clearPlatformBrightnessTestValue();
      });
      late AppController app;
      await tester.runAsync(() async => app = await make());
      await tester.pumpWidget(_shell(app, NavController()));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Quick entry for today'));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(LinkField).first); // expense category of the first row
      await tester.pumpAndSettle();
    }

    testWidgets('$mode link field search', (tester) async {
      await openCategoryLink(tester, _app);
      await tester.enterText(searchField, 'fo');
      await tester.pumpAndSettle();
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('out/${mode}_8_link_field.png'));
    });

    testWidgets('$mode link field empty', (tester) async {
      await openCategoryLink(tester, () async {
        final app = AppController(MemoryRepository(), clock: () => DateTime(2026, 11, 24))..themePref = ThemePref.system; // follow the test's platform brightness
        await app.load();
        return app;
      });
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('out/${mode}_8b_link_field_empty.png'));
    });
  }

  group('pay & log', () {
    Future<(AppController, BuildContext)> start(WidgetTester tester) async {
      tester.view
        ..physicalSize = const Size(_w * 2, _hTall * 2)
        ..devicePixelRatio = 2;
      tester.platformDispatcher.platformBrightnessTestValue = Brightness.light;
      addTearDown(() {
        tester.view.reset();
        tester.platformDispatcher.clearPlatformBrightnessTestValue();
      });
      late AppController app;
      await tester.runAsync(() async => app = await _app());
      await tester.pumpWidget(_shell(app, NavController()));
      await tester.pumpAndSettle();
      return (app, tester.element(find.byType(Scaffold).first));
    }

    Future<PayController> details(WidgetTester tester, BuildContext ctx, FakeUpiLauncher upi) async {
      openPay(ctx, upi: upi, images: FakeQrImages(), scanner: false);
      await tester.pumpAndSettle();
      final c = tester.element(find.byType(PayView)).read<PayController>();
      await tester.runAsync(c.loadApps);
      c.scanned('upi://pay?pa=saravanabhavan@icici&pn=Saravana%20Bhavan&mc=5812');
      c.setAmount('1200');
      c.setCategory('Food & groceries');
      c.setNote('Team dinner');
      c.toggleSplit(true);
      c.addPerson(const PersonRef(name: 'Ravi Kumar'));
      c.addPerson(const PersonRef(name: 'Suresh M'));
      await tester.pumpAndSettle();
      return c;
    }

    // Marketing reel: the UPI app list, on a phone-height screen.
    testWidgets('light marketing pay apps', (tester) async {
      await start(tester);
      tester.view.physicalSize = const Size(_w * 2, 915 * 2);
      await tester.pumpAndSettle();
      openPay(tester.element(find.byType(Scaffold).first), upi: FakeUpiLauncher(installed: const [
        UpiApp(UpiApp.paytmPackage, 'Paytm'),
        UpiApp('com.google.android.apps.nbu.paisa.user', 'Google Pay'),
        UpiApp('com.phonepe.app', 'PhonePe'),
        UpiApp('in.org.npci.upiapp', 'BHIM'),
      ]), images: FakeQrImages(), scanner: false);
      await tester.pumpAndSettle();
      final c = tester.element(find.byType(PayView)).read<PayController>();
      await tester.runAsync(c.loadApps);
      c.scanned('upi://pay?pa=saravanabhavan@icici&pn=Saravana%20Bhavan&mc=5812');
      c.setAmount('1200');
      c.setCategory('Food & groceries');
      c.setNote('Team dinner');
      await tester.pumpAndSettle();
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('out/light_16_pay_details.png'));
      await tester.ensureVisible(find.text('Other UPI app'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Other UPI app'));
      await tester.pumpAndSettle();
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('out/light_16_pay_apps.png'));
    });

    testWidgets('light home with Scan & pay', (tester) async {
      await start(tester);
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('out/light_11a_home_pay.png'));
    });

    testWidgets('light pick payee', (tester) async {
      final (_, ctx) = await start(tester);
      openPay(ctx, upi: FakeUpiLauncher(), images: FakeQrImages(), scanner: false);
      await tester.pumpAndSettle();
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('out/light_11b_pay_pick.png'));
    });

    testWidgets('light pay details with split', (tester) async {
      final (_, ctx) = await start(tester);
      await details(tester, ctx, FakeUpiLauncher());
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('out/light_11c_pay_details.png'));
    });

    testWidgets('light paid', (tester) async {
      final (_, ctx) = await start(tester);
      final c = await details(tester, ctx, FakeUpiLauncher());
      await tester.runAsync(() async {
        await c.pay();
        await c.answer(true);
      });
      await tester.pumpAndSettle();
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('out/light_11d_paid.png'));
    });

    testWidgets('light ask', (tester) async {
      final (_, ctx) = await start(tester);
      final c = await details(tester, ctx, FakeUpiLauncher());
      await tester.runAsync(() => c.pay());
      await tester.pumpAndSettle();
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('out/light_11e_ask.png'));
    });

    testWidgets('light split later sheet', (tester) async {
      final (app, ctx) = await start(tester);
      final e = app.entriesOn(app.today).firstWhere((x) => x.kind == EntryKind.expense);
      showExpenseSheet(ctx, e);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Split this expense'));
      await tester.pumpAndSettle();
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('out/light_11f_split_later.png'));
    });
  });

  group('people & reminders', () {
    Future<(AppController, BuildContext)> start(WidgetTester tester) async {
      tester.view
        ..physicalSize = const Size(_w * 2, _h * 2)
        ..devicePixelRatio = 2;
      tester.platformDispatcher.platformBrightnessTestValue = Brightness.light;
      addTearDown(() {
        tester.view.reset();
        tester.platformDispatcher.clearPlatformBrightnessTestValue();
      });
      late AppController app;
      await tester.runAsync(() async {
        app = await _app();
        await app.updatePerson(1, name: 'Ravi Kumar', phone: '98400 12345');
        final s = await app.addPerson('Suresh M', phone: '+91 98401 55555');
        await app.addPerson('Priya');
        final priya = app.people.firstWhere((p) => p.name == 'Priya').id!;
        await app.saveEntries([
          Entry(kind: EntryKind.lent, amountPaise: rs(400), day: nov(20), personId: s.id, note: 'Team dinner at Saravana Bhavan'),
          Entry(kind: EntryKind.lent, amountPaise: rs(850), day: nov(22), personId: s.id, note: 'Movie tickets'),
          Entry(kind: EntryKind.lent, amountPaise: rs(1200), day: nov(23), personId: priya, note: 'Cab to airport'),
        ], const []);
      });
      await tester.pumpWidget(_shell(app, NavController()..go(AppTab.people)));
      await tester.pumpAndSettle();
      return (app, tester.element(find.byType(Scaffold).first));
    }

    testWidgets('light people tab', (tester) async {
      await start(tester);
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('out/light_12a_people.png'));
    });

    testWidgets('light person', (tester) async {
      final (_, ctx) = await start(tester);
      Navigator.of(ctx).push(MaterialPageRoute<void>(builder: (_) => const PersonView(1)));
      await tester.pumpAndSettle();
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('out/light_12b_person.png'));
    });

    testWidgets('light remind select', (tester) async {
      final (_, ctx) = await start(tester);
      openRemind(ctx, preselect: [1, 2], whatsapp: FakeWhatsAppLauncher());
      await tester.pumpAndSettle();
      await tester.tap(find.text('Preview message').first);
      await tester.pumpAndSettle();
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('out/light_12c_remind_select.png'));
    });

    testWidgets('light remind sending', (tester) async {
      final (_, ctx) = await start(tester);
      openRemind(ctx, preselect: [1, 2], whatsapp: FakeWhatsAppLauncher());
      await tester.pumpAndSettle();
      await tester.tap(find.text('Send to 2 people'));
      await tester.pumpAndSettle();
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('out/light_12d_remind_sending.png'));
    });
  });

  testWidgets('light quick entry saved, grouped', (tester) async {
    tester.view
      ..physicalSize = const Size(_w * 2, _h * 2)
      ..devicePixelRatio = 2;
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.light;
    addTearDown(() {
      tester.view.reset();
      tester.platformDispatcher.clearPlatformBrightnessTestValue();
    });
    late AppController app;
    await tester.runAsync(() async {
      app = await _app();
      final exp = app.entriesOn(DateTime(2026, 11, 24)).firstWhere((x) => x.kind == EntryKind.expense);
      await app.splitExpense(exp, exp.amountPaise ~/ 2, [SplitShare(1, exp.amountPaise - exp.amountPaise ~/ 2)]);
    });
    await tester.pumpWidget(_shell(app, NavController()));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Quick entry for today'));
    await tester.pumpAndSettle();
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('out/light_6b_quick_entry_collapsed.png'));
    await tester.tap(find.text('Saved'));
    await tester.pumpAndSettle();
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('out/light_6c_quick_entry_saved.png'));
  });

  // The real month behind spec Part 4b: income ₹29,850, invested ₹7,500, ₹151 left on
  // 19 December, no budgets (auto limit), spending alerts on.
  group('december, cash nearly gone', () {
    Future<AppController> decApp() async {
      final repo = MemoryRepository();
      await seedSample(repo);
      await repo.setInt(SettingKeys.investGoal, rs(7500));
      final dec = DateTime(2026, 12);
      await repo.saveEntries([
        inc(29850, dec),
        inv(7500, DateTime(2026, 12, 2)),
        for (var d = 1; d <= 18; d++)
          exp(d % 6 == 0 ? 2600 : 690, DateTime(2026, 12, d), ['Food & groceries', 'Outing', 'Transport', 'Shopping', 'Recharge & bills', 'Family'][d % 6]),
        exp(1838.57, DateTime(2026, 12, 19), 'Shopping'),
      ]);
      final app = AppController(repo, clock: () => DateTime(2026, 12, 19, 18))..themePref = ThemePref.light;
      await app.load();
      return app;
    }

    for (final (name, tall) in [('home', false), ('insights', true), ('settings', false)]) {
      testWidgets('light december $name', (tester) async {
        tester.view
          ..physicalSize = Size(_w * 2, (tall ? _hTall : _h) * 2)
          ..devicePixelRatio = 2;
        tester.platformDispatcher.platformBrightnessTestValue = Brightness.light;
        addTearDown(() {
          tester.view.reset();
          tester.platformDispatcher.clearPlatformBrightnessTestValue();
        });
        late AppController app;
        late SpendAlertController alerts;
        await tester.runAsync(() async {
          app = await decApp();
          alerts = SpendAlertController(app, FakeReminderScheduler());
          await alerts.init();
        });
        await tester.pumpWidget(MultiProvider(
          providers: [
            ChangeNotifierProvider.value(value: app),
            ChangeNotifierProvider.value(value: NavController()),
            ChangeNotifierProvider.value(value: ReminderController(app, FakeReminderScheduler())),
            ChangeNotifierProvider.value(value: alerts),
          ],
          child: const BudgetApp(),
        ));
        await tester.pumpAndSettle();
        if (name == 'insights') {
          await tester.tap(find.text('Insights').last);
          await tester.pumpAndSettle();
        } else if (name == 'settings') {
          await tester.tap(find.byTooltip('Menu'));
          await tester.pumpAndSettle();
          await tester.tap(find.text('Settings'));
          await tester.pumpAndSettle();
        }
        await expectLater(find.byType(MaterialApp), matchesGoldenFile('out/light_13_december_$name.png'));
      });
    }
  });

  // Spec Part 4c (v1.12): vs usual, what moved, untagged, period comparison, goal pace.
  group('insights v1.12', () {
    Future<AppController> app12() async {
      final repo = MemoryRepository();
      await seedSample(repo);
      await _seedHistory(repo);
      await repo.setInt(SettingKeys.investGoal, rs(7500));
      await repo.saveEntries([
        for (var d = 3; d <= 24; d += 3) exp(650, DateTime(2026, 11, d), 'Outing'),
        Entry(kind: EntryKind.expense, amountPaise: rs(1240), day: dayKey(DateTime(2026, 11, 20)), category: Categories.unknown),
      ]);
      final app = AppController(repo, clock: () => DateTime(2026, 11, 24))..themePref = ThemePref.light;
      await app.load();
      await app.saveGoal(Goal(
        name: "Amma & Appa's 60th",
        startDay: dayKey(DateTime(2026, 5, 1)),
        targetDay: dayKey(DateTime(2027, 8, 15)),
        onHome: false,
        targets: [GoalTarget(category: 'Mutual fund SIP', amount: rs(60000))],
      ));
      return app;
    }

    for (final name in ['month', 'trends3', 'pace']) {
      testWidgets('light v112 $name', (tester) async {
        tester.view
          ..physicalSize = const Size(_w * 2, _hTall * 2)
          ..devicePixelRatio = 2;
        tester.platformDispatcher.platformBrightnessTestValue = Brightness.light;
        addTearDown(() {
          tester.view.reset();
          tester.platformDispatcher.clearPlatformBrightnessTestValue();
        });
        late AppController app;
        await tester.runAsync(() async => app = await app12());
        await tester.pumpWidget(_shell(app, NavController()..go(AppTab.insights)));
        await tester.pumpAndSettle();
        if (name == 'trends3') {
          await tester.tap(find.text('Trends'));
          await tester.pumpAndSettle();
          await tester.tap(find.text('3 months'));
          await tester.pumpAndSettle();
        } else if (name == 'pace') {
          await tester.tap(find.text('This month'));
          await tester.pumpAndSettle();
          await tester.tap(find.textContaining('Goals need '));
          await tester.pumpAndSettle();
        }
        await expectLater(find.byType(MaterialApp), matchesGoldenFile('out/light_14_v112_$name.png'));
      });
    }
  });

  // Marketing reel: a goal in grams of gold plus rupees, tracked on Home.
  group('marketing', () {
    Future<AppController> goalApp() async {
      final repo = MemoryRepository();
      await seedSample(repo);
      await _seedHistory(repo);
      await repo.setInt(SettingKeys.investGoal, rs(7500));
      await repo.addCategory('Gold', Need.need, type: MasterType.investment, liquidity: Liquidity.growth, unit: MeasureUnit.grams);
      final app = AppController(repo, clock: () => DateTime(2026, 11, 24))..themePref = ThemePref.light;
      await app.load();
      await app.saveGoal(Goal(
        name: "Amma & Appa's 60th wedding",
        startDay: dayKey(DateTime(2026, 1, 1)),
        targetDay: dayKey(DateTime(2027, 8, 15)),
        onHome: true,
        targets: [const GoalTarget(category: 'Gold', amount: 8000), GoalTarget(category: 'Emergency fund', amount: rs(60000))],
      ));
      await app.saveGoal(Goal(
        name: 'Diwali 2027 fund',
        startDay: dayKey(DateTime(2026, 6, 1)),
        targetDay: dayKey(DateTime(2027, 10, 20)),
        onHome: true,
        targets: [GoalTarget(category: 'Mutual fund SIP', amount: rs(20000))],
      ));
      final g1 = app.goals.firstWhere((g) => g.name.startsWith('Amma')).id;
      final g2 = app.goals.firstWhere((g) => g.name.startsWith('Diwali')).id;
      await repo.saveEntries([
        Entry(kind: EntryKind.investment, amountPaise: rs(13200), day: dayKey(DateTime(2026, 3, 8)), category: 'Gold', quantityMg: 2000, goalId: g1),
        Entry(kind: EntryKind.investment, amountPaise: rs(10300), day: dayKey(DateTime(2026, 9, 12)), category: 'Gold', quantityMg: 1500, goalId: g1),
        Entry(kind: EntryKind.investment, amountPaise: rs(24000), day: dayKey(DateTime(2026, 6, 4)), category: 'Emergency fund', goalId: g1),
        Entry(kind: EntryKind.investment, amountPaise: rs(9000), day: dayKey(DateTime(2026, 10, 3)), category: 'Mutual fund SIP', goalId: g2),
      ]);
      await app.load();
      return app;
    }

    for (final name in ['home', 'goals', 'invest']) {
      testWidgets('light marketing $name', (tester) async {
        tester.view
          ..physicalSize = const Size(_w * 2, _hTall * 2)
          ..devicePixelRatio = 2;
        tester.platformDispatcher.platformBrightnessTestValue = Brightness.light;
        addTearDown(() {
          tester.view.reset();
          tester.platformDispatcher.clearPlatformBrightnessTestValue();
        });
        late AppController app;
        await tester.runAsync(() async => app = await goalApp());
        await tester.pumpWidget(_shell(app, NavController()..go(name == 'invest' ? AppTab.invest : AppTab.home)));
        await tester.pumpAndSettle();
        if (name == 'goals') {
          openGoals(tester.element(find.byType(Scaffold).first));
          await tester.pumpAndSettle();
        }
        await expectLater(find.byType(MaterialApp), matchesGoldenFile('out/light_15_marketing_$name.png'));
      });
    }
  });

  // Marketing reel: bank mails become entries (Gmail stand-in with HDFC-style alerts).
  group('marketing mail', () {
    final now = DateTime(2026, 11, 24, 13, 0);
    RawEmail debit(String id, String rupees, String vpa, String name, DateTime at, String ref) => RawEmail(
          id: id,
          from: 'HDFC Bank InstaAlerts <alerts@hdfcbank.bank.in>',
          subject: 'You have done a UPI txn. Check details!',
          body: 'Rs.$rupees is debited from your account ending 9354 towards VPA $vpa ($name) on 24-11-26. '
              'UPI transaction reference no.: $ref.',
          receivedAt: at,
        );

    Future<(AppController, ReconcileController)> mailApp() async {
      final repo = MemoryRepository();
      await seedSample(repo);
      await _seedHistory(repo);
      final app = AppController(repo, clock: () => now)..themePref = ThemePref.light;
      await app.load();
      Future<void> pay(String vpa, String name, int rupees, DateTime at) => app.savePayment(
          payee: UpiPayee.manual(vpa, name), totalPaise: rupees * 100, category: 'Food & groceries',
          day: at, upiRef: Entry.appRef(at), pending: true);
      await pay('hotel@icici', 'Saravana Bhavan', 1200, DateTime(2026, 11, 24, 12, 40));
      await pay('milk@okaxis', 'Santhi Milks', 60, DateTime(2026, 11, 24, 8, 5));
      final mail = _MarketingMail([
        debit('m1', '1,200.00', 'hotel@icici', 'SARAVANA BHAVAN', DateTime(2026, 11, 24, 12, 41), '432811112222'),
        debit('m2', '60.00', 'milk@okaxis', 'SANTHI MILKS', DateTime(2026, 11, 24, 8, 6), '432833334444'),
        debit('m3', '349.00', 'swiggy@axl', 'SWIGGY', DateTime(2026, 11, 23, 21, 10), '432855556666'),
        debit('m4', '299.00', 'jio@paytm', 'JIO PREPAID', DateTime(2026, 11, 22, 18, 2), '432877778888'),
        RawEmail(
          id: 'c1',
          from: 'HDFC Bank InstaAlerts <alerts@hdfcbank.bank.in>',
          subject: 'View: Account update for your HDFC Bank A/c',
          body: 'Rs.500.00 has been successfully credited to your HDFC Bank account ending in 9354. Transaction Details: '
              'a. Date: 24-11-26 b. Sender: RAVI KUMAR (VPA: ravi@okaxis) c. UPI Reference No.: 432899990000',
          receivedAt: DateTime(2026, 11, 24, 9, 12),
        ),
      ]);
      final c = ReconcileController(app, mail);
      await c.init();
      await c.setEnabled(true);
      await c.connect();
      return (app, c);
    }

    for (final name in ['confirm', 'unknown', 'settings', 'menu']) {
      testWidgets('light marketing mail $name', (tester) async {
        tester.view
          ..physicalSize = const Size(_w * 2, _h * 2)
          ..devicePixelRatio = 2;
        tester.platformDispatcher.platformBrightnessTestValue = Brightness.light;
        addTearDown(() {
          tester.view.reset();
          tester.platformDispatcher.clearPlatformBrightnessTestValue();
        });
        late AppController app;
        late ReconcileController rc;
        await tester.runAsync(() async => (app, rc) = await mailApp());
        await tester.pumpWidget(MultiProvider(
          providers: [
            ChangeNotifierProvider.value(value: app),
            ChangeNotifierProvider.value(value: NavController()),
            ChangeNotifierProvider.value(value: ReminderController(app, FakeReminderScheduler())),
            ChangeNotifierProvider.value(value: rc),
          ],
          child: const BudgetApp(),
        ));
        await tester.pumpAndSettle();
        final ctx = tester.element(find.byType(Scaffold).first);
        if (name == 'menu') {
          await tester.tap(find.byTooltip('Menu'));
        } else if (name == 'settings') {
          openBankMailSettings(ctx);
        } else {
          openReconcile(ctx);
        }
        await tester.pumpAndSettle();
        if (name == 'unknown') {
          await tester.tap(find.textContaining('Unknown ('));
          await tester.pumpAndSettle();
        }
        await expectLater(find.byType(MaterialApp), matchesGoldenFile('out/light_16_mail_$name.png'));
      });
    }
  });
}

class _MarketingMail implements PaymentEmailSource {
  _MarketingMail(this.mails);
  final List<RawEmail> mails;
  String? _account;
  @override
  bool get available => true;
  @override
  String? get account => _account;
  @override
  Future<void> restore({String? account}) async {}
  @override
  Future<void> connect() async => _account = 'you@gmail.com';
  @override
  Future<void> disconnect() async => _account = null;
  @override
  Future<List<String>> listIds(DateTime from, DateTime to, List<String> senders, {int max = 300}) async =>
      [for (final m in mails) if (!m.receivedAt.isBefore(from) && !m.receivedAt.isAfter(to)) m.id];
  @override
  Future<RawEmail> get(String id) async => mails.firstWhere((m) => m.id == id);
}
