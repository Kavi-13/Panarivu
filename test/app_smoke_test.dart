import 'package:budget_tracker/app.dart';
import 'package:budget_tracker/controllers/app_controller.dart';
import 'package:budget_tracker/controllers/nav_controller.dart';
import 'package:budget_tracker/data/memory_repository.dart';
import 'package:budget_tracker/core/format.dart';
import 'package:budget_tracker/data/repository.dart';
import 'package:budget_tracker/models/entry.dart';
import 'package:budget_tracker/models/goals.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'support/fixtures.dart';

Future<AppController> _seededApp() async {
  final repo = MemoryRepository();
  await seedSample(repo);
  await repo.setInt(SettingKeys.investGoal, rs(10000));
  final app = AppController(repo, clock: () => DateTime(2026, 11, 24));
  await app.load();
  return app;
}

/// Same provider tree as main.dart, with an in-memory repository.
Widget _shell(AppController app) => MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: app),
        ChangeNotifierProvider(create: (_) => NavController()),
      ],
      child: const BudgetApp(),
    );

void main() {
  setUp(() {
    final binding = TestWidgetsFlutterBinding.ensureInitialized();
    // A common Android phone: 412 × 915 logical pixels. (The test font draws every
    // glyph as a full square, ~1.6× wider than the app font, so narrower sizes
    // report overflows that don't happen on a device.)
    binding.platformDispatcher.views.first
      ..physicalSize = const Size(1236, 2745)
      ..devicePixelRatio = 3;
  });
  tearDown(() => TestWidgetsFlutterBinding.instance.platformDispatcher.views.first
    ..resetPhysicalSize()
    ..resetDevicePixelRatio());

  Finder tab(String label) => find.descendant(of: find.byType(NavigationBar), matching: find.text(label));

  testWidgets('every tab renders and quick entry opens and closes', (tester) async {
    final app = await _seededApp();
    await tester.pumpWidget(_shell(app));
    await tester.pumpAndSettle();
    expect(find.text('Safe to spend'), findsOneWidget);

    for (final label in ['Insights', 'Budgets', 'Invest', 'People', 'Home']) {
      await tester.tap(tab(label));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: 'tab $label');
    }

    await tester.tap(find.byTooltip('Quick entry for today'));
    await tester.pumpAndSettle();
    expect(find.text('Saved'), findsOneWidget); // the 24th already has an entry
    expect(find.text('Expenses'), findsOneWidget);

    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    expect(find.text('Expenses'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Today from an earlier month switches back so today\'s entries show', (tester) async {
    final app = await _seededApp();
    await tester.pumpWidget(_shell(app));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Previous month'));
    await tester.pumpAndSettle();
    expect(app.month, DateTime(2026, 10));
    expect(find.text('October 2026'), findsOneWidget);

    await tester.tap(find.byTooltip('Quick entry for today'));
    await tester.pumpAndSettle();
    expect(app.month, DateTime(2026, 11));
    expect(find.text('Saved'), findsOneWidget);

    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('Insights has This month, Trends and Mindset tabs', (tester) async {
    final app = await _seededApp();
    await tester.pumpWidget(_shell(app));
    await tester.pumpAndSettle();
    await tester.tap(tab('Insights'));
    await tester.pumpAndSettle();
    // This month (spec M7): headline, money row, categories, More; no payday chip.
    expect(find.text('Today'), findsOneWidget);
    // Spec Part 4c C4: card titles state the finding.
    expect(find.textContaining(' of spending'), findsOneWidget);
    expect(find.textContaining('is still cash'), findsOneWidget);
    expect(find.textContaining('Payday'), findsNothing);
    final showAll = find.text('Show all 6');
    await tester.dragUntilVisible(showAll, find.byType(Scrollable).hitTestable().first, const Offset(0, -300));
    await tester.tap(showAll);
    await tester.pumpAndSettle();
    expect(find.text('Show all 6'), findsNothing);
    final more = find.textContaining('More');
    await tester.dragUntilVisible(more, find.byType(Scrollable).hitTestable().first, const Offset(0, -300));
    await tester.tap(more);
    await tester.pumpAndSettle();
    expect(find.text('This month in detail'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Trends'));
    await tester.pumpAndSettle();
    expect(find.text('Cash left'), findsWidgets);
    expect(find.textContaining('Mini bars'), findsOneWidget);
    await tester.tap(find.text('3 months'));
    await tester.pumpAndSettle();
    expect(find.textContaining('of spending over 3 months'), findsOneWidget);
    await tester.tap(find.text('Mindset'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('Insights: goal card opens Goal pace with the plan and a pace line per target', (tester) async {
    final app = await _seededApp();
    await app.saveGoal(Goal(
      name: 'New bike',
      startDay: dayKey(DateTime(2026, 5, 1)),
      targetDay: dayKey(DateTime(2027, 5, 1)),
      onHome: false,
      targets: [GoalTarget(category: 'Mutual fund SIP', amount: rs(60000))],
    ));
    await tester.pumpWidget(_shell(app));
    await tester.pumpAndSettle();
    await tester.tap(tab('Insights'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('This month'));
    await tester.pumpAndSettle();
    final card = find.text('GOALS');
    await tester.dragUntilVisible(card, find.byType(Scrollable).hitTestable().first, const Offset(0, -300));
    expect(find.textContaining('Goals need '), findsOneWidget);
    await tester.drag(find.byType(Scrollable).hitTestable().first, const Offset(0, -300));
    await tester.pumpAndSettle();
    await tester.tap(card);
    await tester.pumpAndSettle();
    expect(find.text('Goal pace'), findsOneWidget);
    expect(find.text('Goals need each month'), findsOneWidget);
    expect(find.text('New bike'), findsOneWidget);
    expect(find.textContaining(RegExp(r'(ahead of|behind) pace')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('People: open a person, remind asks for a WhatsApp number', (tester) async {
    final app = await _seededApp();
    await tester.pumpWidget(_shell(app));
    await tester.pumpAndSettle();
    await tester.tap(tab('People'));
    await tester.pumpAndSettle();
    expect(find.text('Remind on WhatsApp'), findsOneWidget);

    await tester.tap(find.text('Ravi Kumar'));
    await tester.pumpAndSettle();
    expect(find.text('History'), findsOneWidget);
    expect(find.text('Add number'), findsOneWidget);

    // Got paid: full balance prefilled, saved today, Ravi settled.
    await tester.tap(find.text('Got paid'));
    await tester.pumpAndSettle();
    expect(find.text('Ravi paid you'), findsOneWidget);
    await tester.tap(find.textContaining('Save · Today'));
    await tester.pumpAndSettle();
    expect(app.ledger.of(app.people.single.id)!.owesYou, 0);
    expect(find.text('Got paid'), findsNothing);
    await app.saveEntries([Entry(kind: EntryKind.lent, amountPaise: 150000, day: dayKey(app.today), personId: app.people.single.id)], const []);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Remind on WhatsApp'));
    await tester.pumpAndSettle();
    expect(find.text('No WhatsApp number · tap to add'), findsOneWidget);
    expect(find.text('Pick people'), findsOneWidget); // nothing sendable yet

    await app.updatePerson(app.people.single.id!, name: 'Ravi Kumar', phone: '98400 12345');
    await tester.pumpAndSettle();
    await tester.tap(find.byType(Checkbox));
    await tester.pumpAndSettle();
    expect(find.text('Send to 1 person'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
