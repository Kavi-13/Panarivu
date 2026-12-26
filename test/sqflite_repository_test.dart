import 'package:budget_tracker/data/sqflite_repository.dart';
import 'package:budget_tracker/data/repository.dart';
import 'package:budget_tracker/models/categories.dart';
import 'package:budget_tracker/models/entry.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/fixtures.dart';
import 'support/sqlite.dart';

// Behaviour shared with MemoryRepository lives in support/repository_contract.dart.
// This file covers what only SQLite has: the schema and the v1 → … → v5 migrations.

/// Builds a database file with the v1 schema (budgets without a month) at [name].
Future<void> createV1(String name, {required List<Entry> entries, required Map<String, int> budgets}) async {
  final path = p.join(await getDatabasesPath(), name);
  final db = await databaseFactoryFfi.openDatabase(path,
      options: OpenDatabaseOptions(
        version: 1,
        onCreate: (db, _) async {
          await db.execute('CREATE TABLE people(id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL, phone TEXT)');
          await db.execute('''CREATE TABLE entries(
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            kind TEXT NOT NULL,
            amount INTEGER NOT NULL CHECK(amount > 0),
            day INTEGER NOT NULL,
            category TEXT,
            person_id INTEGER REFERENCES people(id),
            note TEXT NOT NULL DEFAULT '')''');
          await db.execute('CREATE INDEX idx_entries_day ON entries(day)');
          await db.execute('CREATE TABLE budgets(category TEXT PRIMARY KEY, limit_amount INTEGER NOT NULL)');
          await db.execute('CREATE TABLE no_spend(day INTEGER PRIMARY KEY)');
          await db.execute('CREATE TABLE settings(key TEXT PRIMARY KEY, value INTEGER NOT NULL)');
        },
      ));
  for (final e in entries) {
    await db.insert('entries', _preV6(e)..remove('batch_id'));
  }
  for (final b in budgets.entries) {
    await db.insert('budgets', {'category': b.key, 'limit_amount': b.value});
  }
  await db.close();
}

/// Builds a database file with the v2 schema (monthly budgets, categories; no batch_id) at [name].
Future<void> createV2(String name,
    {required List<Entry> entries, Map<int, Map<String, int>> budgets = const {}, Map<String, Need> categories = const {}}) async {
  final path = p.join(await getDatabasesPath(), name);
  final db = await databaseFactoryFfi.openDatabase(path,
      options: OpenDatabaseOptions(
        version: 2,
        onCreate: (db, _) async {
          await db.execute('CREATE TABLE people(id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL, phone TEXT)');
          await db.execute('''CREATE TABLE entries(
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            kind TEXT NOT NULL,
            amount INTEGER NOT NULL CHECK(amount > 0),
            day INTEGER NOT NULL,
            category TEXT,
            person_id INTEGER REFERENCES people(id),
            note TEXT NOT NULL DEFAULT '')''');
          await db.execute('CREATE INDEX idx_entries_day ON entries(day)');
          await db.execute('CREATE TABLE no_spend(day INTEGER PRIMARY KEY)');
          await db.execute('CREATE TABLE settings(key TEXT PRIMARY KEY, value INTEGER NOT NULL)');
          await db.execute('''CREATE TABLE categories(
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            name TEXT NOT NULL UNIQUE COLLATE NOCASE,
            kind TEXT NOT NULL,
            archived INTEGER NOT NULL DEFAULT 0)''');
          await db.execute('''CREATE TABLE budgets(
            month INTEGER NOT NULL,
            category TEXT NOT NULL,
            limit_amount INTEGER NOT NULL CHECK(limit_amount > 0),
            PRIMARY KEY(month, category))''');
        },
      ));
  for (final e in entries) {
    await db.insert('entries', _preV6(e)..remove('batch_id'));
  }
  for (final c in categories.entries) {
    await db.insert('categories', {'name': c.key, 'kind': c.value.name, 'archived': 0});
  }
  for (final m in budgets.entries) {
    for (final b in m.value.entries) {
      await db.insert('budgets', {'month': m.key, 'category': b.key, 'limit_amount': b.value});
    }
  }
  await db.insert('no_spend', {'day': nov(12)});
  await db.insert('settings', {'key': 'investGoal', 'value': 750000});
  await db.close();
}


/// One expense category row of a v4 database (explicit id so the test can check it survives).
typedef V4Category = ({int id, String name, Need kind, bool archived, bool obligation});

/// Builds a database file with the v4 schema (batch_id, obligation; untyped categories
/// with UNIQUE(name)) at [name].
Future<void> createV4(String name,
    {required List<Entry> entries, List<V4Category> categories = const [], Map<int, Map<String, int>> budgets = const {}}) async {
  final path = p.join(await getDatabasesPath(), name);
  final db = await databaseFactoryFfi.openDatabase(path,
      options: OpenDatabaseOptions(
        version: 4,
        onCreate: (db, _) async {
          await db.execute('CREATE TABLE people(id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL, phone TEXT)');
          await db.execute('''CREATE TABLE entries(
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            kind TEXT NOT NULL,
            amount INTEGER NOT NULL CHECK(amount > 0),
            day INTEGER NOT NULL,
            category TEXT,
            person_id INTEGER REFERENCES people(id),
            note TEXT NOT NULL DEFAULT '',
            batch_id INTEGER)''');
          await db.execute('CREATE INDEX idx_entries_day ON entries(day)');
          await db.execute('CREATE INDEX idx_entries_batch ON entries(batch_id)');
          await db.execute('CREATE TABLE no_spend(day INTEGER PRIMARY KEY)');
          await db.execute('CREATE TABLE settings(key TEXT PRIMARY KEY, value INTEGER NOT NULL)');
          await db.execute('''CREATE TABLE categories(
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            name TEXT NOT NULL UNIQUE COLLATE NOCASE,
            kind TEXT NOT NULL,
            archived INTEGER NOT NULL DEFAULT 0,
            obligation INTEGER NOT NULL DEFAULT 0)''');
          await db.execute('''CREATE TABLE budgets(
            month INTEGER NOT NULL,
            category TEXT NOT NULL,
            limit_amount INTEGER NOT NULL CHECK(limit_amount > 0),
            PRIMARY KEY(month, category))''');
        },
      ));
  await db.insert('people', {'name': 'Ravi'});
  for (final e in entries) {
    await db.insert('entries', _preV6(e));
  }
  for (final c in categories) {
    await db.insert('categories', {
      'id': c.id,
      'name': c.name,
      'kind': c.kind.name,
      'archived': c.archived ? 1 : 0,
      'obligation': c.obligation ? 1 : 0,
    });
  }
  for (final m in budgets.entries) {
    for (final b in m.value.entries) {
      await db.insert('budgets', {'month': m.key, 'category': b.key, 'limit_amount': b.value});
    }
  }
  await db.insert('no_spend', {'day': nov(12)});
  await db.insert('settings', {'key': 'payday', 'value': 7});
  await db.close();
}

Future<List<String>> columns(String name, String table) async {
  final db = await databaseFactoryFfi.openDatabase(p.join(await getDatabasesPath(), name));
  return [for (final r in await db.rawQuery('PRAGMA table_info($table)')) r['name'] as String];
}

Future<List<String>> indexes(String name, String table) async {
  final db = await databaseFactoryFfi.openDatabase(p.join(await getDatabasesPath(), name));
  final rows = await db.rawQuery("SELECT name FROM sqlite_master WHERE type = 'index' AND tbl_name = ? AND name NOT LIKE 'sqlite_%' ORDER BY name", [table]);
  return [for (final r in rows) r['name'] as String];
}

/// sqflite keeps one instance per path; closing it lets the next open read the file afresh.
Future<void> closeDb(String name) async =>
    (await databaseFactoryFfi.openDatabase(p.join(await getDatabasesPath(), name))).close();

Future<List<String>> tables(String name) async {
  final db = await databaseFactoryFfi.openDatabase(p.join(await getDatabasesPath(), name));
  final rows = await db.rawQuery("SELECT name FROM sqlite_master WHERE type = 'table' AND name NOT LIKE 'sqlite_%' ORDER BY name");
  return [for (final r in rows) r['name'] as String];
}

Future<int> userVersion(String name) async {
  final db = await databaseFactoryFfi.openDatabase(p.join(await getDatabasesPath(), name));
  return db.getVersion();
}

/// An entry row as schemas before v6 store it (no Pay & log columns).
Map<String, Object?> _preV6(Entry e) =>
    e.toMap()..remove('id')..remove('upi_ref')..remove('payee')..remove('vpa')..remove('pending')..remove('split_group')
      ..remove('quantity_mg')..remove('goal_id');

void main() {
  final freshDb = useTempSqlite();

  test('a new database is created at the current schema with entries.batch_id + index and typed categories', () async {
    final name = freshDb();
    final repo = await SqfliteRepository.open(name: name);
    expect(SqfliteRepository.schemaVersion, 8);
    expect(await userVersion(name), 8);
    expect(await columns(name, 'categories'),
        ['id', 'type', 'name', 'kind', 'liquidity', 'archived', 'obligation', 'unit']);
    expect(await columns(name, 'entries'), contains('batch_id'));
    expect(await indexes(name, 'entries'), ['idx_entries_batch', 'idx_entries_day', 'idx_entries_goal', 'idx_entries_split', 'idx_entries_upi_ref']);
    expect(await tables(name),
        ['budgets', 'categories', 'entries', 'goal_targets', 'goals', 'mail_lists', 'no_spend', 'people', 'settings', 'used_mails']);
    expect(await repo.categories(), isEmpty, reason: 'no predefined master records of any type');
    expect(await tables(name), isNot(contains('categories_v5')));
  });

  test('budgets table rejects a zero limit (CHECK)', () async {
    final name = freshDb();
    await SqfliteRepository.open(name: name);
    final db = await databaseFactoryFfi.openDatabase(p.join(await getDatabasesPath(), name));
    await expectLater(
      db.insert('budgets', {'month': 202611, 'category': 'X', 'limit_amount': 0}),
      throwsA(isA<DatabaseException>()),
    );
  });

  group('migration v1 → v2', () {
    late String name;
    late SqfliteRepository repo;
    final v1Entries = [
      exp(100, n(3), 'Food & groceries'),
      exp(200, n(4), 'Outing'),
      exp(300, n(5), 'Transport'),
      exp(50, n(6), 'Health'),
      exp(70, n(7), 'Gym'), // user-ish name: want
      exp(80, n(8), 'Food & groceries'),
      inc(5000, n(1), 'Salary'), // income categories are not expense categories
      inc(1000, n(2), 'Gift'),
      inv(700, n(2), 'Stocks'),
      const Entry(kind: EntryKind.expense, amountPaise: 900, day: 20000), // no category
    ];
    const v1Budgets = {
      'Food & groceries': 600000,
      'Recharge & bills': 150000, // budget only, never spent
      'Shopping': 500000, // budget only, want
      'Family': 0, // a zero limit is not carried over
    };

    setUp(() async {
      name = freshDb();
      await createV1(name, entries: v1Entries, budgets: v1Budgets);
      repo = await SqfliteRepository.open(name: name, now: DateTime(2026, 12, 2));
    });

    test('creates categories from expense entries and old budgets with Need/Want', () async {
      final kinds = {
        for (final c in await repo.categories())
          if (c.type == MasterType.expense) c.name: c.kind,
      };
      expect(kinds, {
        'Family': Need.need,
        'Food & groceries': Need.need,
        'Gym': Need.want,
        'Health': Need.need,
        'Outing': Need.want,
        'Recharge & bills': Need.need,
        'Shopping': Need.want,
        'Transport': Need.need,
      });
      expect((await repo.categories()).every((c) => !c.archived), isTrue);
    });

    test('v5 step creates income/investment records for names used in entries', () async {
      final all = await repo.categories();
      expect({for (final c in all) if (c.type == MasterType.income) c.name}, {'Salary', 'Gift'});
      final invs = all.where((c) => c.type == MasterType.investment).toList();
      expect([for (final c in invs) (c.name, c.liquidity)], [('Stocks', Liquidity.growth)]);
      expect(all.where((c) => c.type != MasterType.investment).every((c) => c.liquidity == null), isTrue);
      expect(all.length, 11);
    });

    test('moves old budgets into the current month (202612) only', () async {
      expect(await repo.budgets(202612), {
        'Food & groceries': 600000,
        'Recharge & bills': 150000,
        'Shopping': 500000,
      });
      expect(await repo.budgets(202611), isEmpty);
      expect(await repo.latestBudgetMonthBefore(202612), isNull);
      expect(await repo.latestBudgetMonthBefore(202701), 202612);
    });

    test('entries are untouched', () async {
      final all = await repo.entriesBetween(0, 1 << 30);
      expect(all.length, v1Entries.length);
      String key(Entry e) => '${e.kind.name}|${e.amountPaise}|${e.day}|${e.category}';
      expect(all.map(key).toSet(), v1Entries.map(key).toSet());
    });

    test('goes all the way to v5 (batch_id, typed categories) and no budgets_v1 table is left', () async {
      expect(await userVersion(name), 8);
      expect(await columns(name, 'categories'), containsAll(['type', 'liquidity', 'obligation']));
      expect(await columns(name, 'entries'), contains('batch_id'));
      expect(await indexes(name, 'entries'), ['idx_entries_batch', 'idx_entries_day', 'idx_entries_goal', 'idx_entries_split', 'idx_entries_upi_ref']);
      expect((await repo.entriesBetween(0, 1 << 30)).every((x) => x.batchId == null), isTrue);
      expect(await tables(name), ['budgets', 'categories', 'entries', 'goal_targets', 'goals', 'mail_lists', 'no_spend', 'people', 'settings', 'used_mails']);
    });

    test('the migrated database works with the v2 API', () async {
      final food = (await repo.categories()).firstWhere((c) => c.name == 'Food & groceries');
      await repo.updateCategory(food.copyWith(name: 'Groceries'));
      expect((await repo.budgets(202612))['Groceries'], 600000);
      await expectLater(repo.addCategory('gym', Need.need), throwsA(isA<DuplicateCategoryError>()));
    });

    test('opening again is a no-op', () async {
      await closeDb(name);
      final again = await SqfliteRepository.open(name: name, now: DateTime(2027, 3, 1));
      expect((await again.categories()).length, 11, reason: '8 expense + 2 income + 1 investment, none added again');
      expect(await again.budgets(202612), hasLength(3));
      expect(await again.budgets(202703), isEmpty);
      expect((await again.entriesBetween(0, 1 << 30)).length, v1Entries.length);
      expect(await userVersion(name), 8);
    });

    test('the migrated database stores and deletes bulk batches', () async {
      await repo.saveEntries([
        for (var d = 1; d <= 3; d++)
          Entry(kind: EntryKind.income, amountPaise: 100, day: nov(d), category: 'Salary', batchId: 5),
      ]);
      expect((await repo.entriesBetween(0, 1 << 30)).where((x) => x.batchId == 5).length, 3);
      expect(await repo.deleteBatch(5), 3);
      expect((await repo.entriesBetween(0, 1 << 30)).length, v1Entries.length);
    });
  });

  group('migration v2 → v3', () {
    late String name;
    late SqfliteRepository repo;
    final v2Entries = [
      exp(100, n(3), 'Food & groceries'),
      exp(200, n(4), 'Outing'),
      inc(28350, n(1), 'Salary'),
      inv(700, n(2), 'Stocks'),
    ];

    setUp(() async {
      name = freshDb();
      await createV2(name,
          entries: v2Entries,
          categories: {'Food & groceries': Need.need, 'Outing': Need.want},
          budgets: {202611: {'Outing': 100000}, 202610: {'Food & groceries': 50000}});
      expect(await columns(name, 'entries'), isNot(contains('batch_id')), reason: 'fixture really is v2');
      await closeDb(name); // sqflite reuses an open instance per path; close so open() upgrades
      repo = await SqfliteRepository.open(name: name, now: DateTime(2026, 12, 2));
    });

    test('adds batch_id + index and goes on to v5', () async {
      expect(await userVersion(name), 8);
      expect(await columns(name, 'entries'), contains('batch_id'));
      expect(await indexes(name, 'entries'), ['idx_entries_batch', 'idx_entries_day', 'idx_entries_goal', 'idx_entries_split', 'idx_entries_upi_ref']);
      expect(await tables(name), ['budgets', 'categories', 'entries', 'goal_targets', 'goals', 'mail_lists', 'no_spend', 'people', 'settings', 'used_mails']);
    });

    test('keeps entries (as manual), categories, budgets, no-spend days and settings', () async {
      final all = await repo.entriesBetween(0, 1 << 30);
      String key(Entry e) => '${e.kind.name}|${e.amountPaise}|${e.day}|${e.category}';
      expect(all.map(key).toSet(), v2Entries.map(key).toSet());
      expect(all.every((x) => x.batchId == null), isTrue);
      final cats = await repo.categories();
      expect({for (final c in cats) if (c.type == MasterType.expense) c.name: c.kind},
          {'Food & groceries': Need.need, 'Outing': Need.want});
      expect([for (final c in cats) if (c.type != MasterType.expense) (c.type, c.name, c.liquidity)],
          [(MasterType.income, 'Salary', null), (MasterType.investment, 'Stocks', Liquidity.growth)]);
      expect(await repo.budgets(202611), {'Outing': 100000});
      expect(await repo.budgets(202610), {'Food & groceries': 50000});
      expect(await repo.budgets(202612), isEmpty, reason: 'v1→v2 budget move must not re-run');
      expect(await repo.noSpendDays(nov(1), nov(30)), {nov(12)});
      expect(await repo.getInt('investGoal'), 750000);
    });

    test('works with bulk batches afterwards and reopening is a no-op', () async {
      await repo.saveEntries([
        for (var d = 1; d <= 30; d++)
          Entry(kind: EntryKind.income, amountPaise: 94500, day: nov(d), category: 'Salary', batchId: 77),
      ]);
      await closeDb(name);
      final again = await SqfliteRepository.open(name: name);
      expect(await userVersion(name), 8);
      final all = await again.entriesBetween(0, 1 << 30);
      expect(all.where((x) => x.batchId == 77).length, 30);
      expect(await again.deleteBatch(77), 30);
      expect((await again.entriesBetween(0, 1 << 30)).length, v2Entries.length);
    });
  });

  group('migration v4 → v5', () {
    late String name;
    late SqfliteRepository repo;
    final v4Entries = [
      exp(100, n(3), 'Family'),
      exp(200, n(4), 'Outing'),
      exp(300, n(5), 'Home loan EMI'),
      inc(28350, n(1), 'Salary'),
      inc(5000, n(2), 'Family'), // same text as an expense category
      inc(800, n(6), 'Gift'),
      inc(700, n(7), 'Gift'), // used twice: one record
      inv(1000, n(2), 'Mutual fund SIP'),
      inv(500, n(3), 'PPF'),
      inv(2000, n(4), 'Emergency fund'),
      inv(300, n(5), 'Crypto'), // not a suggestion: growth
      e(EntryKind.lent, 400, n(8), person: 1), // no category: ignored
      e(EntryKind.repayment, 100, n(9), person: 1),
      Entry(kind: EntryKind.income, amountPaise: 94500, day: nov(10), category: 'AU', batchId: 42),
    ];
    const v4Categories = <V4Category>[
      (id: 3, name: 'Family', kind: Need.need, archived: false, obligation: false),
      (id: 7, name: 'Outing', kind: Need.want, archived: false, obligation: false),
      (id: 9, name: 'Home loan EMI', kind: Need.need, archived: false, obligation: true),
      (id: 12, name: 'Old club', kind: Need.want, archived: true, obligation: false),
    ];
    const v4Budgets = {
      202611: {'Family': 300000, 'Outing': 100000},
      202610: {'Old club': 5000},
    };

    setUp(() async {
      name = freshDb();
      await createV4(name, entries: v4Entries, categories: v4Categories, budgets: v4Budgets);
      expect(await columns(name, 'categories'), isNot(contains('type')), reason: 'fixture really is v4');
      expect(await userVersion(name), 4);
      await closeDb(name);
      repo = await SqfliteRepository.open(name: name, now: DateTime(2026, 12, 2));
    });

    test('goes on to the current version; categories get type + liquidity; no temp table left', () async {
      expect(await userVersion(name), 8);
      expect(await columns(name, 'categories'),
          ['id', 'type', 'name', 'kind', 'liquidity', 'archived', 'obligation', 'unit']);
      expect(await tables(name), ['budgets', 'categories', 'entries', 'goal_targets', 'goals', 'mail_lists', 'no_spend', 'people', 'settings', 'used_mails']);
      expect(await indexes(name, 'entries'), ['idx_entries_batch', 'idx_entries_day', 'idx_entries_goal', 'idx_entries_split', 'idx_entries_upi_ref']);
    });

    test('expense categories keep their id, Need/Want, archived and obligation flags', () async {
      final ex = [for (final c in await repo.categories()) if (c.type == MasterType.expense) c];
      expect([for (final c in ex) (c.id, c.name, c.kind, c.archived, c.isObligation, c.liquidity)], [
        (3, 'Family', Need.need, false, false, null),
        (9, 'Home loan EMI', Need.need, false, true, null),
        (12, 'Old club', Need.want, true, false, null),
        (7, 'Outing', Need.want, false, false, null),
      ]);
    });

    test('income sources used in entries become income records (one per name)', () async {
      final inc = [for (final c in await repo.categories()) if (c.type == MasterType.income) c];
      expect(inc.map((c) => c.name), ['AU', 'Family', 'Gift', 'Salary']);
      expect(inc.every((c) => !c.archived && !c.isObligation && c.liquidity == null), isTrue);
      expect(inc.map((c) => c.id).toSet().length, 4);
      expect(inc.every((c) => c.id! > 12), isTrue, reason: 'new ids never reuse an expense id');
    });

    test('investment types used in entries become records with default liquidity', () async {
      final inv = {
        for (final c in await repo.categories())
          if (c.type == MasterType.investment) c.name: c.liquidity,
      };
      expect(inv, {
        'Crypto': Liquidity.growth,
        'Emergency fund': Liquidity.liquid,
        'Mutual fund SIP': Liquidity.growth,
        'PPF': Liquidity.locked,
      });
      for (final e in inv.entries) {
        expect(e.value, Categories.liquidityOf(e.key));
      }
    });

    test('entries, budgets, no-spend days and settings are untouched', () async {
      final all = await repo.entriesBetween(0, 1 << 30);
      String key(Entry e) => '${e.kind.name}|${e.amountPaise}|${e.day}|${e.category}|${e.batchId}';
      expect(all.map(key).toSet(), v4Entries.map(key).toSet());
      expect(all.length, v4Entries.length);
      expect(await repo.budgets(202611), {'Family': 300000, 'Outing': 100000});
      expect(await repo.budgets(202610), {'Old club': 5000});
      expect(await repo.budgets(202612), isEmpty, reason: 'the v1 budget move must not run');
      expect(await repo.noSpendDays(nov(1), nov(30)), {nov(12)});
      expect(await repo.getInt(SettingKeys.payday), 7);
      expect((await repo.people()).single.name, 'Ravi');
    });

    test('names are now unique per type: the new rules apply after the migration', () async {
      final outingIncome = await repo.addCategory('outing', Need.want, type: MasterType.income);
      expect(outingIncome.id, greaterThan(12));
      await expectLater(repo.addCategory('FAMILY', Need.want),
          throwsA(isA<DuplicateCategoryError>().having((x) => x.type, 'type', MasterType.expense)));
      await expectLater(repo.addCategory('family', Need.want, type: MasterType.income),
          throwsA(isA<DuplicateCategoryError>().having((x) => x.type, 'type', MasterType.income)));
      await expectLater(repo.addCategory('ppf', Need.want, type: MasterType.investment),
          throwsA(isA<DuplicateCategoryError>().having((x) => x.type, 'type', MasterType.investment)));
      final newEx = await repo.addCategory('Gym', Need.want);
      expect(newEx.id, greaterThan(12), reason: 'AUTOINCREMENT sequence carried over');
    });

    test('renaming the migrated Family expense category leaves the Family income entry', () async {
      final fam = (await repo.categories()).firstWhere((c) => c.type == MasterType.expense && c.name == 'Family');
      await repo.updateCategory(fam.copyWith(name: 'Home'));
      final all = await repo.entriesBetween(0, 1 << 30);
      expect(all.firstWhere((x) => x.kind == EntryKind.expense && x.amountPaise == rs(100)).category, 'Home');
      expect(all.firstWhere((x) => x.kind == EntryKind.income && x.amountPaise == rs(5000)).category, 'Family');
      expect(await repo.budgets(202611), {'Home': 300000, 'Outing': 100000});
      final famIncome = (await repo.categories()).firstWhere((c) => c.type == MasterType.income && c.name == 'Family');
      await repo.updateCategory(famIncome.copyWith(name: 'Parents'));
      final after = await repo.entriesBetween(0, 1 << 30);
      expect(after.firstWhere((x) => x.kind == EntryKind.income && x.amountPaise == rs(5000)).category, 'Parents');
      expect(after.firstWhere((x) => x.kind == EntryKind.expense && x.amountPaise == rs(100)).category, 'Home');
      expect(await repo.budgets(202611), {'Home': 300000, 'Outing': 100000});
    });

    test('reopening is a no-op', () async {
      final before = [for (final c in await repo.categories()) (c.id, c.type, c.name, c.liquidity)];
      await closeDb(name);
      final again = await SqfliteRepository.open(name: name, now: DateTime(2027, 3, 1));
      expect(await userVersion(name), 8);
      expect([for (final c in await again.categories()) (c.id, c.type, c.name, c.liquidity)], before);
      expect(before.length, 4 + 4 + 4);
      expect((await again.entriesBetween(0, 1 << 30)).length, v4Entries.length);
      expect(await again.budgets(202703), isEmpty);
    });
  });

  test('migration v4 → v5 with case variants of one income name makes one record', () async {
    final name = freshDb();
    await createV4(name, entries: [
      inc(10, n(1), 'Salary'),
      inc(20, n(2), 'salary'),
      exp(5, n(3), 'salary'), // expense text is not touched by the income step
    ]);
    await closeDb(name);
    final repo = await SqfliteRepository.open(name: name);
    final inc0 = (await repo.categories()).where((c) => c.type == MasterType.income).toList();
    expect(inc0.length, 1, reason: 'UNIQUE(type, name NOCASE) keeps one');
    final entries = await repo.entriesOfKinds({EntryKind.income});
    expect(entries.length, 2, reason: 'no entry lost');
    expect(entries.map((x) => x.category).toSet(), {inc0.single.name}, reason: 'both linked to the one record');
    await repo.updateCategory(inc0.single.copyWith(name: 'Pay'));
    expect((await repo.entriesOfKinds({EntryKind.income})).map((x) => x.category), ['Pay', 'Pay']);
    expect((await repo.entriesOfKinds({EntryKind.expense})).single.category, 'salary');
  });

  test('migration v4 → v5 of an empty database', () async {
    final name = freshDb();
    await createV4(name, entries: const []);
    await closeDb(name);
    final repo = await SqfliteRepository.open(name: name);
    expect(await userVersion(name), 8);
    expect(await repo.categories(), isEmpty);
  });

  group('migration v5 → v6 (Pay & log)', () {
    test('adds the payment columns with safe defaults and keeps entries', () async {
      final name = freshDb();
      await createV4(name, entries: [exp(100, n(3))]);
      final repo = await SqfliteRepository.open(name: name, now: DateTime(2026, 12, 1));
      expect(await userVersion(name), 8);
      expect(await columns(name, 'entries'), containsAll(['upi_ref', 'payee', 'vpa', 'pending', 'split_group']));
      final all = await repo.entriesBetween(0, 1 << 30);
      expect(all.single.pending, isFalse);
      expect(all.single.splitGroup, isNull);
      expect(all.single.amountPaise, rs(100));
    });
  });

  group('migration v7 → v8 (goals)', () {
    test('adds units, grams, goal links and goal tables; old rows read as before', () async {
      final name = freshDb();
      await createV4(name, entries: [inv(500, n(3), 'Digital gold')]);
      final repo = await SqfliteRepository.open(name: name, now: DateTime(2026, 12, 1));
      expect(await userVersion(name), 8);
      expect(await columns(name, 'entries'), containsAll(['quantity_mg', 'goal_id']));
      expect(await columns(name, 'categories'), contains('unit'));
      expect(await tables(name), containsAll(['goals', 'goal_targets']));
      final e = (await repo.entriesOfKinds({EntryKind.investment})).single;
      expect((e.quantityMg, e.goalId), (null, null));
      expect((await repo.categories()).single.unit, MeasureUnit.rupees, reason: 'existing types stay in rupees');
      expect(await repo.goals(), isEmpty);
    });

    test('a goal needs its target after its start, and amounts above zero (CHECK)', () async {
      final name = freshDb();
      await SqfliteRepository.open(name: name);
      final db = await databaseFactoryFfi.openDatabase(p.join(await getDatabasesPath(), name));
      await expectLater(db.insert('goals', {'name': 'X', 'start_day': 5, 'target_day': 5}), throwsA(isA<DatabaseException>()));
      final id = await db.insert('goals', {'name': 'X', 'start_day': 5, 'target_day': 6});
      await expectLater(
          db.insert('goal_targets', {'goal_id': id, 'pos': 0, 'category': 'Gold', 'amount': 0}), throwsA(isA<DatabaseException>()));
    });
  });
}
