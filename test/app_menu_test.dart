// ☰ menu on Home: Reconcile payments (with what is waiting), Goals, Bank mail sync, Settings.
import 'package:budget_tracker/app.dart';
import 'package:budget_tracker/controllers/app_controller.dart';
import 'package:budget_tracker/controllers/nav_controller.dart';
import 'package:budget_tracker/controllers/reconcile_controller.dart';
import 'package:budget_tracker/data/memory_repository.dart';
import 'package:budget_tracker/models/entry.dart';
import 'package:budget_tracker/models/upi.dart';
import 'package:budget_tracker/views/goals_view.dart';
import 'package:budget_tracker/views/reconcile_view.dart';
import 'package:budget_tracker/views/settings_view.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'reconcile_controller_test.dart' show FakeMail;
import 'support/fixtures.dart';

void main() {
  setUp(() {
    TestWidgetsFlutterBinding.ensureInitialized().platformDispatcher.views.first
      ..physicalSize = const Size(1236, 2745)
      ..devicePixelRatio = 3;
  });

  Future<(AppController, ReconcileController)> setup(WidgetTester tester, {int pending = 0}) async {
    late AppController app;
    late ReconcileController rc;
    await tester.runAsync(() async {
      final repo = MemoryRepository();
      await seedSample(repo);
      final now = DateTime(2026, 11, 24, 10);
      app = AppController(repo, clock: () => now);
      await app.load();
      for (var i = 0; i < pending; i++) {
        final at = now.subtract(Duration(minutes: 10 + i));
        await app.savePayment(
            payee: UpiPayee.manual('shop$i@ybl', 'Shop $i'), totalPaise: 10000, category: 'Food & groceries',
            day: at, upiRef: Entry.appRef(at), pending: true);
      }
      rc = ReconcileController(app, FakeMail());
      await rc.init();
    });
    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: app),
        ChangeNotifierProvider(create: (_) => NavController()),
        ChangeNotifierProvider.value(value: rc),
      ],
      child: const BudgetApp(),
    ));
    await tester.pumpAndSettle();
    return (app, rc);
  }

  testWidgets('☰ opens the menu; Reconcile payments shows what is waiting and opens the screen', (tester) async {
    await setup(tester, pending: 2);
    await tester.tap(find.byTooltip('Menu'));
    await tester.pumpAndSettle();
    expect(find.text('Reconcile payments'), findsOneWidget);
    expect(find.descendant(of: find.byKey(const ValueKey('menu-waiting')), matching: find.text('2')), findsOneWidget,
        reason: 'two payments to confirm');
    expect(find.text('Goals'), findsOneWidget);
    expect(find.text('Settings'), findsOneWidget);
    await tester.tap(find.text('Reconcile payments'));
    await tester.pumpAndSettle();
    expect(find.byType(ReconcileView), findsOneWidget);
  });

  testWidgets('nothing waiting: no count shown', (tester) async {
    await setup(tester);
    await tester.tap(find.byTooltip('Menu'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('menu-waiting')), findsNothing);
  });

  testWidgets('Goals and Settings open from the menu', (tester) async {
    await setup(tester);
    await tester.tap(find.byTooltip('Menu'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Goals'));
    await tester.pumpAndSettle();
    expect(find.byType(GoalsView), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Menu'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();
    expect(find.byType(SettingsView), findsOneWidget);
  });

}
