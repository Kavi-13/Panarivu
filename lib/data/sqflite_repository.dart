import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../core/format.dart';
import '../models/backup.dart';
import '../models/categories.dart';
import '../models/entry.dart';
import '../models/goals.dart';
import '../models/reconcile/mail_link.dart';
import 'repository.dart';

class SqfliteRepository implements BudgetRepository {
  final Database _db;
  SqfliteRepository._(this._db);

  static const schemaVersion = dataSchemaVersion;

  /// [now] decides which month old (v1, month-less) budgets are moved into.
  static Future<SqfliteRepository> open({String name = 'budget.db', DateTime? now}) async {
    final db = await openDatabase(
      p.join(await getDatabasesPath(), name),
      version: schemaVersion,
      onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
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
        await _createV2Tables(db);
        await _addV4Columns(db);
        await _migrateToV5(db);
        await _addV6Columns(db);
        await _createV7Tables(db);
        await _migrateToV8(db);
      },
      onUpgrade: (db, from, to) async {
        if (from < 2) await _migrateV1toV2(db, monthKey(now ?? DateTime.now()));
        if (from < 3) {
          await db.execute('ALTER TABLE entries ADD COLUMN batch_id INTEGER');
          await db.execute('CREATE INDEX idx_entries_batch ON entries(batch_id)');
        }
        if (from < 4) await _addV4Columns(db);
        if (from < 5) await _migrateToV5(db);
        if (from < 6) await _addV6Columns(db);
        if (from < 7) await _createV7Tables(db);
        if (from < 8) await _migrateToV8(db);
      },
      onOpen: _createV7Tables,
    );
    return SqfliteRepository._(db);
  }

  static Future<void> _createV2Tables(DatabaseExecutor db) async {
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
  }

  /// v4: expense categories can be marked as fixed obligations (EMI, loan) for FOIR.
  /// v6: Pay & log (UPI ref, payee, UPI ID, pending) and split groups.
  static Future<void> _addV6Columns(Database db) => db.transaction((txn) async {
        for (final c in ['upi_ref TEXT', 'payee TEXT', 'vpa TEXT', 'pending INTEGER NOT NULL DEFAULT 0', 'split_group INTEGER']) {
          await txn.execute('ALTER TABLE entries ADD COLUMN $c');
        }
        await txn.execute('CREATE INDEX idx_entries_split ON entries(split_group)');
        await txn.execute('CREATE INDEX idx_entries_upi_ref ON entries(upi_ref)');
      });

  /// v7: Reconcile. Ids of mails already used (never reused) and the user's sync lists.
  /// Not part of backups: a restore clears used_mails and moves the scan floor to now.
  static Future<void> _createV7Tables(DatabaseExecutor db) async {
    // IF NOT EXISTS: an early v7 dev build had mail_senders instead of mail_lists; onOpen
    // runs this again so such a database still gets every table.
    await db.execute('CREATE TABLE IF NOT EXISTS used_mails(message_id TEXT PRIMARY KEY, mail_at INTEGER NOT NULL)');
    await db.execute('CREATE INDEX IF NOT EXISTS idx_used_mails_at ON used_mails(mail_at)');
    await db.execute('CREATE TABLE IF NOT EXISTS mail_lists(list TEXT NOT NULL, value TEXT NOT NULL, PRIMARY KEY(list, value))');
  }

  /// v8: savings goals. Investment types get a unit (grams for gold/silver), investments
  /// the weight bought and the goal they are kept for. entries.goal_id has no foreign
  /// key (like split_group): deleting a goal clears it in the same transaction.
  static Future<void> _migrateToV8(Database db) => db.transaction((txn) async {
        await txn.execute('ALTER TABLE categories ADD COLUMN unit TEXT');
        await txn.execute('ALTER TABLE entries ADD COLUMN quantity_mg INTEGER CHECK(quantity_mg IS NULL OR quantity_mg > 0)');
        await txn.execute('ALTER TABLE entries ADD COLUMN goal_id INTEGER');
        await txn.execute('CREATE INDEX idx_entries_goal ON entries(goal_id)');
        await txn.execute('''CREATE TABLE goals(
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          name TEXT NOT NULL,
          start_day INTEGER NOT NULL,
          target_day INTEGER NOT NULL,
          on_home INTEGER NOT NULL DEFAULT 0,
          CHECK(target_day > start_day))''');
        await txn.execute('''CREATE TABLE goal_targets(
          goal_id INTEGER NOT NULL REFERENCES goals(id) ON DELETE CASCADE,
          pos INTEGER NOT NULL,
          category TEXT NOT NULL COLLATE NOCASE,
          amount INTEGER NOT NULL CHECK(amount > 0),
          PRIMARY KEY(goal_id, pos),
          UNIQUE(goal_id, category))''');
      });

  static Future<void> _addV4Columns(DatabaseExecutor db) =>
      db.execute('ALTER TABLE categories ADD COLUMN obligation INTEGER NOT NULL DEFAULT 0');

  /// v5: categories become typed master data (expense / income / investment), names
  /// unique per type. Income sources and investment types already used in entries
  /// become records, so every old entry stays linked.
  static Future<void> _migrateToV5(Database db) => db.transaction((txn) async {
        await txn.execute('''CREATE TABLE categories_v5(
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          type TEXT NOT NULL DEFAULT 'expense',
          name TEXT NOT NULL COLLATE NOCASE,
          kind TEXT NOT NULL,
          liquidity TEXT,
          archived INTEGER NOT NULL DEFAULT 0,
          obligation INTEGER NOT NULL DEFAULT 0,
          UNIQUE(type, name))''');
        await txn.execute('INSERT INTO categories_v5(id, type, name, kind, archived, obligation) '
            "SELECT id, 'expense', name, kind, archived, obligation FROM categories");
        await txn.execute('DROP TABLE categories');
        await txn.execute('ALTER TABLE categories_v5 RENAME TO categories');
        for (final (kind, type) in const [('income', MasterType.income), ('investment', MasterType.investment)]) {
          final used = await txn.rawQuery(
              'SELECT DISTINCT category FROM entries WHERE kind = ? AND category IS NOT NULL', [kind]);
          for (final r in used) {
            final name = r['category'] as String;
            await txn.insert(
              'categories',
              {
                'type': type.name,
                'name': name,
                'kind': Need.want.name,
                'liquidity': type == MasterType.investment ? Categories.liquidityOf(name).name : null,
              },
              conflictAlgorithm: ConflictAlgorithm.ignore,
            );
          }
          // "salary" and "Salary" → one record; point every entry at its spelling so it stays linked.
          await txn.execute(
              'UPDATE entries SET category = (SELECT c.name FROM categories c WHERE c.type = ? AND c.name = category COLLATE NOCASE) '
              'WHERE kind = ? AND category IS NOT NULL AND category NOT IN (SELECT name FROM categories WHERE type = ?)',
              [type.name, kind, type.name]);
        }
      });

  /// Entry kinds whose `category` column holds names of this master type.
  static String _entryKindOf(MasterType t) => switch (t) {
        MasterType.expense => 'expense',
        MasterType.income => 'income',
        MasterType.investment => 'investment',
      };

  /// v1 had fixed categories and one budget per category with no month.
  /// Keep every category the user actually used, and move old limits into [currentMonth].
  static Future<void> _migrateV1toV2(Database db, int currentMonth) async {
    const v1Needs = {'Family', 'Food & groceries', 'Transport', 'Recharge & bills', 'Health'};
    await db.transaction((txn) async {
      await txn.execute('ALTER TABLE budgets RENAME TO budgets_v1');
      await _createV2Tables(txn);
      final names = <String>{
        for (final r in await txn.rawQuery("SELECT DISTINCT category FROM entries WHERE kind = 'expense' AND category IS NOT NULL"))
          r['category'] as String,
        for (final r in await txn.query('budgets_v1')) r['category'] as String,
      };
      for (final n in names) {
        await txn.insert('categories', {'name': n, 'kind': (v1Needs.contains(n) ? Need.need : Need.want).name},
            conflictAlgorithm: ConflictAlgorithm.ignore);
      }
      await txn.execute(
          'INSERT INTO budgets(month, category, limit_amount) SELECT ?, category, limit_amount FROM budgets_v1 WHERE limit_amount > 0',
          [currentMonth]);
      // Same name in different case ("outing" vs "Outing") → one category; point everything at its spelling.
      const canonical = '(SELECT c.name FROM categories c WHERE c.name = category COLLATE NOCASE)';
      await txn.execute("UPDATE budgets SET category = $canonical WHERE category NOT IN (SELECT name FROM categories)");
      await txn.execute("UPDATE entries SET category = $canonical WHERE kind = 'expense' AND category IS NOT NULL "
          'AND category NOT IN (SELECT name FROM categories)');
      await txn.execute('DROP TABLE budgets_v1');
    });
  }

  @override
  Future<List<Entry>> entriesBetween(int fromDay, int toDay) async {
    final rows = await _db.query('entries',
        where: 'day BETWEEN ? AND ?', whereArgs: [fromDay, toDay], orderBy: 'day DESC, id DESC');
    return rows.map(Entry.fromMap).toList();
  }

  @override
  Future<List<Entry>> entriesOfKinds(Set<EntryKind> kinds) async {
    if (kinds.isEmpty) return [];
    final marks = List.filled(kinds.length, '?').join(',');
    final rows = await _db.query('entries',
        where: 'kind IN ($marks)', whereArgs: [for (final k in kinds) k.name], orderBy: 'day, id');
    return rows.map(Entry.fromMap).toList();
  }

  @override
  Future<void> saveEntries(List<Entry> entries, {List<Person> newPeople = const [], List<int> replaceBatches = const []}) {
    return _db.transaction((txn) async {
      for (final b in replaceBatches) {
        await txn.delete('entries', where: 'batch_id = ?', whereArgs: [b]);
      }
      final ids = <int>[];
      for (final person in newPeople) {
        ids.add(await txn.insert('people', person.toMap()..remove('id')));
      }
      for (final e in entries) {
        final pid = e.personId;
        final resolved = pid != null && pid < 0 ? e.copyWith(personId: ids[-pid - 1]) : e;
        await txn.insert('entries', resolved.toMap()..remove('id'));
      }
    });
  }

  @override
  Future<void> deleteEntry(int id) => _db.delete('entries', where: 'id = ?', whereArgs: [id]);

  @override
  Future<void> updateEntries(
      {List<Entry> update = const [],
      List<Entry> insert = const [],
      List<int> delete = const [],
      List<Person> newPeople = const [],
      List<UsedMail> usedMails = const []}) {
    if ([...update, ...insert].any((e) => e.amountPaise <= 0)) return Future.error(ArgumentError('amount must be > 0'));
    return _db.transaction((txn) async {
      final ids = <int>[];
      for (final person in newPeople) {
        ids.add(await txn.insert('people', person.toMap()..remove('id')));
      }
      Entry resolve(Entry e) {
        final pid = e.personId;
        return pid != null && pid < 0 ? e.copyWith(personId: ids[-pid - 1]) : e;
      }

      for (final id in delete) {
        await txn.delete('entries', where: 'id = ?', whereArgs: [id]);
      }
      for (final e in update) {
        final n = await txn.update('entries', resolve(e).toMap()..remove('id'), where: 'id = ?', whereArgs: [e.id]);
        if (n != 1) throw StateError('entry ${e.id} not found');
      }
      for (final e in insert) {
        await txn.insert('entries', resolve(e).toMap()..remove('id'));
      }
      for (final m in usedMails) {
        await txn.insert('used_mails', {'message_id': m.messageId, 'mail_at': m.mailAt.millisecondsSinceEpoch},
            conflictAlgorithm: ConflictAlgorithm.ignore);
      }
    });
  }

  @override
  Future<int> deleteBatch(int batchId) => _db.delete('entries', where: 'batch_id = ?', whereArgs: [batchId]);

  @override
  Future<List<Person>> people() async =>
      (await _db.query('people', orderBy: 'name COLLATE NOCASE')).map(Person.fromMap).toList();

  @override
  Future<Person> addPerson(Person person) async {
    final id = await _db.insert('people', person.toMap()..remove('id'));
    return Person(id: id, name: person.name, phone: person.phone);
  }

  @override
  Future<void> updatePerson(Person person) async {
    final n = person.id == null ? 0 : await _db.update('people', person.toMap()..remove('id'), where: 'id = ?', whereArgs: [person.id]);
    if (n == 0) throw StateError('No person with id ${person.id}');
  }

  // ---- categories ----

  @override
  Future<List<BudgetCategory>> categories() async =>
      (await _db.query('categories', orderBy: 'name COLLATE NOCASE')).map(BudgetCategory.fromMap).toList();

  @override
  Future<BudgetCategory> addCategory(String name, Need kind,
      {MasterType type = MasterType.expense, Liquidity? liquidity, MeasureUnit unit = MeasureUnit.rupees}) async {
    final c = BudgetCategory(type: type, name: name, kind: kind, liquidity: liquidity, unit: unit);
    try {
      final id = await _db.insert('categories', c.toMap()..remove('id'));
      return BudgetCategory(id: id, type: type, name: name, kind: kind, liquidity: liquidity, unit: unit);
    } on DatabaseException catch (e) {
      if (e.isUniqueConstraintError()) throw DuplicateCategoryError(name, type);
      rethrow;
    }
  }

  @override
  Future<void> updateCategory(BudgetCategory c) async {
    var type = c.type; // replaced by the stored type below (it is fixed at creation)
    try {
      await _db.transaction((txn) async {
        final old = (await txn.query('categories', where: 'id = ?', whereArgs: [c.id])).firstOrNull;
        if (old == null) throw StateError('No category with id ${c.id}');
        final oldName = old['name'] as String;
        type = MasterType.values.byName(old['type'] as String? ?? 'expense');
        // the type is fixed at creation
        await txn.update('categories', (c.toMap()..remove('id'))..['type'] = type.name,
            where: 'id = ?', whereArgs: [c.id]);
        if (oldName != c.name) {
          await txn.update('entries', {'category': c.name},
              where: 'kind = ? AND category = ?', whereArgs: [_entryKindOf(type), oldName]);
          if (type == MasterType.expense) {
            await txn.update('budgets', {'category': c.name}, where: 'category = ?', whereArgs: [oldName]);
          }
          if (type == MasterType.investment) {
            await txn.update('goal_targets', {'category': c.name}, where: 'category = ?', whereArgs: [oldName]);
          }
        }
      });
    } on DatabaseException catch (e) {
      if (e.isUniqueConstraintError()) throw DuplicateCategoryError(c.name, type);
      rethrow;
    }
  }

  // ---- goals ----

  static Future<List<Goal>> _readGoals(DatabaseExecutor db, {String orderBy = 'target_day, id'}) async {
    final targets = <int, List<GoalTarget>>{};
    for (final r in await db.query('goal_targets', orderBy: 'goal_id, pos')) {
      targets.putIfAbsent(r['goal_id'] as int, () => []).add(GoalTarget(category: r['category'] as String, amount: r['amount'] as int));
    }
    return [
      for (final r in await db.query('goals', orderBy: orderBy))
        Goal.fromMap({...r, 'targets': const []}).copyWith(targets: targets[r['id']] ?? const []),
    ];
  }

  static Future<void> _writeTargets(DatabaseExecutor txn, int goalId, List<GoalTarget> targets) async {
    await txn.delete('goal_targets', where: 'goal_id = ?', whereArgs: [goalId]);
    for (final (i, t) in targets.indexed) {
      await txn.insert('goal_targets', {'goal_id': goalId, 'pos': i, 'category': t.category, 'amount': t.amount});
    }
  }

  static Map<String, Object?> _goalRow(Goal g) => g.toMap()..remove('targets');

  @override
  Future<List<Goal>> goals() => _readGoals(_db);

  @override
  Future<Goal> saveGoal(Goal goal) => _db.transaction((txn) async {
        var id = goal.id;
        if (id == null) {
          id = await txn.insert('goals', _goalRow(goal)..remove('id'));
        } else {
          final n = await txn.update('goals', _goalRow(goal)..remove('id'), where: 'id = ?', whereArgs: [id]);
          if (n != 1) throw StateError('No goal with id $id');
        }
        await _writeTargets(txn, id, goal.targets);
        return goal.copyWith(id: id);
      });

  @override
  Future<void> deleteGoal(int id) => _db.transaction((txn) async {
        await txn.update('entries', {'goal_id': null}, where: 'goal_id = ?', whereArgs: [id]);
        await txn.delete('goals', where: 'id = ?', whereArgs: [id]); // targets go with it (ON DELETE CASCADE)
      });

  // ---- monthly budgets ----

  @override
  Future<Map<String, int>> budgets(int monthKey) async => {
        for (final r in await _db.query('budgets', where: 'month = ?', whereArgs: [monthKey]))
          r['category'] as String: r['limit_amount'] as int,
      };

  @override
  Future<Map<int, Map<String, int>>> budgetsBetween(int fromMonth, int toMonth) async {
    final out = <int, Map<String, int>>{};
    for (final r in await _db.query('budgets', where: 'month BETWEEN ? AND ?', whereArgs: [fromMonth, toMonth])) {
      out.putIfAbsent(r['month'] as int, () => {})[r['category'] as String] = r['limit_amount'] as int;
    }
    return out;
  }

  @override
  Future<void> setBudget(int monthKey, String category, int limitPaise) async {
    if (limitPaise <= 0) {
      await _db.delete('budgets', where: 'month = ? AND category = ?', whereArgs: [monthKey, category]);
    } else {
      await _db.insert('budgets', {'month': monthKey, 'category': category, 'limit_amount': limitPaise},
          conflictAlgorithm: ConflictAlgorithm.replace);
    }
  }

  @override
  Future<int?> latestBudgetMonthBefore(int monthKey) async {
    final r = await _db.rawQuery('SELECT MAX(month) AS m FROM budgets WHERE month < ?', [monthKey]);
    return r.first['m'] as int?;
  }

  @override
  Future<int> copyBudgets(int fromMonth, int toMonth) => _db.transaction((txn) async {
        Future<int> count() async =>
            (await txn.rawQuery('SELECT COUNT(*) AS n FROM budgets WHERE month = ?', [toMonth])).first['n'] as int;
        final before = await count();
        await txn.rawInsert(
          'INSERT OR IGNORE INTO budgets(month, category, limit_amount) '
          'SELECT ?, category, limit_amount FROM budgets WHERE month = ?',
          [toMonth, fromMonth],
        );
        return await count() - before;
      });

  @override
  Future<Set<int>> noSpendDays(int fromDay, int toDay) async => {
        for (final r in await _db.query('no_spend', where: 'day BETWEEN ? AND ?', whereArgs: [fromDay, toDay]))
          r['day'] as int,
      };

  @override
  Future<void> setNoSpend(int day, bool value) async {
    if (value) {
      await _db.insert('no_spend', {'day': day}, conflictAlgorithm: ConflictAlgorithm.ignore);
    } else {
      await _db.delete('no_spend', where: 'day = ?', whereArgs: [day]);
    }
  }

  @override
  Future<int> getInt(String key, {int fallback = 0}) async {
    final r = await _db.query('settings', where: 'key = ?', whereArgs: [key]);
    return r.isEmpty ? fallback : r.first['value'] as int;
  }

  @override
  Future<void> setInt(String key, int value) =>
      _db.insert('settings', {'key': key, 'value': value}, conflictAlgorithm: ConflictAlgorithm.replace);

  // ---- Reconcile (Gmail) ----

  @override
  Future<Set<String>> usedMailIds(Iterable<String> messageIds) async {
    final ids = messageIds.toSet().toList();
    final out = <String>{};
    for (var i = 0; i < ids.length; i += 500) {
      final chunk = ids.sublist(i, i + 500 > ids.length ? ids.length : i + 500);
      final rows = await _db.query('used_mails',
          columns: ['message_id'], where: 'message_id IN (${List.filled(chunk.length, '?').join(',')})', whereArgs: chunk);
      out.addAll(rows.map((r) => r['message_id'] as String));
    }
    return out;
  }

  @override
  Future<void> addUsedMails(List<UsedMail> mails) async {
    final batch = _db.batch();
    for (final m in mails) {
      batch.insert('used_mails', {'message_id': m.messageId, 'mail_at': m.mailAt.millisecondsSinceEpoch},
          conflictAlgorithm: ConflictAlgorithm.ignore);
    }
    await batch.commit(noResult: true);
  }

  @override
  Future<void> deleteUsedMailsBefore(DateTime floor) =>
      _db.delete('used_mails', where: 'mail_at < ?', whereArgs: [floor.millisecondsSinceEpoch]);

  @override
  Future<List<String>> mailList(MailList list) async => [
        for (final r in await _db.query('mail_lists', where: 'list = ?', whereArgs: [list.name], orderBy: 'value'))
          r['value'] as String,
      ];

  @override
  Future<void> setMailList(MailList list, List<String> values) => _db.transaction((txn) async {
        await txn.delete('mail_lists', where: 'list = ?', whereArgs: [list.name]);
        for (final v in {for (final v in values) v.trim().toLowerCase()}.where((v) => v.isNotEmpty)) {
          await txn.insert('mail_lists', {'list': list.name, 'value': v});
        }
      });

  // ---- backup ----

  @override
  Future<BackupSnapshot> exportAll() => _db.transaction((txn) async {
        final budgets = <int, Map<String, int>>{};
        for (final r in await txn.query('budgets', orderBy: 'month, category')) {
          budgets.putIfAbsent(r['month'] as int, () => {})[r['category'] as String] = r['limit_amount'] as int;
        }
        return BackupSnapshot(
          schema: schemaVersion,
          exportedAt: DateTime.now(),
          people: (await txn.query('people', orderBy: 'id')).map(Person.fromMap).toList(),
          categories: (await txn.query('categories', orderBy: 'id')).map(BudgetCategory.fromMap).toList(),
          entries: (await txn.query('entries', orderBy: 'id')).map(Entry.fromMap).toList(),
          budgets: budgets,
          noSpend: {for (final r in await txn.query('no_spend')) r['day'] as int},
          settings: {
            for (final r in await txn.query('settings'))
              if (!MailSettings.deviceState.contains(r['key'])) r['key'] as String: r['value'] as int, // device state, not data
          },
          goals: await _readGoals(txn, orderBy: 'id'),
        );
      });

  @override
  Future<void> importAll(BackupSnapshot s) => _db.transaction((txn) async {
        // Children first (entries → people), then everything else.
        // Used-mail ids belong to the old data: clear them, and (below) never search
        // Gmail before the restore, so old mails don't come back as "unknown".
        for (final t in ['entries', 'people', 'categories', 'budgets', 'no_spend', 'settings', 'used_mails', 'goal_targets', 'goals']) {
          await txn.delete(t);
        }
        final batch = txn.batch();
        for (final p in s.people) {
          batch.insert('people', p.toMap());
        }
        for (final c in s.categories) {
          batch.insert('categories', c.toMap());
        }
        for (final e in s.entries) {
          batch.insert('entries', e.toMap());
        }
        for (final m in s.budgets.entries) {
          for (final b in m.value.entries) {
            batch.insert('budgets', {'month': m.key, 'category': b.key, 'limit_amount': b.value});
          }
        }
        for (final d in s.noSpend) {
          batch.insert('no_spend', {'day': d});
        }
        for (final kv in s.settings.entries) {
          if (MailSettings.deviceState.contains(kv.key)) continue;
          batch.insert('settings', {'key': kv.key, 'value': kv.value});
        }
        batch.insert('settings', {'key': MailRetention.floorKey, 'value': DateTime.now().millisecondsSinceEpoch});
        for (final g in s.goals) {
          batch.insert('goals', _goalRow(g));
          for (final (i, t) in g.targets.indexed) {
            batch.insert('goal_targets', {'goal_id': g.id, 'pos': i, 'category': t.category, 'amount': t.amount});
          }
        }
        await batch.commit(noResult: true);
        final goalIds = {for (final g in s.goals) g.id};
        if (s.entries.any((e) => e.goalId != null && !goalIds.contains(e.goalId))) {
          throw ArgumentError('an entry points to a missing goal'); // rolls the restore back
        }
      });
}
