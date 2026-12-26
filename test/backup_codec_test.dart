import 'dart:convert';

import 'package:budget_tracker/data/memory_repository.dart';
import 'package:budget_tracker/data/repository.dart';
import 'package:budget_tracker/models/backup.dart';
import 'package:budget_tracker/models/categories.dart';
import 'package:budget_tracker/models/entry.dart';
import 'package:budget_tracker/models/goals.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/backup_fixtures.dart';

/// Comparable view of a snapshot (models have no ==).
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

BackupSnapshot decode(String text, {int maxSchema = dataSchemaVersion}) =>
    BackupCodec.decode(text, maxSchema: maxSchema);

void main() {
  late BackupSnapshot sample;
  late Map<String, dynamic> json;

  setUp(() async {
    final repo = MemoryRepository();
    await seedBackupData(repo);
    sample = await repo.exportAll();
    json = jsonDecode(BackupCodec.encode(sample)) as Map<String, dynamic>;
  });

  /// Encodes [json] after [edit] and expects decode to fail with [kind].
  void expectError(BackupErrorKind kind, void Function(Map<String, dynamic> j) edit, {int maxSchema = dataSchemaVersion}) {
    edit(json);
    expect(
      () => decode(jsonEncode(json), maxSchema: maxSchema),
      throwsA(isA<BackupError>()
          .having((e) => e.kind, 'kind', kind)
          .having((e) => e.message, 'message', isNotEmpty)),
    );
  }

  Map<String, dynamic> data() => json['data'] as Map<String, dynamic>;
  Map<String, dynamic> row(String table, [int i = 0]) => (data()[table] as List)[i] as Map<String, dynamic>;

  group('round trip', () {
    test('realistic dataset survives encode → decode unchanged', () {
      expect(sample.entries.where((e) => e.batchId != null).length, 61, reason: 'two bulk salary batches (Oct 31 + Nov 30 days)');
      expect(sample.categories.map((c) => c.type).toSet(), MasterType.values.toSet());
      final back = decode(BackupCodec.encode(sample));
      expect(plain(back), plain(sample));
      expect(back.exportedAt.isAtSameMomentAs(sample.exportedAt), isTrue);
    });

    test('header fields', () {
      expect(json['app'], 'budget_tracker');
      expect(json['format'], 1);
      expect(json['schema'], dataSchemaVersion);
      expect(DateTime.parse(json['exportedAt'] as String).isUtc, isTrue);
      expect(data().keys, containsAll(BackupCodec.tables));
    });

    test('unicode names and notes are kept exactly', () {
      final back = decode(BackupCodec.encode(sample));
      expect(back.people.map((p) => p.name), contains('Zoë Ñandú 李'));
      expect(back.categories.map((c) => c.name), contains('चाय & नाश्ता'));
      expect(back.entries.map((e) => e.note), contains('Ünïcødé "quotes" \\ back\nnew line 😀'));
      expect(back.budgets[202611]!['चाय & नाश्ता'], 50000);
    });

    test('large amounts stay exact integer paise', () {
      const huge = 4611686018427387904; // 2^62 paise, beyond double precision
      final s = BackupSnapshot(
        schema: dataSchemaVersion,
        exportedAt: DateTime.utc(2026, 12, 5),
        entries: const [Entry(id: 1, kind: EntryKind.expense, amountPaise: huge + 1, day: 20000)],
        budgets: const {
          202612: {'Rent': huge - 1},
        },
      );
      final back = decode(BackupCodec.encode(s));
      expect(back.entries.single.amountPaise, huge + 1);
      expect(back.budgets[202612]!['Rent'], huge - 1);
      expect(back.entries.single.amountPaise, isA<int>());
    });

    test('empty database round-trips', () {
      final s = BackupSnapshot(schema: dataSchemaVersion, exportedAt: DateTime.utc(2026));
      final back = decode(BackupCodec.encode(s));
      expect(plain(back), plain(s));
      expect(back.dayRange, isNull);
    });

    test('older supported schema is accepted', () {
      expect(decode(BackupCodec.encode(sample), maxSchema: dataSchemaVersion + 3).schema, dataSchemaVersion);
    });

    test('snapshot helpers: day range and budget count', () {
      final r = sample.dayRange!;
      expect(r.$1, lessThanOrEqualTo(r.$2));
      expect(sample.budgetCount, 7, reason: '5 sample limits + 2 more');
    });
  });

  group('validation', () {
    test('not JSON', () {
      expect(() => decode('hello'), throwsA(isA<BackupError>().having((e) => e.kind, 'kind', BackupErrorKind.notJson)));
      expect(() => decode(''), throwsA(isA<BackupError>().having((e) => e.kind, 'kind', BackupErrorKind.notJson)));
    });

    test('JSON that is not an object', () {
      expect(() => decode('[1,2]'), throwsA(isA<BackupError>().having((e) => e.kind, 'kind', BackupErrorKind.notBackup)));
    });

    test('wrong app', () => expectError(BackupErrorKind.notBackup, (j) => j['app'] = 'other_app'));
    test('missing app', () => expectError(BackupErrorKind.notBackup, (j) => j.remove('app')));
    test('newer format', () {
      expectError(BackupErrorKind.unsupportedFormat, (j) => j['format'] = 2);
    });
    test('format of wrong type', () => expectError(BackupErrorKind.unsupportedFormat, (j) => j['format'] = '1'));
    test('schema newer than the app is refused', () {
      expectError(BackupErrorKind.newerSchema, (j) => j['schema'] = dataSchemaVersion + 1);
    });
    test('schema older than typed master data', () => expectError(BackupErrorKind.unsupportedFormat, (j) => j['schema'] = 4));
    test('schema missing', () => expectError(BackupErrorKind.unsupportedFormat, (j) => j.remove('schema')));
    test('exportedAt not a date', () => expectError(BackupErrorKind.badRow, (j) => j['exportedAt'] = 'yesterday'));
    test('no data section', () => expectError(BackupErrorKind.missingTable, (j) => j.remove('data')));

    for (final t in BackupCodec.tables) {
      test('missing table $t', () => expectError(BackupErrorKind.missingTable, (j) => (j['data'] as Map).remove(t)));
    }
    test('table of wrong shape', () => expectError(BackupErrorKind.missingTable, (j) => data()['entries'] = {'a': 1}));

    test('row that is not an object', () => expectError(BackupErrorKind.badRow, (j) => (data()['people'] as List).add(3)));
    test('amount as decimal (not paise)', () => expectError(BackupErrorKind.badRow, (j) => row('entries')['amount'] = 12.5));
    test('amount as string', () => expectError(BackupErrorKind.badRow, (j) => row('entries')['amount'] = '100'));
    test('amount zero', () => expectError(BackupErrorKind.badRow, (j) => row('entries')['amount'] = 0));
    test('negative amount', () => expectError(BackupErrorKind.badRow, (j) => row('entries')['amount'] = -5));
    test('unknown entry kind', () => expectError(BackupErrorKind.badRow, (j) => row('entries')['kind'] = 'gift'));
    test('entry without id', () => expectError(BackupErrorKind.badRow, (j) => row('entries').remove('id')));
    test('duplicate entry ids', () => expectError(BackupErrorKind.badRow, (j) => row('entries', 1)['id'] = row('entries')['id']));
    test('entry pointing to a missing person',
        () => expectError(BackupErrorKind.badRow, (j) => row('entries')['person_id'] = 999));
    test('day as string', () => expectError(BackupErrorKind.badRow, (j) => row('entries')['day'] = '2026-11-01'));
    test('batch id as string', () => expectError(BackupErrorKind.badRow, (j) => row('entries')['batch_id'] = 'x'));
    test('person without name', () => expectError(BackupErrorKind.badRow, (j) => row('people')['name'] = ''));
    test('person phone of wrong type', () => expectError(BackupErrorKind.badRow, (j) => row('people')['phone'] = 98));
    test('unknown master type', () => expectError(BackupErrorKind.badRow, (j) => row('categories')['type'] = 'loan'));
    test('unknown need/want', () => expectError(BackupErrorKind.badRow, (j) => row('categories')['kind'] = 'maybe'));
    test('unknown liquidity', () => expectError(BackupErrorKind.badRow, (j) => row('categories')['liquidity'] = 'frozen'));
    test('archived flag not 0/1', () => expectError(BackupErrorKind.badRow, (j) => row('categories')['archived'] = true));
    test('duplicate category name in one type (case-insensitive)', () {
      expectError(BackupErrorKind.badRow, (j) {
        final first = row('categories');
        (data()['categories'] as List).add({...first, 'id': 9999, 'name': (first['name'] as String).toUpperCase()});
      });
    });
    test('budget with bad month', () => expectError(BackupErrorKind.badRow, (j) => row('budgets')['month'] = 202613));
    test('budget limit zero', () => expectError(BackupErrorKind.badRow, (j) => row('budgets')['limit_amount'] = 0));
    test('two limits for one category in one month',
        () => expectError(BackupErrorKind.badRow, (j) => (data()['budgets'] as List).add(Map.of(row('budgets')))));
    test('no-spend day not a number', () => expectError(BackupErrorKind.badRow, (j) => (data()['no_spend'] as List).add('x')));
    test('setting not an integer', () => expectError(BackupErrorKind.badRow, (j) => (data()['settings'] as Map)['payday'] = '7'));

    test('messages are user-readable', () {
      try {
        decode(jsonEncode({...json, 'schema': 99}));
        fail('should throw');
      } on BackupError catch (e) {
        expect(e.message, contains('newer version'));
        expect(e.toString(), e.message);
      }
    });
  });

  group('goals (schema 8)', () {
    const goal = Goal(
        id: 4,
        name: "Amma & Appa's 60th wedding",
        startDay: 20454,
        targetDay: 21000,
        onHome: true,
        targets: [GoalTarget(category: 'Gold', amount: 8000), GoalTarget(category: 'Cash', amount: 6000000)]);
    final gold = BudgetCategory(id: 90, type: MasterType.investment, name: 'Gold', unit: MeasureUnit.grams);
    const bought = Entry(
        id: 900, kind: EntryKind.investment, amountPaise: 780000, day: 20500, category: 'Gold', quantityMg: 1000, goalId: 4);

    BackupSnapshot withGoal() => BackupSnapshot(
        schema: dataSchemaVersion,
        exportedAt: DateTime.utc(2026, 12, 26),
        categories: [gold],
        entries: [bought],
        goals: const [goal]);

    test('goals, units, grams and goal links survive encode → decode', () {
      final s = withGoal();
      expect(plain(decode(BackupCodec.encode(s))), plain(s));
    });

    test('a backup from before goals (no goals section) reads with none', () {
      final j = jsonDecode(BackupCodec.encode(withGoal())) as Map<String, dynamic>;
      final d = j['data'] as Map<String, dynamic>;
      d.remove('goals');
      (d['entries'] as List).clear();
      j['schema'] = 7;
      final s = decode(jsonEncode(j));
      expect(s.goals, isEmpty);
      expect(s.categories.single.unit, MeasureUnit.grams);
    });

    void broken(void Function(Map<String, dynamic> data) edit) {
      final j = jsonDecode(BackupCodec.encode(withGoal())) as Map<String, dynamic>;
      edit(j['data'] as Map<String, dynamic>);
      expect(() => decode(jsonEncode(j)), throwsA(isA<BackupError>().having((e) => e.kind, 'kind', BackupErrorKind.badRow)));
    }

    test('an entry pointing to a missing goal is refused', () => broken((d) => (d['goals'] as List).clear()));
    test('a goal with no targets is refused', () => broken((d) => ((d['goals'] as List).first as Map)['targets'] = []));
    test('a target of zero is refused',
        () => broken((d) => (((d['goals'] as List).first as Map)['targets'] as List).first['amount'] = 0));
    test('a zero weight is refused', () => broken((d) => ((d['entries'] as List).first as Map)['quantity_mg'] = 0));
    test('an unknown unit is refused', () => broken((d) => ((d['categories'] as List).first as Map)['unit'] = 'kg'));
  });
}
