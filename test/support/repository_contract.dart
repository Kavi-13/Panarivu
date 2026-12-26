import 'package:budget_tracker/data/repository.dart';
import 'package:budget_tracker/models/backup.dart';
import 'package:budget_tracker/models/categories.dart';
import 'package:budget_tracker/models/entry.dart';
import 'package:budget_tracker/models/goals.dart';
import 'package:budget_tracker/models/reconcile/mail_link.dart';
import 'package:flutter_test/flutter_test.dart';

import 'backup_fixtures.dart';
import 'fixtures.dart';

const octK = 202610, novK = 202611, decK = 202612;

/// The behaviour every [BudgetRepository] must share. Run against each implementation
/// so the in-memory one used by controller tests can't drift from SQLite.
void repositoryContract(Future<BudgetRepository> Function() open) {
  late BudgetRepository repo;
  setUp(() async => repo = await open());

  group('entries', () {
    test('saveEntries resolves negative person ids', () async {
      await repo.saveEntries([
        e(EntryKind.lent, 500, n(1), person: -1),
        e(EntryKind.borrowed, 200, n(1), person: -2),
        e(EntryKind.repayment, 100, n(2), person: -1),
        exp(50, n(2), 'Outing'),
      ], newPeople: [const Person(name: 'Ravi', phone: '98'), const Person(name: 'asha')]);
      final people = await repo.people();
      expect(people.map((p) => p.name), ['asha', 'Ravi'], reason: 'case-insensitive order');
      final ravi = people.firstWhere((p) => p.name == 'Ravi');
      final asha = people.firstWhere((p) => p.name == 'asha');
      expect(ravi.phone, '98');
      final all = await repo.entriesBetween(nov(1), nov(30));
      expect(all.length, 4);
      expect(all.where((x) => x.kind == EntryKind.lent).single.personId, ravi.id);
      expect(all.where((x) => x.kind == EntryKind.repayment).single.personId, ravi.id);
      expect(all.where((x) => x.kind == EntryKind.borrowed).single.personId, asha.id);
      expect(all.first.day, nov(2), reason: 'day DESC');
      final ex = all.firstWhere((x) => x.kind == EntryKind.expense);
      expect(ex.category, 'Outing');
      expect(ex.amountPaise, rs(50));
      expect(ex.note, '');
      expect(ex.id, isNotNull);
    });

    test('saveEntries writes nothing when a row is bad', () async {
      await expectLater(
        repo.saveEntries([
          e(EntryKind.lent, 500, n(1), person: -1),
          const Entry(kind: EntryKind.expense, amountPaise: 0, day: 1),
        ], newPeople: [const Person(name: 'Ravi')]),
        throwsA(anything),
      );
      expect(await repo.people(), isEmpty);
      expect(await repo.entriesBetween(0, 1 << 30), isEmpty);
    });

    test('entriesBetween bounds and deleteEntry', () async {
      await repo.saveEntries([exp(1, DateTime(2026, 10, 31)), exp(2, n(1)), exp(3, n(30)), exp(4, DateTime(2026, 12, 1))]);
      final month = await repo.entriesBetween(nov(1), nov(30));
      expect(month.map((x) => x.amountPaise), [rs(3), rs(2)]);
      await repo.deleteEntry(month.first.id!);
      expect((await repo.entriesBetween(nov(1), nov(30))).single.amountPaise, rs(2));
    });

    test('entriesOfKinds', () async {
      await repo.saveEntries([
        inv(100, n(5)),
        exp(1, n(1)),
        inv(200, n(1)),
        e(EntryKind.lent, 5, n(3), person: -1),
      ], newPeople: [const Person(name: 'X')]);
      final invs = await repo.entriesOfKinds({EntryKind.investment});
      expect(invs.map((x) => x.amountPaise), [rs(200), rs(100)], reason: 'ascending day');
      final ledger = await repo.entriesOfKinds({EntryKind.lent, EntryKind.repayment});
      expect(ledger.single.kind, EntryKind.lent);
      expect(await repo.entriesOfKinds({}), isEmpty);
    });
  });

  group('people', () {
    test('addPerson returns an id; updatePerson changes name and phone', () async {
      final a = await repo.addPerson(const Person(name: 'Suresh'));
      expect(a.id, isNotNull);
      await repo.updatePerson(Person(id: a.id, name: 'Suresh K', phone: '98400 12345'));
      final all = await repo.people();
      expect(all.single.name, 'Suresh K');
      expect(all.single.phone, '98400 12345');
    });

    test('updatePerson of an unknown id throws StateError', () async {
      expect(() => repo.updatePerson(const Person(id: 99, name: 'X')), throwsStateError);
    });
  });

  group('Pay & log fields and updateEntries', () {
    test('UPI ref, payee, UPI ID, pending and split group round-trip', () async {
      await repo.saveEntries([
        const Entry(kind: EntryKind.expense, amountPaise: 40000, day: 20781, category: 'Food', note: 'Dinner', upiRef: 'R1', payee: 'Shop', vpa: 's@icici', pending: true, splitGroup: 7),
        const Entry(kind: EntryKind.lent, amountPaise: 40000, day: 20781, personId: -1, upiRef: 'R1', pending: true, splitGroup: 7),
      ], newPeople: [const Person(name: 'Ravi')]);
      final all = await repo.entriesBetween(20781, 20781);
      final ex = all.firstWhere((x) => x.kind == EntryKind.expense);
      expect((ex.upiRef, ex.payee, ex.vpa, ex.pending, ex.splitGroup), ('R1', 'Shop', 's@icici', true, 7));
      expect(all.firstWhere((x) => x.kind == EntryKind.lent).splitGroup, 7);
    });

    test('updateEntries updates, deletes, inserts and creates people in one go', () async {
      await repo.saveEntries([exp(1200, n(5)), exp(50, n(5), 'Outing')]);
      final before = await repo.entriesBetween(nov(5), nov(5));
      final big = before.firstWhere((x) => x.amountPaise == rs(1200)), small = before.firstWhere((x) => x.amountPaise == rs(50));
      await repo.updateEntries(
        update: [big.copyWith(amountPaise: rs(400), splitGroup: 3)],
        delete: [small.id!],
        insert: [Entry(kind: EntryKind.lent, amountPaise: rs(800), day: nov(5), personId: -1, splitGroup: 3)],
        newPeople: [const Person(name: 'Suresh')],
      );
      final after = await repo.entriesBetween(nov(5), nov(5));
      expect(after.length, 2);
      expect(after.firstWhere((x) => x.id == big.id).amountPaise, rs(400));
      final lent = after.firstWhere((x) => x.kind == EntryKind.lent);
      expect(lent.personId, (await repo.people()).single.id);
      expect(lent.splitGroup, 3);
    });

    test('updateEntries changes nothing when an update id is unknown or an amount is bad', () async {
      await repo.saveEntries([exp(100, n(6))]);
      final x = (await repo.entriesBetween(nov(6), nov(6))).single;
      await expectLater(repo.updateEntries(update: [x.copyWith(id: 99999, amountPaise: 1)], delete: [x.id!]), throwsA(anything));
      await expectLater(repo.updateEntries(update: [x.copyWith(amountPaise: 0)]), throwsA(anything));
      expect((await repo.entriesBetween(nov(6), nov(6))).single.amountPaise, rs(100));
    });
  });

  group('bulk splits (batchId)', () {
    List<Entry> batch(int id, int rupees, List<int> days, {EntryKind kind = EntryKind.income, String cat = 'Salary'}) => [
          for (final d in days)
            Entry(kind: kind, amountPaise: rs(rupees), day: nov(d), category: cat, batchId: id, note: 'Monthly split'),
        ];

    test('batchId round-trips; manual entries read back with null batchId', () async {
      await repo.saveEntries([...batch(1700000000000001, 945, [1, 2, 3]), exp(50, n(2))]);
      final all = await repo.entriesBetween(nov(1), nov(30));
      expect(all.length, 4);
      final bulk = all.where((x) => x.isBulk).toList();
      expect(bulk.length, 3);
      expect(bulk.every((x) => x.batchId == 1700000000000001), isTrue, reason: 'large (µs epoch) ids survive');
      expect(bulk.every((x) => x.note == 'Monthly split' && x.category == 'Salary'), isTrue);
      expect(all.where((x) => !x.isBulk).single.batchId, isNull);
      final viaKinds = await repo.entriesOfKinds({EntryKind.income});
      expect(viaKinds.every((x) => x.batchId == 1700000000000001), isTrue);
    });

    test('deleteBatch removes only that batch and returns the count', () async {
      await repo.saveEntries([
        ...batch(11, 945, [1, 2, 3, 4]),
        ...batch(22, 100, [1, 2], cat: 'AU'),
        exp(50, n(1)),
        inc(1000, n(1)),
      ]);
      expect(await repo.deleteBatch(11), 4);
      final left = await repo.entriesBetween(0, 1 << 30);
      expect(left.length, 4);
      expect(left.where((x) => x.batchId == 11), isEmpty);
      expect(left.where((x) => x.batchId == 22).length, 2);
      expect(left.where((x) => !x.isBulk).length, 2, reason: 'manual entries untouched');
      expect(await repo.deleteBatch(11), 0, reason: 'already gone');
      expect(await repo.deleteBatch(999), 0, reason: 'unknown id');
      expect(await repo.deleteBatch(22), 2);
      expect((await repo.entriesBetween(0, 1 << 30)).length, 2);
    });

    test('renaming a category keeps batchId on its bulk expense entries', () async {
      final rent = await repo.addCategory('Rent', Need.need);
      await repo.saveEntries([...batch(33, 500, [1, 2, 3], kind: EntryKind.expense, cat: 'Rent'), exp(10, n(4), 'Rent')]);
      await repo.updateCategory(rent.copyWith(name: 'Home rent'));
      final all = await repo.entriesBetween(0, 1 << 30);
      expect(all.every((x) => x.category == 'Home rent'), isTrue);
      expect(all.where((x) => x.batchId == 33).length, 3);
      expect(all.where((x) => !x.isBulk).length, 1);
      expect(await repo.deleteBatch(33), 3);
    });
  });

  group('categories', () {
    test('addCategory returns the saved category; list is by name, case-insensitive', () async {
      final outing = await repo.addCategory('Outing', Need.want);
      await repo.addCategory('food & groceries', Need.need);
      await repo.addCategory('Bills', Need.need);
      expect(outing.id, isNotNull);
      expect((outing.name, outing.kind, outing.archived), ('Outing', Need.want, false));
      final all = await repo.categories();
      expect(all.map((c) => c.name), ['Bills', 'food & groceries', 'Outing']);
      expect(all.map((c) => c.id).toSet().length, 3);
      expect(all.firstWhere((c) => c.name == 'Outing').id, outing.id);
    });

    test('duplicate name (any case) throws DuplicateCategoryError and adds nothing', () async {
      await repo.addCategory('Outing', Need.want);
      await expectLater(repo.addCategory('outing', Need.need), throwsA(isA<DuplicateCategoryError>()));
      await expectLater(repo.addCategory('OUTING', Need.want), throwsA(isA<DuplicateCategoryError>()));
      expect((await repo.categories()).single.name, 'Outing');
    });

    test('rename moves expense entries and budgets in every month, not income', () async {
      final fam = await repo.addCategory('Family', Need.need);
      await repo.addCategory('Outing', Need.want);
      await repo.saveEntries([
        exp(100, DateTime(2026, 10, 3), 'Family'),
        exp(200, n(4), 'Family'),
        exp(300, n(4), 'Outing'),
        inc(5000, n(5), 'Family'), // income category with the same text
      ]);
      await repo.setBudget(octK, 'Family', rs(1000));
      await repo.setBudget(novK, 'Family', rs(2000));
      await repo.setBudget(novK, 'Outing', rs(500));

      await repo.updateCategory(fam.copyWith(name: 'Home & family'));

      final cats = await repo.categories();
      expect(cats.map((c) => c.name), ['Home & family', 'Outing']);
      expect(cats.first.id, fam.id);
      expect(cats.first.kind, Need.need);
      final all = await repo.entriesBetween(0, 1 << 30);
      String? catOf(EntryKind k, int rupees) =>
          all.firstWhere((x) => x.kind == k && x.amountPaise == rs(rupees)).category;
      expect(catOf(EntryKind.expense, 100), 'Home & family');
      expect(catOf(EntryKind.expense, 200), 'Home & family');
      expect(catOf(EntryKind.expense, 300), 'Outing');
      expect(catOf(EntryKind.income, 5000), 'Family');
      expect(await repo.budgets(octK), {'Home & family': rs(1000)});
      expect(await repo.budgets(novK), {'Home & family': rs(2000), 'Outing': rs(500)});
    });

    test('rename onto another category (any case) throws and changes nothing', () async {
      final a = await repo.addCategory('Outing', Need.want);
      await repo.addCategory('Shopping', Need.want);
      await repo.saveEntries([exp(10, n(1), 'Outing')]);
      await repo.setBudget(novK, 'Outing', rs(100));
      await expectLater(repo.updateCategory(a.copyWith(name: 'shopping')), throwsA(isA<DuplicateCategoryError>()));
      expect((await repo.categories()).map((c) => c.name), ['Outing', 'Shopping']);
      expect((await repo.entriesBetween(0, 1 << 30)).single.category, 'Outing');
      expect(await repo.budgets(novK), {'Outing': rs(100)});
    });

    test('case-only rename of the same category is allowed', () async {
      final a = await repo.addCategory('outing', Need.want);
      await repo.saveEntries([exp(10, n(1), 'outing')]);
      await repo.updateCategory(a.copyWith(name: 'Outing'));
      expect((await repo.categories()).single.name, 'Outing');
      expect((await repo.entriesBetween(0, 1 << 30)).single.category, 'Outing');
    });

    test('re-tag keeps the name, entries and budgets', () async {
      final a = await repo.addCategory('Gym', Need.want);
      await repo.saveEntries([exp(10, n(1), 'Gym')]);
      await repo.setBudget(novK, 'Gym', rs(100));
      await repo.updateCategory(a.copyWith(kind: Need.need));
      final c = (await repo.categories()).single;
      expect((c.id, c.name, c.kind, c.archived), (a.id, 'Gym', Need.need, false));
      expect((await repo.entriesBetween(0, 1 << 30)).single.category, 'Gym');
      expect(await repo.budgets(novK), {'Gym': rs(100)});
    });

    test('archive and unarchive; archived stay listed', () async {
      final a = await repo.addCategory('Gym', Need.want);
      await repo.addCategory('Food', Need.need);
      await repo.updateCategory(a.copyWith(archived: true));
      var cats = await repo.categories();
      expect(cats.length, 2);
      expect(cats.firstWhere((c) => c.name == 'Gym').archived, isTrue);
      expect(cats.firstWhere((c) => c.name == 'Food').archived, isFalse);
      await repo.updateCategory(a.copyWith(archived: false));
      cats = await repo.categories();
      expect(cats.firstWhere((c) => c.name == 'Gym').archived, isFalse);
    });

    test('addCategory defaults to an expense category with no liquidity', () async {
      final c = await repo.addCategory('Outing', Need.want);
      expect((c.type, c.liquidity, c.isObligation), (MasterType.expense, null, false));
      final read = (await repo.categories()).single;
      expect((read.type, read.liquidity), (MasterType.expense, null));
    });

    test('updating an unknown id throws StateError', () async {
      await expectLater(
        repo.updateCategory(const BudgetCategory(id: 999, name: 'X', kind: Need.want)),
        throwsA(isA<StateError>()),
      );
    });
  });

  group('typed master data', () {
    Future<List<BudgetCategory>> ofType(MasterType t) async =>
        (await repo.categories()).where((c) => c.type == t).toList();

    test('the same name is allowed in different types', () async {
      final ex = await repo.addCategory('Family', Need.need);
      final inc = await repo.addCategory('family', Need.want, type: MasterType.income);
      final inv = await repo.addCategory('FAMILY', Need.want, type: MasterType.investment, liquidity: Liquidity.locked);
      expect({ex.id, inc.id, inv.id}.length, 3);
      expect((inc.type, inc.name), (MasterType.income, 'family'));
      final all = await repo.categories();
      expect(all.length, 3);
      expect(all.map((c) => c.type).toSet(), MasterType.values.toSet());
      expect((await ofType(MasterType.expense)).single.kind, Need.need);
      expect((await ofType(MasterType.investment)).single.liquidity, Liquidity.locked);
    });

    test('a duplicate within a type (any case) throws with that type and adds nothing', () async {
      await repo.addCategory('Salary', Need.want, type: MasterType.income);
      await repo.addCategory('Stocks', Need.want, type: MasterType.investment, liquidity: Liquidity.growth);
      await repo.addCategory('Rent', Need.need);
      await expectLater(
          repo.addCategory('SALARY', Need.want, type: MasterType.income),
          throwsA(isA<DuplicateCategoryError>()
              .having((x) => x.type, 'type', MasterType.income)
              .having((x) => x.name, 'name', 'SALARY')));
      await expectLater(repo.addCategory('stocks', Need.want, type: MasterType.investment),
          throwsA(isA<DuplicateCategoryError>().having((x) => x.type, 'type', MasterType.investment)));
      await expectLater(repo.addCategory('rent', Need.want),
          throwsA(isA<DuplicateCategoryError>().having((x) => x.type, 'type', MasterType.expense)));
      expect((await repo.categories()).length, 3);
      expect(const DuplicateCategoryError('Salary', MasterType.income).toString(),
          'An income source called "Salary" already exists');
    });

    test('renaming an income source renames income entries only; budgets untouched', () async {
      await repo.addCategory('Family', Need.need); // expense with the same text
      final src = await repo.addCategory('Family', Need.want, type: MasterType.income);
      await repo.saveEntries([
        inc(5000, n(1), 'Family'),
        inc(3000, DateTime(2026, 10, 1), 'Family'),
        exp(200, n(4), 'Family'),
        inv(100, n(4), 'Family'),
        inc(900, n(2), 'Salary'),
      ]);
      await repo.setBudget(novK, 'Family', rs(1000));

      await repo.updateCategory(src.copyWith(name: 'Parents'));

      final all = await repo.entriesBetween(0, 1 << 30);
      List<String?> cats(EntryKind k) => [for (final x in all.where((x) => x.kind == k)) x.category]..sort();
      expect(cats(EntryKind.income), ['Parents', 'Parents', 'Salary']);
      expect(cats(EntryKind.expense), ['Family']);
      expect(cats(EntryKind.investment), ['Family']);
      expect(await repo.budgets(novK), {'Family': rs(1000)});
      expect((await ofType(MasterType.expense)).single.name, 'Family');
      final renamed = (await ofType(MasterType.income)).single;
      expect((renamed.id, renamed.name, renamed.type), (src.id, 'Parents', MasterType.income));
    });

    test('renaming an investment type renames investment entries only and keeps liquidity', () async {
      final t = await repo.addCategory('Stocks', Need.want, type: MasterType.investment, liquidity: Liquidity.growth);
      await repo.addCategory('Stocks', Need.want); // expense
      await repo.saveEntries([inv(700, n(2), 'Stocks'), exp(50, n(2), 'Stocks')]);
      await repo.setBudget(novK, 'Stocks', rs(100));
      await repo.updateCategory(t.copyWith(name: 'Equity'));
      final all = await repo.entriesBetween(0, 1 << 30);
      expect(all.firstWhere((x) => x.kind == EntryKind.investment).category, 'Equity');
      expect(all.firstWhere((x) => x.kind == EntryKind.expense).category, 'Stocks');
      expect(await repo.budgets(novK), {'Stocks': rs(100)});
      expect((await ofType(MasterType.investment)).single.liquidity, Liquidity.growth);
    });

    test('renaming an expense category leaves income/investment entries with that text', () async {
      final c = await repo.addCategory('Gold', Need.want);
      await repo.saveEntries([exp(10, n(1), 'Gold'), inv(20, n(1), 'Gold'), inc(30, n(1), 'Gold')]);
      await repo.updateCategory(c.copyWith(name: 'Jewellery'));
      final all = await repo.entriesBetween(0, 1 << 30);
      expect({for (final x in all) x.kind: x.category},
          {EntryKind.expense: 'Jewellery', EntryKind.investment: 'Gold', EntryKind.income: 'Gold'});
    });

    test('a rename clash is checked within the type only', () async {
      await repo.addCategory('AU', Need.want); // expense
      final a = await repo.addCategory('Salary', Need.want, type: MasterType.income);
      await repo.addCategory('Bonus', Need.want, type: MasterType.income);
      await repo.updateCategory(a.copyWith(name: 'au')); // no clash: other type
      expect((await ofType(MasterType.income)).map((c) => c.name), ['au', 'Bonus']);
      final au = (await ofType(MasterType.income)).firstWhere((c) => c.name == 'au');
      await expectLater(repo.updateCategory(au.copyWith(name: 'BONUS')),
          throwsA(isA<DuplicateCategoryError>().having((x) => x.type, 'type', MasterType.income)));
      expect((await ofType(MasterType.income)).map((c) => c.name), ['au', 'Bonus']);
    });

    test('investment liquidity round-trips and can be changed', () async {
      for (final l in Liquidity.values) {
        await repo.addCategory('T ${l.name}', Need.want, type: MasterType.investment, liquidity: l);
      }
      await repo.addCategory('No class', Need.want, type: MasterType.investment);
      final read = {for (final c in await ofType(MasterType.investment)) c.name: c.liquidity};
      expect(read, {'No class': null, 'T growth': Liquidity.growth, 'T liquid': Liquidity.liquid, 'T locked': Liquidity.locked});
      final sip = await repo.addCategory('Mutual fund SIP', Need.want, type: MasterType.investment, liquidity: Liquidity.growth);
      await repo.updateCategory(sip.copyWith(liquidity: Liquidity.liquid));
      final after = (await ofType(MasterType.investment)).firstWhere((c) => c.id == sip.id);
      expect((after.name, after.liquidity, after.type), ('Mutual fund SIP', Liquidity.liquid, MasterType.investment));
    });

    test('updateCategory cannot change the type', () async {
      final src = await repo.addCategory('AU', Need.want, type: MasterType.income);
      await repo.saveEntries([inc(100, n(1), 'AU'), exp(5, n(1), 'AU')]);
      await repo.updateCategory(BudgetCategory(id: src.id, type: MasterType.expense, name: 'AU job', kind: Need.need));
      final c = (await repo.categories()).single;
      expect((c.id, c.type, c.name), (src.id, MasterType.income, 'AU job'));
      final all = await repo.entriesBetween(0, 1 << 30);
      expect(all.firstWhere((x) => x.kind == EntryKind.income).category, 'AU job', reason: 'cascade follows the stored type');
      expect(all.firstWhere((x) => x.kind == EntryKind.expense).category, 'AU');
    });

    test('a clash while trying to change the type reports the stored type', () async {
      final src = await repo.addCategory('AU', Need.want, type: MasterType.income);
      await repo.addCategory('Bonus', Need.want, type: MasterType.income);
      await expectLater(
          repo.updateCategory(BudgetCategory(id: src.id, type: MasterType.expense, name: 'bonus')),
          throwsA(isA<DuplicateCategoryError>().having((x) => x.type, 'type', MasterType.income)));
      expect((await ofType(MasterType.expense)), isEmpty);
    });

    test('archiving an income source keeps it listed and its entries', () async {
      final s = await repo.addCategory('Old job', Need.want, type: MasterType.income);
      await repo.saveEntries([inc(100, n(1), 'Old job')]);
      await repo.updateCategory(s.copyWith(archived: true));
      final c = (await repo.categories()).single;
      expect((c.archived, c.type), (true, MasterType.income));
      expect((await repo.entriesBetween(0, 1 << 30)).single.category, 'Old job');
    });
  });

  group('monthly budgets', () {
    test('each month has its own limits; upsert', () async {
      await repo.setBudget(novK, 'Outing', 100);
      await repo.setBudget(novK, 'Outing', 250);
      await repo.setBudget(novK, 'Transport', 50);
      await repo.setBudget(octK, 'Outing', 999);
      expect(await repo.budgets(novK), {'Outing': 250, 'Transport': 50});
      expect(await repo.budgets(octK), {'Outing': 999});
      expect(await repo.budgets(decK), isEmpty);
    });

    test('setBudget with 0 or less removes only that month\'s limit', () async {
      await repo.setBudget(octK, 'Outing', 100);
      await repo.setBudget(novK, 'Outing', 100);
      await repo.setBudget(novK, 'Transport', 50);
      await repo.setBudget(novK, 'Outing', 0);
      await repo.setBudget(novK, 'Nope', -1);
      expect(await repo.budgets(novK), {'Transport': 50});
      expect(await repo.budgets(octK), {'Outing': 100});
    });

    test('the returned map is a copy', () async {
      await repo.setBudget(novK, 'Outing', 100);
      final m = await repo.budgets(novK);
      m['Outing'] = 1;
      expect(await repo.budgets(novK), {'Outing': 100});
    });

    test('latestBudgetMonthBefore skips emptied and later months', () async {
      expect(await repo.latestBudgetMonthBefore(novK), isNull);
      await repo.setBudget(202608, 'Outing', 100);
      await repo.setBudget(202609, 'Outing', 100);
      await repo.setBudget(octK, 'Outing', 100);
      await repo.setBudget(octK, 'Outing', 0); // October emptied again
      await repo.setBudget(novK, 'Outing', 100); // the month itself doesn't count
      await repo.setBudget(decK, 'Outing', 100); // later
      expect(await repo.latestBudgetMonthBefore(novK), 202609);
      expect(await repo.latestBudgetMonthBefore(decK), novK);
      expect(await repo.latestBudgetMonthBefore(202701), decK);
      expect(await repo.latestBudgetMonthBefore(202608), isNull);
    });

    test('latestBudgetMonthBefore across a year boundary', () async {
      await repo.setBudget(202512, 'Outing', 100);
      expect(await repo.latestBudgetMonthBefore(202601), 202512);
    });

    test('copyBudgets copies, keeps existing limits, returns count, is idempotent', () async {
      await repo.setBudget(octK, 'Outing', 100);
      await repo.setBudget(octK, 'Transport', 200);
      await repo.setBudget(octK, 'Food', 300);
      await repo.setBudget(novK, 'Transport', 999); // already set: kept
      expect(await repo.copyBudgets(octK, novK), 2);
      expect(await repo.budgets(novK), {'Outing': 100, 'Transport': 999, 'Food': 300});
      expect(await repo.budgets(octK), {'Outing': 100, 'Transport': 200, 'Food': 300}, reason: 'source untouched');
      expect(await repo.copyBudgets(octK, novK), 0);
      expect(await repo.budgets(novK), {'Outing': 100, 'Transport': 999, 'Food': 300});
    });

    test('copyBudgets from an empty month copies nothing', () async {
      await repo.setBudget(novK, 'Outing', 100);
      expect(await repo.copyBudgets(octK, novK), 0);
      expect(await repo.budgets(novK), {'Outing': 100});
      expect(await repo.copyBudgets(octK, decK), 0);
      expect(await repo.budgets(decK), isEmpty);
      expect(await repo.latestBudgetMonthBefore(202701), novK);
    });
  });

  group('misc', () {
    test('noSpend days', () async {
      await repo.setNoSpend(nov(3), true);
      await repo.setNoSpend(nov(3), true); // idempotent
      await repo.setNoSpend(nov(4), true);
      await repo.setNoSpend(nov(30) + 1, true);
      expect(await repo.noSpendDays(nov(1), nov(30)), {nov(3), nov(4)});
      await repo.setNoSpend(nov(3), false);
      expect(await repo.noSpendDays(nov(1), nov(30)), {nov(4)});
    });

    test('settings', () async {
      expect(await repo.getInt(SettingKeys.investGoal), 0);
      expect(await repo.getInt('x', fallback: 7), 7);
      await repo.setInt(SettingKeys.investGoal, 750000);
      await repo.setInt(SettingKeys.investGoal, 800000);
      expect(await repo.getInt(SettingKeys.investGoal), 800000);
    });
  });

  group('goals, units and grams', () {
    Entry gold(int mg, int day, {int? goal}) => Entry(
        kind: EntryKind.investment, amountPaise: rs(7800), day: day, category: 'Gold', quantityMg: mg, goalId: goal);
    Goal wedding({int? id, List<GoalTarget>? targets}) => Goal(
          id: id,
          name: "Amma & Appa's 60th wedding",
          startDay: nov(1),
          targetDay: nov(1) + 600,
          onHome: true,
          targets: targets ?? const [GoalTarget(category: 'Gold', amount: 8000), GoalTarget(category: 'Cash', amount: 6000000)],
        );

    test('an investment type keeps its unit; changing it is saved', () async {
      final g = await repo.addCategory('Gold', Need.want, type: MasterType.investment, unit: MeasureUnit.grams);
      await repo.addCategory('Cash', Need.want, type: MasterType.investment);
      final byName = {for (final c in await repo.categories()) c.name: c};
      expect(byName['Gold']!.unit, MeasureUnit.grams);
      expect(byName['Cash']!.unit, MeasureUnit.rupees, reason: 'rupees by default');
      expect(g.unit, MeasureUnit.grams);
      await repo.updateCategory(byName['Gold']!.copyWith(unit: MeasureUnit.rupees));
      expect((await repo.categories()).firstWhere((c) => c.name == 'Gold').unit, MeasureUnit.rupees);
    });

    test('saveGoal refuses what the database rules forbid and saves nothing', () async {
      for (final bad in [
        wedding().copyWith(targetDay: nov(1)), // target not after start
        wedding(targets: const [GoalTarget(category: 'Gold', amount: 0)]),
        wedding(targets: const [GoalTarget(category: 'Gold', amount: 1), GoalTarget(category: 'gold', amount: 2)]),
      ]) {
        await expectLater(repo.saveGoal(bad), throwsA(anything));
      }
      expect(await repo.goals(), isEmpty);
    });

    test('an investment keeps its grams and goal', () async {
      await repo.saveEntries([gold(1500, nov(2), goal: 3), exp(10, n(2))]);
      final i = (await repo.entriesOfKinds({EntryKind.investment})).single;
      expect(i.quantityMg, 1500);
      expect(i.goalId, 3);
      final x = (await repo.entriesOfKinds({EntryKind.expense})).single;
      expect(x.quantityMg, isNull);
      expect(x.goalId, isNull);
    });

    test('saveGoal creates a goal with its targets, then replaces it on update', () async {
      expect(await repo.goals(), isEmpty);
      final saved = await repo.saveGoal(wedding());
      expect(saved.id, isNotNull);
      final read = (await repo.goals()).single;
      expect(read.name, "Amma & Appa's 60th wedding");
      expect(read.onHome, isTrue);
      expect(read.targets, const [GoalTarget(category: 'Gold', amount: 8000), GoalTarget(category: 'Cash', amount: 6000000)]);
      await repo.saveGoal(read.copyWith(onHome: false, targets: const [GoalTarget(category: 'Silver', amount: 250000)]));
      final again = (await repo.goals()).single;
      expect(again.id, saved.id);
      expect(again.onHome, isFalse);
      expect(again.targets, const [GoalTarget(category: 'Silver', amount: 250000)]);
    });

    test('goals come nearest target date first; updating an unknown goal fails', () async {
      await repo.saveGoal(wedding().copyWith(name: 'Later', targetDay: nov(1) + 900));
      await repo.saveGoal(wedding().copyWith(name: 'Sooner', targetDay: nov(1) + 100));
      expect([for (final g in await repo.goals()) g.name], ['Sooner', 'Later']);
      await expectLater(repo.saveGoal(wedding(id: 999)), throwsStateError);
    });

    test('renaming an investment type carries goal targets along', () async {
      final g = await repo.addCategory('Gold', Need.want, type: MasterType.investment, unit: MeasureUnit.grams);
      await repo.addCategory('Gold', Need.want); // an expense category of the same name stays apart
      await repo.saveGoal(wedding());
      await repo.updateCategory(g.copyWith(name: 'Gold 22K'));
      expect((await repo.goals()).single.targets.first.category, 'Gold 22K');
    });

    test('deleteGoal removes it and unlinks its investments; the entries stay', () async {
      final goal = await repo.saveGoal(wedding());
      final other = await repo.saveGoal(wedding().copyWith(name: 'Other'));
      await repo.saveEntries([gold(1000, nov(3), goal: goal.id), gold(500, nov(4), goal: other.id)]);
      await repo.deleteGoal(goal.id!);
      expect([for (final g in await repo.goals()) g.id], [other.id]);
      final entries = await repo.entriesOfKinds({EntryKind.investment});
      expect(entries.length, 2);
      expect({for (final e in entries) e.quantityMg: e.goalId}, {1000: null, 500: other.id});
    });

    test('backup keeps goals, units, grams and links', () async {
      await repo.addCategory('Gold', Need.want, type: MasterType.investment, unit: MeasureUnit.grams);
      final goal = await repo.saveGoal(wedding());
      await repo.saveEntries([gold(1500, nov(2), goal: goal.id)]);
      final snap = await repo.exportAll();
      expect(snap.goals.single.targets.length, 2);
      final fresh = await open();
      await fresh.importAll(snap);
      expect([for (final g in await fresh.goals()) g.toMap()], [for (final g in snap.goals) g.toMap()]);
      expect((await fresh.categories()).single.unit, MeasureUnit.grams);
      final i = (await fresh.entriesOfKinds({EntryKind.investment})).single;
      expect((i.quantityMg, i.goalId), (1500, goal.id));
      final next = await fresh.saveGoal(wedding().copyWith(name: 'New'));
      expect(next.id, isNot(goal.id), reason: 'new goals get fresh ids after a restore');
    });

    test('a restore whose investment points to a missing goal is refused; current data stays', () async {
      final kept = await repo.saveGoal(wedding());
      await repo.saveEntries([gold(1000, nov(3), goal: kept.id)]);
      final before = await repo.exportAll();
      final broken = before.copyWith(goals: const []); // the entry still points to the goal
      await expectLater(repo.importAll(broken), throwsA(anything));
      expect([for (final g in await repo.goals()) g.id], [kept.id]);
      expect((await repo.entriesOfKinds({EntryKind.investment})).single.goalId, kept.id);
    });
  });

  group('backup', () {
    Map<String, Object?> plain(BackupSnapshot s) => {
          'schema': s.schema,
          'people': [for (final p in s.people) p.toMap()],
          'categories': [for (final c in s.categories) c.toMap()],
          'entries': [for (final e in s.entries) e.toMap()],
          'budgets': s.budgets,
          'no_spend': s.noSpend,
          'settings': s.settings,
          'goals': [for (final g in s.goals) g.toMap()],
        };

    test('exportAll → importAll into a fresh repo gives identical data', () async {
      await seedBackupData(repo);
      final snap = await repo.exportAll();
      expect(snap.schema, dataSchemaVersion);
      expect(snap.entries.every((e) => e.id != null), isTrue);
      final fresh = await open();
      await fresh.importAll(snap);
      expect(plain(await fresh.exportAll()), plain(snap));
      // the normal read paths see the same thing, links intact
      expect((await fresh.entriesBetween(0, 1 << 30)).length, snap.entries.length);
      final zoe = (await fresh.people()).firstWhere((p) => p.name.startsWith('Zo'));
      expect((await fresh.entriesOfKinds({EntryKind.borrowed})).single.personId, zoe.id);
      expect(await fresh.budgets(novK), await repo.budgets(novK));
      expect(await fresh.getInt(SettingKeys.payday), 7);
      expect((await fresh.categories()).firstWhere((c) => c.name == 'Home loan EMI').isObligation, isTrue);
      // and it keeps working: new rows get fresh ids
      await fresh.saveEntries([exp(1, n(1))], newPeople: const [Person(name: 'New')]);
      final ids = (await fresh.entriesBetween(0, 1 << 30)).map((e) => e.id).toSet();
      expect(ids.length, snap.entries.length + 1);
      final c = await fresh.addCategory('Brand new', Need.want);
      expect(snap.categories.map((x) => x.id), isNot(contains(c.id)));
    });

    test('importAll replaces everything that was there', () async {
      await seedBackupData(repo);
      final snap = await repo.exportAll();
      final other = await open();
      await other.saveEntries([exp(99, DateTime(2025, 1, 1), 'Junk')], newPeople: const [Person(name: 'Old person')]);
      await other.addCategory('Junk', Need.want);
      await other.setBudget(202501, 'Junk', 100);
      await other.setNoSpend(5, true);
      await other.setInt('junk_setting', 1);
      await other.importAll(snap);
      expect(plain(await other.exportAll()), plain(snap));
      expect(await other.getInt('junk_setting', fallback: -1), -1);
    });

    test('importAll of an empty snapshot clears all data', () async {
      await seedBackupData(repo);
      await repo.importAll(BackupSnapshot(schema: dataSchemaVersion, exportedAt: DateTime(2026)));
      expect(await repo.entriesBetween(0, 1 << 30), isEmpty);
      expect(await repo.people(), isEmpty);
      expect(await repo.categories(), isEmpty);
    });

    test('importAll with a bad row changes nothing', () async {
      await seedBackupData(repo);
      final before = plain(await repo.exportAll());
      final good = await repo.exportAll();
      for (final bad in [
        // amount 0 (CHECK), placed last so earlier rows were already written
        [...good.entries, const Entry(id: 999999, kind: EntryKind.expense, amountPaise: 0, day: 1)],
        // points to a person that does not exist (foreign key)
        [...good.entries, const Entry(id: 999999, kind: EntryKind.lent, amountPaise: 5, day: 1, personId: 424242)],
        // two rows with one id
        [...good.entries, good.entries.first],
      ]) {
        final snap = BackupSnapshot(
          schema: good.schema,
          exportedAt: good.exportedAt,
          people: good.people,
          categories: good.categories,
          entries: bad,
          budgets: good.budgets,
          noSpend: good.noSpend,
          settings: good.settings,
        );
        await expectLater(repo.importAll(snap), throwsA(anything));
        expect(plain(await repo.exportAll()), before);
      }
    });
  });

  group('Reconcile used mails and senders', () {
    final at = DateTime(2026, 12, 19, 9, 30);
    test('a used mail is remembered; recording it twice is harmless', () async {
      expect(await repo.usedMailIds(['a', 'b']), isEmpty);
      await repo.addUsedMails([UsedMail('a', at)]);
      await repo.addUsedMails([UsedMail('a', at)]);
      expect(await repo.usedMailIds(['a', 'b']), {'a'});
    });

    test('ids of mails before the floor are deleted', () async {
      await repo.addUsedMails([UsedMail('sep', DateTime(2026, 9, 30, 23)), UsedMail('oct', DateTime(2026, 10, 1))]);
      await repo.deleteUsedMailsBefore(DateTime(2026, 10, 1));
      expect(await repo.usedMailIds(['sep', 'oct']), {'oct'});
    });

    test('restore clears used mails, moves the floor to now, and the floor is never exported', () async {
      await repo.addUsedMails([UsedMail('a', at)]);
      await repo.setInt(MailRetention.floorKey, 1);
      expect((await repo.exportAll()).settings.containsKey(MailRetention.floorKey), isFalse);
      final before = DateTime.now().millisecondsSinceEpoch;
      await repo.importAll(BackupSnapshot(schema: dataSchemaVersion, exportedAt: DateTime(2026), settings: {MailRetention.floorKey: 5}));
      expect(await repo.usedMailIds(['a']), isEmpty);
      expect(await repo.getInt(MailRetention.floorKey), greaterThanOrEqualTo(before));
    });

    test('mail lists: replaced whole, trimmed, lower case, no duplicates, separate per list', () async {
      await repo.setMailList(MailList.senders, [' Alerts@HDFCbank.bank.in ', 'alerts@hdfcbank.bank.in', '', 'x@axis.bank.in']);
      await repo.setMailList(MailList.self, ['Kaviraj P.R']);
      expect(await repo.mailList(MailList.senders), ['alerts@hdfcbank.bank.in', 'x@axis.bank.in']);
      expect(await repo.mailList(MailList.self), ['kaviraj p.r']);
      await repo.setMailList(MailList.senders, ['alerts@hdfcbank.bank.in']);
      expect(await repo.mailList(MailList.senders), ['alerts@hdfcbank.bank.in']);
    });
  });
}
