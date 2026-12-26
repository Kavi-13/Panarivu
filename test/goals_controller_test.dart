import 'package:budget_tracker/controllers/app_controller.dart';
import 'package:budget_tracker/controllers/goal_edit_controller.dart';
import 'package:budget_tracker/controllers/quick_entry_controller.dart';
import 'package:budget_tracker/controllers/view_models.dart';
import 'package:budget_tracker/core/format.dart';
import 'package:budget_tracker/data/memory_repository.dart';
import 'package:budget_tracker/models/categories.dart';
import 'package:budget_tracker/models/entry.dart';
import 'package:budget_tracker/models/goals.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fixtures.dart';

final today = DateTime(2026, 12, 26);
DateTime clock() => today;

Goal wedding({bool home = true}) => Goal(
      name: "  Amma & Appa's 60th wedding ",
      startDay: dayKey(DateTime(2026, 1, 1)),
      targetDay: dayKey(DateTime(2027, 8, 15)),
      onHome: home,
      targets: [const GoalTarget(category: 'Gold', amount: 8000), GoalTarget(category: 'Cash', amount: rs(60000))],
    );

void main() {
  late MemoryRepository repo;
  late AppController app;
  setUp(() async {
    repo = MemoryRepository();
    app = AppController(repo, clock: clock);
    await app.load();
    await app.addCategory('Gold', Need.want, type: MasterType.investment); // grams by default (suggestion)
    await app.addCategory('Cash', Need.want, type: MasterType.investment);
  });

  test('suggested gold and silver types are counted in grams; others in rupees unless chosen', () async {
    expect(app.unitOf('Gold'), MeasureUnit.grams);
    expect(app.unitOf('gold'), MeasureUnit.grams, reason: 'names match any case');
    expect(app.unitOf('Cash'), MeasureUnit.rupees);
    expect(app.unitOf('Not a type'), MeasureUnit.rupees);
    await app.addCategory('Silver coins', Need.want, type: MasterType.investment, unit: MeasureUnit.grams);
    expect(app.unitOf('Silver coins'), MeasureUnit.grams);
    await app.addCategory('Silver', Need.want, type: MasterType.investment);
    expect(app.unitOf('Silver'), MeasureUnit.grams);
  });

  test('saveGoal trims the name, saves, and shows progress from linked investments', () async {
    expect(await app.saveGoal(wedding()), isNull);
    final g = app.goals.single;
    expect(g.name, "Amma & Appa's 60th wedding");
    await app.saveEntries([
      Entry(kind: EntryKind.investment, amountPaise: rs(7800), day: dayKey(DateTime(2026, 2, 10)), category: 'Gold', quantityMg: 3500, goalId: g.id),
      Entry(kind: EntryKind.investment, amountPaise: rs(24000), day: dayKey(DateTime(2026, 4, 4)), category: 'Cash', goalId: g.id),
      Entry(kind: EntryKind.investment, amountPaise: rs(500), day: dayKey(DateTime(2026, 4, 4)), category: 'Cash'), // no goal
    ], const []);
    final p = app.goalProgress.single;
    expect([for (final t in p.targets) t.have], [3500, rs(24000)]);
    expect([for (final t in p.targets) t.unit], [MeasureUnit.grams, MeasureUnit.rupees]);
    expect(p.monthsLeft, 7);
  });

  test('saveGoal refuses a goal that fails the checks and saves nothing', () async {
    expect(await app.saveGoal(wedding().copyWith(name: ' ')), 'Give the goal a name');
    expect(await app.saveGoal(wedding().copyWith(targets: [])), 'Add at least one target');
    expect(app.goals, isEmpty);
  });

  test('Home shows goals switched on; the switch saves', () async {
    await app.saveGoal(wedding());
    await app.saveGoal(wedding(home: false).copyWith(name: 'Emergency fund'));
    expect([for (final p in app.homeGoals) p.goal.name], ["Amma & Appa's 60th wedding"]);
    final fund = app.goals.firstWhere((g) => g.name == 'Emergency fund');
    await app.setGoalOnHome(fund, true);
    expect(app.homeGoals.length, 2);
    expect((await repo.goals()).firstWhere((g) => g.name == 'Emergency fund').onHome, isTrue);
  });

  test('deleteGoal removes it; its investments stay without the link', () async {
    await app.saveGoal(wedding());
    final g = app.goals.single;
    await app.saveEntries([
      Entry(kind: EntryKind.investment, amountPaise: rs(100), day: dayKey(today), category: 'Cash', goalId: g.id),
    ], const []);
    await app.deleteGoal(g.id!);
    expect(app.goals, isEmpty);
    expect((await repo.entriesOfKinds({EntryKind.investment})).single.goalId, isNull);
  });

  test('goalsForInvestment: goals that need the category, have started and are not finished', () async {
    await app.saveGoal(wedding());
    // Date passed but not reached: still offered (it keeps counting).
    await app.saveGoal(wedding().copyWith(name: 'Old', targetDay: dayKey(DateTime(2026, 6, 30))));
    expect([for (final g in app.goalsForInvestment('Cash', today)) g.name], ['Old', "Amma & Appa's 60th wedding"]);
    // Once finished it is no longer offered.
    final old = app.goals.firstWhere((g) => g.name == 'Old');
    await app.saveGoal(old.copyWith(targets: [GoalTarget(category: 'Cash', amount: rs(100))]));
    await app.saveEntries([Entry(kind: EntryKind.investment, amountPaise: rs(100), day: dayKey(DateTime(2026, 3, 1)), category: 'Cash', goalId: old.id)], []);
    expect([for (final g in app.goalsForInvestment('Cash', today)) g.name], ["Amma & Appa's 60th wedding"]);
    expect(app.goalsForInvestment('FD / RD', today), isEmpty);
  });

  group('GoalEditController', () {
    test('a new goal starts today, targets a year later, one empty target, on Home', () {
      final d = GoalEditController(app);
      expect(d.isNew, isTrue);
      expect(d.start, today);
      expect(d.target, DateTime(2027, 12, 26));
      expect(d.onHome, isTrue);
      expect(d.targets.length, 1);
      expect(d.targets.single.category, isNull);
    });

    test('each target reads its unit from its category; save stores paise or milligrams', () async {
      final d = GoalEditController(app)..name = "Amma & Appa's 60th wedding";
      d.setCategory(0, 'Gold');
      d.setAmount(0, '8');
      d.addTarget();
      d.setCategory(1, 'Cash');
      d.setAmount(1, '60,000');
      expect([for (final t in d.targets) d.unitOf(t)], [MeasureUnit.grams, MeasureUnit.rupees]);
      expect(await d.save(), isTrue);
      expect(app.goals.single.targets, [const GoalTarget(category: 'Gold', amount: 8000), GoalTarget(category: 'Cash', amount: rs(60000))]);
    });

    test('blank target rows are ignored; problems are shown, nothing saved', () async {
      final d = GoalEditController(app)..name = 'X';
      d.addTarget(); // two blank rows
      expect(await d.save(), isFalse);
      expect(d.error, 'Add at least one target');
      d.setCategory(0, 'Gold');
      expect(await d.save(), isFalse);
      expect(d.error, 'Enter an amount for Gold');
      d.setAmount(0, '1.2345');
      expect(await d.save(), isFalse, reason: 'finer than 1 mg');
      expect(app.goals, isEmpty);
    });

    test('editing keeps the id and loads amounts back as text; delete works', () async {
      await app.saveGoal(wedding());
      final d = GoalEditController(app, existing: app.goals.single);
      expect(d.isNew, isFalse);
      expect([for (final t in d.targets) t.amountText], ['8', '60000']);
      d.removeTarget(0);
      expect(await d.save(), isTrue);
      expect(app.goals.single.targets.length, 1);
      await d.delete();
      expect(app.goals, isEmpty);
    });
  });

  group('adding an investment (quick entry)', () {
    const inv = EntrySection.investment;
    late QuickEntryController q;
    setUp(() async {
      await app.saveGoal(wedding());
      await app.saveGoal(wedding(home: false).copyWith(
          name: 'Emergency fund', targets: [GoalTarget(category: 'Cash', amount: rs(300000))]));
      await app.addCategory('FD / RD', Need.want, type: MasterType.investment);
      q = QuickEntryController(app, today);
    });

    test('a gram type asks for grams; the only goal that needs it is picked for you', () async {
      q.setCategory(inv, 0, 'Gold');
      q.setAmount(inv, 0, '7800');
      final row = q.rows[inv]!.single;
      expect(q.unitOf(row), MeasureUnit.grams);
      expect(row.error, 'Enter the grams bought');
      q.setGrams(inv, 0, '1.5');
      expect(row.error, isNull);
      expect([for (final g in q.goalsFor(row)) g.name], ["Amma & Appa's 60th wedding"]);
      expect(row.goalId, app.goals.firstWhere((g) => g.name.startsWith('Amma')).id);
      expect(await q.save(), 1);
      final e = (await repo.entriesOfKinds({EntryKind.investment})).single;
      expect((e.amountPaise, e.quantityMg, e.goalId), (rs(7800), 1500, row.goalId));
      expect(app.progressOf(e.goalId!)!.targets.first.have, 1500);
    });

    test('with more than one goal you choose (none by default); No goal is allowed', () async {
      q.setCategory(inv, 0, 'Cash');
      final row = q.rows[inv]!.single;
      expect([for (final g in q.goalsFor(row)) g.name], ["Amma & Appa's 60th wedding", 'Emergency fund']);
      expect(row.goalId, isNull);
      final fund = q.goalsFor(row).last;
      q.setGoal(inv, 0, fund.id);
      expect(row.goalId, fund.id);
      q.setGoal(inv, 0, null);
      expect(row.goalId, isNull);
      expect(q.unitOf(row), MeasureUnit.rupees);
      q.setAmount(inv, 0, '500');
      expect(row.error, isNull, reason: 'rupee types need no grams');
    });

    test('a type no goal needs shows no goals; changing type drops a goal that no longer fits', () async {
      q.setCategory(inv, 0, 'Gold');
      final row = q.rows[inv]!.single;
      expect(row.goalId, isNotNull);
      q.setCategory(inv, 0, 'FD / RD');
      expect(q.goalsFor(row), isEmpty);
      expect(row.goalId, isNull);
      q.setAmount(inv, 0, '5000');
      q.setGrams(inv, 0, '2'); // typed before switching type: ignored for rupee types
      expect(await q.save(), 1);
      final e = (await repo.entriesOfKinds({EntryKind.investment})).single;
      expect((e.quantityMg, e.goalId), (null, null));
    });
  });

  group('changing a type\'s unit', () {
    BudgetCategory type(String n) => app.masterNamed(MasterType.investment, n)!;

    test('is refused while a goal uses the type, so 8 g never turns into ₹80', () async {
      await app.saveGoal(wedding());
      await expectLater(app.updateCategory(type('Gold').copyWith(unit: MeasureUnit.rupees)), throwsArgumentError);
      expect(type('Gold').unit, MeasureUnit.grams);
      expect(app.goalProgress.single.targets.first.unit, MeasureUnit.grams);
    });

    test('is refused once grams are saved on an investment of that type', () async {
      await app.saveEntries([Entry(kind: EntryKind.investment, amountPaise: rs(7000), day: dayKey(today), category: 'Gold', quantityMg: 1000)], []);
      await expectLater(app.updateCategory(type('Gold').copyWith(unit: MeasureUnit.rupees)), throwsArgumentError);
    });

    test('is allowed when nothing depends on it; renaming stays allowed with a goal', () async {
      await app.updateCategory(type('Cash').copyWith(unit: MeasureUnit.grams));
      expect(type('Cash').unit, MeasureUnit.grams);
      await app.saveGoal(wedding());
      await app.updateCategory(type('Gold').copyWith(name: 'Gold coins'));
      expect(app.goals.single.targets.first.category, 'Gold coins');
    });

    test('quick entry follows the type\'s current unit, even if it changed after picking', () async {
      final q = QuickEntryController(app, today);
      q.setCategory(EntrySection.investment, 0, 'Cash');
      final row = q.rows[EntrySection.investment]!.single;
      expect(row.needsGrams, isFalse);
      await app.updateCategory(type('Cash').copyWith(unit: MeasureUnit.grams));
      expect(row.needsGrams, isTrue);
      q.setAmount(EntrySection.investment, 0, '100');
      expect(row.error, 'Enter the grams bought');
    });
  });

  group('goal pace lines (spec Part 4c G1)', () {
    test('no goals: no headline', () {
      expect(app.goalsHeadline, isNull);
    });

    test('a goal with nothing put in after a year is behind; the need line adds rupees, grams apart', () async {
      await app.saveGoal(wedding());
      expect(app.goalsHeadline, startsWith('Behind: '));
      expect(app.goalsHeadline, endsWith("behind on Amma & Appa's 60th wedding"));
      final cash = app.goalProgress.single.targets.last.perMonth!;
      expect(app.goalsNeedLine, 'Goals need ${inr(cash)} a month + 1.15 g. You linked ₹0 a month lately.');
    });
  });

  test('the headline names the goal furthest behind, not the nearest', () async {
    await app.saveGoal(wedding());
    await app.saveGoal(Goal(
      name: 'Near and nearly done', // nearest date, but only ~41% of the way behind vs ~61%
      startDay: dayKey(DateTime(2026, 12, 1)),
      targetDay: dayKey(DateTime(2027, 1, 31)),
      onHome: false,
      targets: [GoalTarget(category: 'Cash', amount: rs(100))],
    ));
    expect(app.goalsHeadline, contains("Amma & Appa's 60th wedding"));
  });
}
