import 'package:budget_tracker/controllers/app_controller.dart';
import 'package:budget_tracker/controllers/nav_controller.dart';
import 'package:budget_tracker/controllers/quick_entry_controller.dart';
import 'package:budget_tracker/controllers/view_models.dart';
import 'package:budget_tracker/core/format.dart';
import 'package:budget_tracker/data/memory_repository.dart';
import 'package:budget_tracker/data/repository.dart';
import 'package:budget_tracker/models/categories.dart';
import 'package:budget_tracker/models/entry.dart';
import 'package:budget_tracker/models/insights.dart';
import 'package:budget_tracker/models/ledger.dart';
import 'package:budget_tracker/models/mindset/month_history.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fixtures.dart';

DateTime clock() => DateTime(2026, 11, 24);

Future<AppController> loaded([MemoryRepository? repo]) async {
  final app = AppController(repo ?? MemoryRepository(), clock: clock);
  await app.load();
  return app;
}

void main() {
  group('AppController', () {
    test('load computes summary for the clock month', () async {
      final repo = MemoryRepository();
      await repo.saveEntries([exp(500, n(3)), inc(1000, n(1)), exp(99, DateTime(2026, 10, 31))]);
      final app = AppController(repo, clock: clock);
      expect(app.loading, isTrue);
      await app.load();
      expect(app.loading, isFalse);
      expect(app.month, DateTime(2026, 11));
      expect(app.summary.isCurrentMonth, isTrue);
      expect(app.summary.spent, rs(500));
      expect(app.summary.income, rs(1000));
      expect(app.trend.length, 6);
      expect(app.trend[4].spent, rs(99));
      expect(app.canGoForward, isFalse);
    });

    test('changeMonth(-1) then canGoForward; cannot go past current month', () async {
      final repo = MemoryRepository();
      await repo.saveEntries([exp(99, DateTime(2026, 10, 31))]);
      final app = await loaded(repo);
      await app.changeMonth(-1);
      expect(app.month, DateTime(2026, 10));
      expect(app.canGoForward, isTrue);
      expect(app.summary.spent, rs(99));
      expect(app.summary.isPastMonth, isTrue);
      await app.changeMonth(1);
      expect(app.month, DateTime(2026, 11));
      expect(app.canGoForward, isFalse);
      var notified = 0;
      app.addListener(() => notified++);
      await app.changeMonth(1);
      expect(app.month, DateTime(2026, 11));
      expect(notified, 0);
    });

    test('changeMonth across a year boundary', () async {
      final app = await loaded();
      await app.changeMonth(-11);
      expect(app.month, DateTime(2025, 12));
      await app.changeMonth(-1);
      expect(app.month, DateTime(2025, 11));
    });

    test('setBudget / setInvestGoal persist and reload', () async {
      final repo = MemoryRepository();
      final app = await loaded(repo);
      await app.setBudget('Outing', rs(2000));
      await app.setInvestGoal(rs(7500));
      expect(app.budgets, {'Outing': rs(2000)});
      expect(app.summary.budgetTotal, rs(2000));
      expect(app.investGoal, rs(7500));
      final fresh = await loaded(repo);
      expect(fresh.budgets, {'Outing': rs(2000)});
      expect(fresh.investGoal, rs(7500));
      expect(await repo.getInt(SettingKeys.investGoal), rs(7500));
      expect(await repo.budgets(202611), {'Outing': rs(2000)});
      await app.setBudget('Outing', 0);
      expect(app.budgets, isEmpty);
    });

    test('saveEntries clears no-spend for that day', () async {
      final app = await loaded();
      await app.setNoSpend(n(20), true);
      expect(app.isNoSpend(n(20)), isTrue);
      expect(app.summary.noSpendDayList, [20]);
      await app.saveEntries([exp(120, n(20))], []);
      expect(app.isNoSpend(n(20)), isFalse);
      expect(app.entriesOn(n(20)).single.amountPaise, rs(120));
      expect(app.summary.dayState(20).name, 'logged');
    });

    test('deleteEntry reloads', () async {
      final app = await loaded();
      await app.saveEntries([exp(120, n(20))], []);
      await app.deleteEntry(app.entriesOn(n(20)).single.id!);
      expect(app.summary.spent, 0);
    });

    test('ledger and investments load from all time', () async {
      final repo = MemoryRepository();
      await repo.saveEntries([
        e(EntryKind.lent, 3500, DateTime(2025, 1, 17), person: -1),
        inv(1000, DateTime(2024, 3, 1)),
      ], newPeople: [const Person(name: 'Ravi')]);
      final app = await loaded(repo);
      expect(app.people.single.name, 'Ravi');
      expect(app.ledger.totalOwedToYou, rs(3500));
      expect(app.investment.total, rs(1000));
      expect(app.personById(app.people.single.id)!.name, 'Ravi');
    });
  });

  group('AppController budgets per month', () {
    late MemoryRepository repo;
    setUp(() async {
      repo = MemoryRepository();
      await repo.addCategory('Outing', Need.want);
      await repo.addCategory('Transport', Need.need);
    });

    test('each month shows its own limits', () async {
      await repo.setBudget(202610, 'Outing', rs(1000));
      await repo.setBudget(202611, 'Outing', rs(3000));
      await repo.setBudget(202611, 'Transport', rs(500));
      final app = await loaded(repo);
      expect(app.budgets, {'Outing': rs(3000), 'Transport': rs(500)});
      expect(app.summary.budgetTotal, rs(3500));
      await app.changeMonth(-1);
      expect(app.budgets, {'Outing': rs(1000)});
      expect(app.summary.budgetTotal, rs(1000));
    });

    test('setBudget writes only the viewed month', () async {
      final app = await loaded(repo);
      await app.changeMonth(-1);
      await app.setBudget('Outing', rs(700));
      expect(app.budgets, {'Outing': rs(700)});
      expect(await repo.budgets(202610), {'Outing': rs(700)});
      expect(await repo.budgets(202611), isEmpty);
      await app.changeMonth(1);
      expect(app.budgets, isEmpty);
    });

    test('previousBudgetMonth / canCopyBudgets / copyPreviousBudgets', () async {
      final app = await loaded(repo);
      expect(app.previousBudgetMonth, isNull);
      expect(app.canCopyBudgets, isFalse);
      expect(await app.copyPreviousBudgets(), 0);

      await repo.setBudget(202609, 'Outing', rs(100));
      await repo.setBudget(202609, 'Transport', rs(200));
      await app.load();
      expect(app.previousBudgetMonth, DateTime(2026, 9));
      expect(app.canCopyBudgets, isTrue);

      expect(await app.copyPreviousBudgets(), 2);
      expect(app.budgets, {'Outing': rs(100), 'Transport': rs(200)});
      expect(app.canCopyBudgets, isFalse, reason: 'month already has limits');
      expect(await repo.budgets(202609), {'Outing': rs(100), 'Transport': rs(200)});
      expect(await app.copyPreviousBudgets(), 0, reason: 'idempotent');

      // October (no limits) offers September too
      await app.changeMonth(-1);
      expect(app.previousBudgetMonth, DateTime(2026, 9));
      expect(app.canCopyBudgets, isTrue);
    });

    test('copyPreviousBudgets keeps limits already set in the viewed month', () async {
      await repo.setBudget(202610, 'Outing', rs(100));
      await repo.setBudget(202610, 'Transport', rs(200));
      await repo.setBudget(202611, 'Outing', rs(999));
      final app = await loaded(repo);
      expect(app.canCopyBudgets, isFalse);
      expect(app.previousBudgetMonth, DateTime(2026, 10));
      expect(await app.copyPreviousBudgets(), 1);
      expect(app.budgets, {'Outing': rs(999), 'Transport': rs(200)});
    });
  });

  group('AppController categories', () {
    test('addCategory cleans the name and reloads', () async {
      final app = await loaded();
      var notified = 0;
      app.addListener(() => notified++);
      final c = await app.addCategory('  Pet   care ', Need.need);
      expect(c.name, 'Pet care');
      expect(app.categories.single.name, 'Pet care');
      expect(app.categoryNamed('pet CARE')!.kind, Need.need);
      expect(notified, greaterThan(0));
    });

    test('addCategory with a bad name throws ArgumentError and saves nothing', () async {
      final repo = MemoryRepository();
      final app = await loaded(repo);
      await expectLater(app.addCategory('   ', Need.want), throwsArgumentError);
      await expectLater(app.addCategory('x' * 31, Need.want), throwsArgumentError);
      expect(await repo.categories(), isEmpty);
    });

    test('duplicate (any case, extra spaces) throws DuplicateCategoryError', () async {
      final app = await loaded();
      await app.addCategory('Outing', Need.want);
      await expectLater(app.addCategory(' outing ', Need.need), throwsA(isA<DuplicateCategoryError>()));
      expect(app.categories.length, 1);
    });

    test('updateCategory with a bad name throws ArgumentError', () async {
      final app = await loaded();
      final c = await app.addCategory('Outing', Need.want);
      await expectLater(app.updateCategory(c.copyWith(name: ' ')), throwsArgumentError);
      expect(app.categories.single.name, 'Outing');
    });

    test('rename carries limits of every month and past spend', () async {
      final repo = MemoryRepository();
      final app = await loaded(repo);
      final c = await app.addCategory('Outing', Need.want);
      await app.setBudget('Outing', rs(3000));
      await repo.setBudget(202610, 'Outing', rs(1000));
      await app.saveEntries([exp(500, n(3), 'Outing')], []);

      await app.updateCategory(c.copyWith(name: ' Going  out '));
      expect(app.categories.single.name, 'Going out');
      expect(app.budgets, {'Going out': rs(3000)});
      expect(app.summary.spentByCategory, {'Going out': rs(500)});
      expect(await repo.budgets(202610), {'Going out': rs(1000)});
      final line = app.budgetLines.single;
      expect((line.category.name, line.spent, line.limit), ('Going out', rs(500), rs(3000)));
    });

    test('re-tag changes needs/wants of the month', () async {
      final app = await loaded();
      final c = await app.addCategory('Gym', Need.want);
      await app.saveEntries([inc(1000, n(1)), exp(100, n(2), 'Gym')], []);
      expect(app.summary.wantsRatio, closeTo(0.1, 1e-9));
      await app.updateCategory(c.copyWith(kind: Need.need));
      expect(app.summary.needsRatio, closeTo(0.1, 1e-9));
      expect(app.summary.wantsRatio, 0);
    });

    test('budgetLines: active always; archived only with spend or limit; unknown names too', () async {
      final repo = MemoryRepository();
      final app = await loaded(repo);
      await app.addCategory('Food', Need.need);
      final gym = await app.addCategory('Gym', Need.want);
      final old = await app.addCategory('Old club', Need.want);
      await app.updateCategory(gym.copyWith(archived: true));
      await app.updateCategory(old.copyWith(archived: true));

      expect(app.budgetLines.map((l) => l.category.name), ['Food']);
      expect(app.activeCategoryNames, ['Food']);

      // archived Gym with spend this month shows again
      await app.saveEntries([exp(200, n(5), 'Gym')], []);
      expect(app.budgetLines.map((l) => l.category.name), ['Food', 'Gym']);
      expect(app.budgetLines.last.spent, rs(200));
      expect(app.budgetLines.last.category.archived, isTrue);

      // archived Old club with only a limit shows too
      await app.setBudget('Old club', rs(50));
      expect(app.budgetLines.map((l) => l.category.name), ['Food', 'Gym', 'Old club']);

      // a name with no category record (old data) still shows, as a want
      await app.saveEntries([exp(30, n(6), 'Mystery')], []);
      final mystery = app.budgetLines.firstWhere((l) => l.category.name == 'Mystery');
      expect((mystery.spent, mystery.limit, mystery.category.kind, mystery.category.id), (rs(30), 0, Need.want, null));

      // totals add up: every rupee spent appears in exactly one line
      expect(app.budgetLines.fold<int>(0, (a, l) => a + l.spent), app.summary.spent);
      expect(app.budgetLines.fold<int>(0, (a, l) => a + l.limit), app.summary.budgetTotal);

      // a past month without Gym spend hides it again
      await app.changeMonth(-1);
      expect(app.budgetLines.map((l) => l.category.name), ['Food']);
    });
  });

  group('AppController master data', () {
    test('masters hold every type; categories is expense only', () async {
      final app = await loaded();
      await app.addCategory('Family', Need.need);
      await app.addCategory('Family', Need.want, type: MasterType.income);
      await app.addCategory('Stocks', Need.want, type: MasterType.investment);
      expect(app.masters.length, 3);
      expect(app.categories.map((c) => (c.name, c.type)), [('Family', MasterType.expense)]);
      expect(app.mastersOf(MasterType.income).single.name, 'Family');
      expect(app.masterNamed(MasterType.investment, 'stocks')!.name, 'Stocks');
      expect(app.masterNamed(MasterType.income, 'Stocks'), isNull);
      expect(app.categoryNamed('Family')!.type, MasterType.expense);
    });

    test('addCategory: investment types get the default liquidity; others get none', () async {
      final app = await loaded();
      final ppf = await app.addCategory('PPF', Need.want, type: MasterType.investment);
      final ef = await app.addCategory('Emergency fund', Need.want, type: MasterType.investment);
      final crypto = await app.addCategory('Crypto', Need.want, type: MasterType.investment);
      final fd = await app.addCategory('FD / RD', Need.want, type: MasterType.investment, liquidity: Liquidity.locked);
      expect(ppf.liquidity, Liquidity.locked);
      expect(ef.liquidity, Liquidity.liquid);
      expect(crypto.liquidity, Liquidity.growth, reason: 'unknown names count as growth');
      expect(fd.liquidity, Liquidity.locked, reason: 'explicit value wins over the default');
      final inc = await app.addCategory('Salary', Need.want, type: MasterType.income, liquidity: Liquidity.liquid);
      final ex = await app.addCategory('Rent', Need.need, liquidity: Liquidity.liquid);
      expect((inc.liquidity, ex.liquidity), (null, null), reason: 'liquidity is for investment types only');
      expect(app.masterNamed(MasterType.investment, 'PPF')!.liquidity, Liquidity.locked, reason: 'stored');
    });

    test('ensureMaster creates once, then returns the same record (any case)', () async {
      final repo = MemoryRepository();
      final app = await loaded(repo);
      final a = await app.ensureMaster(MasterType.income, 'Salary');
      final b = await app.ensureMaster(MasterType.income, 'Salary');
      final c = await app.ensureMaster(MasterType.income, 'SALARY');
      expect(a.id, isNotNull);
      expect((b.id, c.id), (a.id, a.id));
      expect(c.name, 'Salary');
      expect((await repo.categories()).length, 1);
      final d = await app.ensureMaster(MasterType.expense, 'Salary');
      expect(d.id, isNot(a.id), reason: 'other type is another record');
      final sip = await app.ensureMaster(MasterType.investment, 'Mutual fund SIP');
      expect(sip.liquidity, Liquidity.growth);
      expect((await repo.categories()).length, 3);
    });

    test('updateCategory cannot change the type', () async {
      final repo = MemoryRepository();
      final app = await loaded(repo);
      final src = await app.addCategory('AU', Need.want, type: MasterType.income);
      await app.updateCategory(BudgetCategory(id: src.id, name: 'AU job', type: MasterType.expense));
      final rec = (await repo.categories()).single;
      expect((rec.name, rec.type), ('AU job', MasterType.income));
      expect(app.categories, isEmpty);
    });
  });

  group('MindsetHistory uses investment records\' liquidity', () {
    MindsetHistory history(List<BudgetCategory> cats, List<Entry> invs) => MindsetHistory(
          asOf: DateTime(2026, 11, 24),
          entries: const [],
          noSpendDays: const {},
          budgets: const {},
          categories: cats,
          investments: invs,
          ledger: Ledger.from(const [], const []),
          investGoal: 0,
          payday: 1,
          monthCount: 13,
        );

    final invs = [inv(10000, n(2)), inv(2000, n(3), 'Emergency fund'), inv(500, n(4), 'PPF')];

    test('defaults without records', () {
      final h = history(const [], invs);
      expect(h.liquidityOf('Mutual fund SIP'), Liquidity.growth);
      expect((h.position.liquid, h.position.growth, h.position.locked), (rs(2000), rs(10000), rs(500)));
    });

    test('a record marked liquid moves its money into the liquid total', () {
      final h = history(const [
        BudgetCategory(id: 1, type: MasterType.investment, name: 'Mutual fund SIP', liquidity: Liquidity.liquid),
        // an expense category with the same name must not count
        BudgetCategory(id: 2, name: 'PPF', liquidity: Liquidity.liquid),
      ], invs);
      expect(h.liquidityOf('Mutual fund SIP'), Liquidity.liquid);
      expect(h.liquidityOf('PPF'), Liquidity.locked);
      expect((h.position.liquid, h.position.growth, h.position.locked), (rs(12000), 0, rs(500)));
      expect(h.position.total, rs(12500));
    });

    test('AppController feeds its records into the mindset history', () async {
      final repo = MemoryRepository();
      await repo.saveEntries(invs);
      final app = await loaded(repo);
      expect(app.mindset.history.position.liquid, rs(2000), reason: 'defaults before any record');
      final sip = await app.addCategory('Mutual fund SIP', Need.want, type: MasterType.investment, liquidity: Liquidity.liquid);
      expect(app.mindset.history.liquidityOf('Mutual fund SIP'), Liquidity.liquid);
      expect(app.mindset.history.position.liquid, rs(12000));
      expect(app.mindset.history.position.growth, 0);
      await app.updateCategory(sip.copyWith(liquidity: Liquidity.locked));
      expect(app.mindset.history.position.locked, rs(10500));
      expect(app.mindset.history.position.liquid, rs(2000));
      expect(app.investment.total, rs(12500), reason: 'liquidity never changes the amount put in');
    });
  });

  group('QuickEntryController', () {
    late MemoryRepository repo;
    late AppController app;
    late QuickEntryController q;

    setUp(() async {
      repo = MemoryRepository();
      await repo.saveEntries([e(EntryKind.lent, 3500, DateTime(2026, 10, 17), person: -1)],
          newPeople: [const Person(name: 'Ravi Kumar')]);
      app = await loaded(repo);
      q = QuickEntryController(app, DateTime(2026, 11, 24, 18, 30));
    });

    test('starts with one blank row per section; blank rows ignored', () {
      for (final s in EntrySection.values) {
        expect(q.rows[s]!.length, 1);
        expect(q.rows[s]!.single.kind, s.kinds.first);
      }
      q.addRow(EntrySection.expense);
      q.setCategory(EntrySection.expense, 1, 'Outing'); // category alone is still blank
      expect(q.totalCount, 0);
      expect(q.hasErrors, isFalse);
      expect(q.canSave, isFalse);
    });

    test('row errors', () {
      q.setAmount(EntrySection.expense, 0, '100');
      expect(q.rows[EntrySection.expense]![0].error, 'Pick a category');

      q.setAmount(EntrySection.income, 0, 'abc');
      q.setCategory(EntrySection.income, 0, 'Salary');
      expect(q.rows[EntrySection.income]![0].error, 'Enter an amount');

      q.setPerson(EntrySection.receivable, 0, const PersonRef(name: 'Asha'));
      expect(q.rows[EntrySection.receivable]![0].error, 'Enter an amount');

      q.setAmount(EntrySection.payable, 0, '50');
      expect(q.rows[EntrySection.payable]![0].error, 'Pick a person');

      q.setAmount(EntrySection.income, 0, '0');
      expect(q.rows[EntrySection.income]![0].error, 'Enter an amount');
      expect(q.hasErrors, isTrue);
    });

    test('save() with errors returns null and expands error sections', () async {
      q.setAmount(EntrySection.investment, 0, '500');
      q.setAmount(EntrySection.payable, 0, '50');
      expect(q.expanded, {EntrySection.expense});
      final r = await q.save();
      expect(r, isNull);
      expect(q.showErrors, isTrue);
      expect(q.expanded, containsAll([EntrySection.investment, EntrySection.payable]));
      expect(q.expanded.contains(EntrySection.income), isFalse);
      expect(app.summary.entries, isEmpty);
    });

    test('setKind clears fields the new kind does not use', () {
      q.setCategory(EntrySection.income, 0, 'Salary');
      q.setKind(EntrySection.income, 0, EntryKind.repayment);
      expect(q.rows[EntrySection.income]![0].category, isNull);
      q.setPerson(EntrySection.income, 0, const PersonRef(id: 1, name: 'Ravi Kumar'));
      q.setKind(EntrySection.income, 0, EntryKind.income);
      expect(q.rows[EntrySection.income]![0].person, isNull);
    });

    test('same new person in two rows (case-insensitive) creates one person', () async {
      q.setPerson(EntrySection.receivable, 0, const PersonRef(name: 'Asha'));
      q.setAmount(EntrySection.receivable, 0, '300');
      q.addRow(EntrySection.payable);
      q.setKind(EntrySection.payable, 0, EntryKind.borrowed);
      q.setPerson(EntrySection.payable, 0, const PersonRef(name: 'asha'));
      q.setAmount(EntrySection.payable, 0, '200');
      expect(await q.save(), 2);
      final people = await repo.people();
      expect(people.map((p) => p.name), ['Asha', 'Ravi Kumar']);
      final asha = app.ledger.balances.firstWhere((b) => b.person.name == 'Asha');
      // Lent 300 and borrowed 200 net to Asha owing 100.
      expect(asha.owesYou, rs(100));
      expect(asha.youOwe, 0);
    });

    test('repayment against an existing person reduces owesYou', () async {
      final ravi = app.people.single;
      expect(app.ledger.of(ravi.id)!.owesYou, rs(3500));
      expect(q.openReceivable(PersonRef(id: ravi.id, name: ravi.name)), rs(3500));
      q.setKind(EntrySection.income, 0, EntryKind.repayment);
      q.setPerson(EntrySection.income, 0, PersonRef(id: ravi.id, name: ravi.name));
      q.setAmount(EntrySection.income, 0, '2000');
      expect(await q.save(), 1);
      expect(app.ledger.of(ravi.id)!.owesYou, rs(1500));
      expect(app.summary.income, 0, reason: 'repayment is not income');
      expect((await repo.people()).length, 1);
    });

    test('totals per section, save, rows reset', () async {
      q.setCategory(EntrySection.expense, 0, 'Outing');
      q.setAmount(EntrySection.expense, 0, '1,250.5');
      q.addRow(EntrySection.expense);
      q.setCategory(EntrySection.expense, 1, 'Transport');
      q.setAmount(EntrySection.expense, 1, '100');
      q.addRow(EntrySection.expense); // blank
      q.setCategory(EntrySection.investment, 0, 'Stocks');
      q.setAmount(EntrySection.investment, 0, '500');

      expect(q.sectionTotal(EntrySection.expense), 135050);
      expect(q.filledCount(EntrySection.expense), 2);
      expect(q.sectionTotal(EntrySection.investment), rs(500));
      expect(q.sectionTotal(EntrySection.income), 0);
      expect(q.totalCount, 3);
      expect(q.canSave, isTrue);

      expect(await q.save(), 3);
      expect(q.saving, isFalse);
      expect(q.showErrors, isFalse);
      for (final s in EntrySection.values) {
        expect(q.rows[s]!.length, 1);
        expect(q.rows[s]!.single.isBlank, isTrue);
      }
      expect(q.totalCount, 0);
      expect(app.summary.spent, 135050);
      expect(app.summary.invested, rs(500));
      expect(q.saved.length, 3);
      expect(q.saved.every((x) => x.day == dayKey(DateTime(2026, 11, 24))), isTrue);
    });

    test('categoriesFor is the active records of the section\'s master type (no fixed lists)', () async {
      await app.addCategory('Outing', Need.want);
      final gym = await app.addCategory('Gym', Need.want);
      await app.addCategory('Food', Need.need);
      await app.updateCategory(gym.copyWith(archived: true));
      expect(q.categoriesFor(EntrySection.expense), app.activeCategoryNames);
      expect(q.categoriesFor(EntrySection.expense), ['Food', 'Outing']);
      expect(q.categoriesFor(EntrySection.income), isEmpty, reason: 'no income sources created yet');
      expect(q.categoriesFor(EntrySection.investment), isEmpty, reason: 'no investment types created yet');
      expect(q.categoriesFor(EntrySection.receivable), isEmpty);

      await app.addCategory('Salary', Need.want, type: MasterType.income);
      final au = await app.addCategory('AU', Need.want, type: MasterType.income);
      await app.updateCategory(au.copyWith(archived: true));
      await app.addCategory('Outing', Need.want, type: MasterType.income); // same text, other type
      await app.addCategory('Stocks', Need.want, type: MasterType.investment);
      expect(q.categoriesFor(EntrySection.expense), ['Food', 'Outing']);
      expect(q.categoriesFor(EntrySection.income), ['Outing', 'Salary']);
      expect(q.categoriesFor(EntrySection.income), app.activeMasterNames(MasterType.income));
      expect(q.categoriesFor(EntrySection.investment), ['Stocks']);
      expect(q.categoriesFor(EntrySection.receivable), isEmpty);
      expect(q.categoriesFor(EntrySection.payable), isEmpty);
    });

    test('createMasterForRow (income) creates the source and selects it on that row', () async {
      q.addRow(EntrySection.income);
      await q.createMasterForRow(EntrySection.income, 1, '  Free  lance ');
      expect(q.rows[EntrySection.income]![1].category, 'Free lance');
      expect(q.rows[EntrySection.income]![0].category, isNull);
      final rec = app.masterNamed(MasterType.income, 'free lance')!;
      expect((rec.type, rec.liquidity), (MasterType.income, null));
      expect(app.categories, isEmpty, reason: 'not an expense category');
      expect(q.categoriesFor(EntrySection.income), ['Free lance']);
      q.setAmount(EntrySection.income, 1, '2000');
      expect(await q.save(), 1);
      expect(app.summary.incomeByCategory, {'Free lance': rs(2000)});
    });

    test('createMasterForRow (investment) uses the default liquidity, or the one given', () async {
      await q.createMasterForRow(EntrySection.investment, 0, 'PPF');
      expect(q.rows[EntrySection.investment]![0].category, 'PPF');
      expect(app.masterNamed(MasterType.investment, 'PPF')!.liquidity, Liquidity.locked);
      q.addRow(EntrySection.investment);
      await q.createMasterForRow(EntrySection.investment, 1, 'Crypto', liquidity: Liquidity.liquid);
      expect(q.rows[EntrySection.investment]![1].category, 'Crypto');
      expect(app.masterNamed(MasterType.investment, 'Crypto')!.liquidity, Liquidity.liquid);
      expect(q.categoriesFor(EntrySection.investment), ['Crypto', 'PPF']);
    });

    test('createMasterForRow: duplicate within the type throws; same name in another type is fine', () async {
      await app.addCategory('Family', Need.need); // expense
      await q.createMasterForRow(EntrySection.income, 0, 'family');
      expect(q.rows[EntrySection.income]![0].category, 'family');
      await expectLater(q.createMasterForRow(EntrySection.income, 0, 'FAMILY'),
          throwsA(isA<DuplicateCategoryError>().having((x) => x.type, 'type', MasterType.income)));
      expect(q.rows[EntrySection.income]![0].category, 'family');
      await expectLater(q.createMasterForRow(EntrySection.receivable, 0, 'X'), throwsArgumentError);
    });

    test('with no categories yet, expense has no choices', () {
      expect(q.categoriesFor(EntrySection.expense), isEmpty);
    });

    test('createCategoryForRow creates the category and selects it on that row only', () async {
      q.addRow(EntrySection.expense);
      q.setAmount(EntrySection.expense, 1, '120');
      expect(q.rows[EntrySection.expense]![1].error, 'Pick a category');
      await q.createCategoryForRow(1, '  Pet  care ', Need.need);
      expect(q.rows[EntrySection.expense]![1].category, 'Pet care');
      expect(q.rows[EntrySection.expense]![0].category, isNull);
      expect(q.rows[EntrySection.expense]![1].error, isNull);
      expect(q.categoriesFor(EntrySection.expense), ['Pet care']);
      expect(app.categoryNamed('Pet care')!.kind, Need.need);
      expect(await q.save(), 1);
      expect(app.summary.spentByCategory, {'Pet care': rs(120)});
      expect(app.summary.needsRatio, 0, reason: 'no income');
    });

    test('createCategoryForRow with a duplicate throws and leaves the row alone', () async {
      await app.addCategory('Outing', Need.want);
      await expectLater(q.createCategoryForRow(0, 'OUTING', Need.want), throwsA(isA<DuplicateCategoryError>()));
      expect(q.rows[EntrySection.expense]![0].category, isNull);
    });

    test('removeRow keeps at least one row', () {
      q.removeRow(EntrySection.expense, 0);
      expect(q.rows[EntrySection.expense]!.length, 1);
    });

    test('markNoSpend', () async {
      await q.markNoSpend();
      expect(q.isNoSpend, isTrue);
    });
  });

  group('NavController', () {
    test('go and handle', () {
      final nav = NavController();
      var count = 0;
      nav.addListener(() => count++);
      nav.go(AppTab.home);
      expect(count, 0);
      nav.handle(InsightAction.budgets);
      expect(nav.tab, AppTab.budgets);
      nav.handle(InsightAction.invest);
      expect(nav.tab, AppTab.invest);
      nav.handle(InsightAction.people);
      expect(nav.tab, AppTab.people);
      nav.handle(InsightAction.home);
      expect(nav.tab, AppTab.home);
      nav.handle(InsightAction.none);
      expect(nav.tab, AppTab.home);
      expect(count, 4);
    });
  });
}
