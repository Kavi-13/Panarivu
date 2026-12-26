import 'package:budget_tracker/app.dart';
import 'package:budget_tracker/controllers/app_controller.dart';
import 'package:budget_tracker/controllers/goal_edit_controller.dart';
import 'package:budget_tracker/controllers/nav_controller.dart';
import 'package:budget_tracker/core/format.dart';
import 'package:budget_tracker/data/memory_repository.dart';
import 'package:budget_tracker/models/categories.dart';
import 'package:budget_tracker/models/goals.dart';
import 'package:budget_tracker/views/goals_view.dart';
import 'package:budget_tracker/views/quick_entry_view.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'support/fixtures.dart';

final today = DateTime(2026, 12, 26);

Future<AppController> appWithGoal({bool home = true}) async {
  final app = AppController(MemoryRepository(), clock: () => today);
  await app.load();
  await app.addCategory('Gold', Need.want, type: MasterType.investment);
  await app.addCategory('Cash', Need.want, type: MasterType.investment);
  await app.saveGoal(Goal(
    name: "Amma & Appa's 60th wedding",
    startDay: dayKey(DateTime(2026, 1, 1)),
    targetDay: dayKey(DateTime(2027, 8, 15)),
    onHome: home,
    targets: [const GoalTarget(category: 'Gold', amount: 8000), GoalTarget(category: 'Cash', amount: rs(60000))],
  ));
  return app;
}

Widget wrap(AppController app, Widget child) => MultiProvider(
      providers: [ChangeNotifierProvider.value(value: app), ChangeNotifierProvider(create: (_) => NavController())],
      child: MaterialApp(home: child),
    );

void main() {
  setUp(() {
    TestWidgetsFlutterBinding.ensureInitialized().platformDispatcher.views.first
      ..physicalSize = const Size(1236, 2745)
      ..devicePixelRatio = 3;
  });
  tearDown(() => TestWidgetsFlutterBinding.instance.platformDispatcher.views.first
    ..resetPhysicalSize()
    ..resetDevicePixelRatio());

  testWidgets('Goals list shows each target in its unit; the Home switch saves', (tester) async {
    final app = await appWithGoal(home: false);
    await tester.pumpWidget(wrap(app, const GoalsView()));
    await tester.pumpAndSettle();
    expect(find.text("Amma & Appa's 60th wedding"), findsOneWidget);
    expect(find.text('0 g of 8 g', findRichText: true), findsOneWidget);
    expect(find.text('₹0 of ₹60,000', findRichText: true), findsOneWidget);
    expect(find.text('0% · 1.15 g a month'), findsOneWidget); // 8 g / 7 months, rounded up to 0.01 g
    expect(find.text('7 months left'), findsOneWidget);
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    expect(app.goals.single.onHome, isTrue);
    expect(find.text('1 goal · 1 shown on Home'), findsOneWidget);
  });

  testWidgets('Home board shows a goal switched on', (tester) async {
    final app = await appWithGoal();
    await tester.pumpWidget(MultiProvider(
      providers: [ChangeNotifierProvider.value(value: app), ChangeNotifierProvider(create: (_) => NavController())],
      child: const BudgetApp(),
    ));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text("Amma & Appa's 60th wedding"), 300, scrollable: find.byType(Scrollable).first);
    expect(find.text("Amma & Appa's 60th wedding"), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('New goal: name, a gram target, save', (tester) async {
    final app = await appWithGoal();
    final c = GoalEditController(app)..setCategory(0, 'Gold');
    await tester.pumpWidget(wrap(app, ChangeNotifierProvider.value(value: c, child: const GoalEditView())));
    await tester.pumpAndSettle();
    expect(find.text('Grams'), findsOneWidget, reason: 'Gold is counted in grams');
    await tester.enterText(find.widgetWithText(TextField, 'Goal name'), 'Diwali coins');
    await tester.enterText(find.widgetWithText(TextField, 'Grams'), '2.5');
    await tester.tap(find.text('Save goal'));
    await tester.pumpAndSettle();
    final g = app.goals.firstWhere((g) => g.name == 'Diwali coins');
    expect(g.targets, const [GoalTarget(category: 'Gold', amount: 2500)]);
  });

  testWidgets('New goal with nothing filled shows why it was not saved', (tester) async {
    final app = await appWithGoal();
    await tester.pumpWidget(wrap(app, ChangeNotifierProvider(create: (_) => GoalEditController(app), child: const GoalEditView())));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save goal'));
    await tester.pumpAndSettle();
    expect(find.text('Give the goal a name'), findsOneWidget);
    expect(app.goals.length, 1);
  });

  testWidgets('Quick entry: a gold investment asks for grams and offers the goal', (tester) async {
    final app = await appWithGoal();
    await tester.pumpWidget(wrap(app, Builder(builder: (context) {
      return Scaffold(body: Center(child: TextButton(onPressed: () => showQuickEntry(context, today), child: const Text('open'))));
    })));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Investment'));
    await tester.pumpAndSettle();
    // pick Gold in the investment row's link field
    await tester.tap(find.text('Pick').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Gold').last);
    await tester.pumpAndSettle();
    expect(find.text('Grams of Gold bought'), findsOneWidget);
    expect(find.text('For goal'), findsOneWidget);
    final chip = tester.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, "Amma & Appa's 60th wedding"));
    expect(chip.selected, isTrue, reason: 'the only goal that needs gold is picked');
    expect(tester.takeException(), isNull);
  });

  testWidgets('removing a middle target keeps the other amounts in their own rows', (tester) async {
    final app = await appWithGoal();
    await app.addCategory('Silver', Need.want, type: MasterType.investment);
    final c = GoalEditController(app)
      ..setCategory(0, 'Gold')
      ..setAmount(0, '8')
      ..addTarget()
      ..setCategory(1, 'Silver')
      ..setAmount(1, '250')
      ..addTarget()
      ..setCategory(2, 'Cash')
      ..setAmount(2, '60000');
    await tester.pumpWidget(wrap(app, ChangeNotifierProvider.value(value: c, child: const GoalEditView())));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Remove target').at(1));
    await tester.pumpAndSettle();
    expect([for (final t in c.targets) t.category], ['Gold', 'Cash']);
    final shown = [
      for (final f in tester.widgetList<TextField>(find.byType(TextField)))
        if (f.decoration?.labelText != 'Goal name') f.controller!.text,
    ];
    expect(shown, ['8', '60000']);
  });
}
