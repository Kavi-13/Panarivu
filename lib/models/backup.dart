import 'dart:convert';

import 'categories.dart';
import 'entry.dart';
import 'goals.dart';

/// Everything the app stores, as one value: what a backup file holds.
/// Money stays integer paise; days are day keys, months are yyyymm keys.
class BackupSnapshot {
  /// Storage schema version the data was read from (`SqfliteRepository.schemaVersion`).
  final int schema;
  final DateTime exportedAt;
  final List<Person> people;

  /// Master records of every type (expense, income, investment), archived included.
  final List<BudgetCategory> categories;
  final List<Entry> entries;

  /// monthKey → category → limit in paise.
  final Map<int, Map<String, int>> budgets;
  final Set<int> noSpend;
  final Map<String, int> settings;

  /// Savings goals with their targets (schema 8+; older backups have none).
  final List<Goal> goals;

  const BackupSnapshot({
    required this.schema,
    required this.exportedAt,
    this.people = const [],
    this.categories = const [],
    this.entries = const [],
    this.budgets = const {},
    this.noSpend = const {},
    this.settings = const {},
    this.goals = const [],
  });

  BackupSnapshot copyWith({Map<String, int>? settings, DateTime? exportedAt, List<Goal>? goals}) => BackupSnapshot(
        schema: schema,
        exportedAt: exportedAt ?? this.exportedAt,
        people: people,
        categories: categories,
        entries: entries,
        budgets: budgets,
        noSpend: noSpend,
        settings: settings ?? this.settings,
        goals: goals ?? this.goals,
      );

  /// First and last day key that has an entry or a no-spend mark (null when empty).
  (int, int)? get dayRange {
    final days = [for (final e in entries) e.day, ...noSpend];
    if (days.isEmpty) return null;
    var lo = days.first, hi = days.first;
    for (final d in days) {
      if (d < lo) lo = d;
      if (d > hi) hi = d;
    }
    return (lo, hi);
  }

  int get budgetCount => budgets.values.fold(0, (a, m) => a + m.length);
}

/// Why a file could not be read as a backup. [message] is shown to the user as is.
enum BackupErrorKind { notJson, notBackup, unsupportedFormat, newerSchema, missingTable, badRow }

class BackupError implements Exception {
  final BackupErrorKind kind;
  final String message;
  const BackupError(this.kind, this.message);
  @override
  String toString() => message;
}

/// Reads and writes the versioned backup JSON:
/// `{app, format, schema, exportedAt, data: {people, categories, entries, budgets, no_spend, settings, goals}}`.
/// `goals` is optional: backups made before schema 8 have none.
class BackupCodec {
  BackupCodec._();

  static const app = 'budget_tracker';
  static const format = 1;

  /// Oldest storage schema this format was written from (typed master data, v5).
  static const minSchema = 5;
  static const tables = ['people', 'categories', 'entries', 'budgets', 'no_spend', 'settings'];

  static String encode(BackupSnapshot s) => const JsonEncoder.withIndent(' ').convert({
        'app': app,
        'format': format,
        'schema': s.schema,
        'exportedAt': s.exportedAt.toUtc().toIso8601String(),
        'data': {
          'people': [for (final p in s.people) p.toMap()],
          'categories': [for (final c in s.categories) c.toMap()],
          'entries': [for (final e in s.entries) e.toMap()],
          'budgets': [
            for (final m in s.budgets.entries)
              for (final b in m.value.entries) {'month': m.key, 'category': b.key, 'limit_amount': b.value},
          ],
          'no_spend': [...s.noSpend.toList()..sort()],
          'settings': s.settings,
          'goals': [for (final g in s.goals) g.toMap()],
        },
      });

  /// Parses and validates [text]. Refuses files of another app, an unknown format,
  /// a schema newer than [maxSchema] (made by a newer app) or with any malformed row.
  static BackupSnapshot decode(String text, {required int maxSchema}) {
    final Object? root;
    try {
      root = jsonDecode(text);
    } on FormatException {
      throw const BackupError(BackupErrorKind.notJson, 'This file is not a backup (it could not be read as JSON).');
    }
    if (root is! Map<String, Object?> || root['app'] != app) {
      throw const BackupError(BackupErrorKind.notBackup, 'This file is not a Panarivu backup.');
    }
    final f = root['format'];
    if (f is! int || f != format) {
      throw BackupError(BackupErrorKind.unsupportedFormat,
          f is int && f > format
              ? 'This backup was made by a newer version of Panarivu. Update the app, then restore.'
              : 'This backup format is not supported.');
    }
    final schema = root['schema'];
    if (schema is! int || schema < minSchema) {
      throw const BackupError(BackupErrorKind.unsupportedFormat, 'This backup format is not supported.');
    }
    if (schema > maxSchema) {
      throw const BackupError(BackupErrorKind.newerSchema,
          'This backup was made by a newer version of Panarivu. Update the app, then restore.');
    }
    final exportedAt = DateTime.tryParse(root['exportedAt'] is String ? root['exportedAt'] as String : '');
    if (exportedAt == null) throw _bad('exportedAt', 'missing or not a date');
    final data = root['data'];
    if (data is! Map<String, Object?>) {
      throw const BackupError(BackupErrorKind.missingTable, 'The backup has no data section.');
    }
    for (final t in tables) {
      final v = data[t];
      if (t == 'settings' ? v is! Map : v is! List) {
        throw BackupError(BackupErrorKind.missingTable, 'The backup is incomplete: "$t" is missing.');
      }
    }

    final people = _rows(data, 'people', (r) {
      return Person(id: _int(r, 'id', 'people'), name: _str(r, 'name', 'people')!, phone: _str(r, 'phone', 'people', nullable: true));
    });
    _unique(people.map((p) => p.id!), 'people');

    final categories = _rows(data, 'categories', (r) {
      const t = 'categories';
      return BudgetCategory(
        id: _int(r, 'id', t),
        type: _enum(MasterType.values, r, 'type', t)!,
        name: _str(r, 'name', t)!,
        kind: _enum(Need.values, r, 'kind', t)!,
        liquidity: _enum(Liquidity.values, r, 'liquidity', t, nullable: true),
        archived: _flag(r, 'archived', t),
        isObligation: _flag(r, 'obligation', t),
        unit: _enum(MeasureUnit.values, r, 'unit', t, nullable: true) ?? MeasureUnit.rupees,
      );
    });
    _unique(categories.map((c) => c.id!), 'categories');
    _unique(categories.map((c) => '${c.type.name}/${_nocase(c.name)}'), 'categories', what: 'name');

    final personIds = {for (final p in people) p.id};
    final entries = _rows(data, 'entries', (r) {
      const t = 'entries';
      final e = Entry(
        id: _int(r, 'id', t),
        kind: _enum(EntryKind.values, r, 'kind', t)!,
        amountPaise: _int(r, 'amount', t)!,
        day: _int(r, 'day', t)!,
        category: _str(r, 'category', t, nullable: true),
        personId: _int(r, 'person_id', t, nullable: true),
        note: _str(r, 'note', t, nullable: true) ?? '',
        batchId: _int(r, 'batch_id', t, nullable: true),
        upiRef: _str(r, 'upi_ref', t, nullable: true),
        payee: _str(r, 'payee', t, nullable: true),
        vpa: _str(r, 'vpa', t, nullable: true),
        pending: _flag(r, 'pending', t),
        splitGroup: _int(r, 'split_group', t, nullable: true),
        quantityMg: _int(r, 'quantity_mg', t, nullable: true),
        goalId: _int(r, 'goal_id', t, nullable: true),
      );
      if ((e.quantityMg ?? 1) <= 0) throw _bad(t, 'a weight is not above zero');
      if (e.amountPaise <= 0) throw _bad(t, 'an amount is not above zero');
      if (e.personId != null && !personIds.contains(e.personId)) throw _bad(t, 'an entry points to a missing person');
      return e;
    });
    _unique(entries.map((e) => e.id!), 'entries');

    final budgets = <int, Map<String, int>>{};
    _rows(data, 'budgets', (r) {
      const t = 'budgets';
      final month = _int(r, 'month', t)!;
      final limit = _int(r, 'limit_amount', t)!;
      if (month % 100 < 1 || month % 100 > 12) throw _bad(t, 'a month is not valid');
      if (limit <= 0) throw _bad(t, 'a limit is not above zero');
      final m = budgets.putIfAbsent(month, () => {});
      final cat = _str(r, 'category', t)!;
      if (m.containsKey(cat)) throw _bad(t, 'a category has two limits in one month');
      m[cat] = limit;
      return null;
    });

    final noSpend = <int>{};
    for (final d in data['no_spend'] as List) {
      if (d is! int) throw _bad('no_spend', 'a day is not a number');
      noSpend.add(d);
    }

    final settings = <String, int>{};
    for (final s in (data['settings'] as Map).entries) {
      if (s.key is! String || s.value is! int) throw _bad('settings', 'a value is not a whole number');
      settings[s.key as String] = s.value as int;
    }

    final goalRows = data['goals'] ?? const [];
    if (goalRows is! List) throw _bad('goals', 'not a list');
    final goals = _rows({'goals': goalRows}, 'goals', (r) {
      const t = 'goals';
      final targets = r['targets'];
      if (targets is! List) throw _bad(t, '"targets" must be a list');
      final g = Goal(
        id: _int(r, 'id', t),
        name: _str(r, 'name', t)!,
        startDay: _int(r, 'start_day', t)!,
        targetDay: _int(r, 'target_day', t)!,
        onHome: _flag(r, 'on_home', t),
        targets: _rows({t: targets}, t, (x) => GoalTarget(category: _str(x, 'category', t)!, amount: _int(x, 'amount', t)!)),
      );
      final why = Goals.check(g);
      if (why != null) throw _bad(t, why.toLowerCase());
      return g;
    });
    _unique(goals.map((g) => g.id!), 'goals');
    final goalIds = {for (final g in goals) g.id};
    if (entries.any((e) => e.goalId != null && !goalIds.contains(e.goalId))) {
      throw _bad('entries', 'an entry points to a missing goal');
    }

    return BackupSnapshot(
      schema: schema,
      goals: goals,
      exportedAt: exportedAt,
      people: people,
      categories: categories,
      entries: entries,
      budgets: budgets,
      noSpend: noSpend,
      settings: settings,
    );
  }

  /// SQLite's NOCASE: folds ASCII letters only (the app's uniqueness rule).
  static String _nocase(String s) =>
      s.replaceAllMapped(RegExp('[A-Z]'), (m) => m[0]!.toLowerCase());

  static BackupError _bad(String table, String why) =>
      BackupError(BackupErrorKind.badRow, 'The backup is damaged ($table: $why).');

  static List<T> _rows<T>(Map<String, Object?> data, String table, T Function(Map<String, Object?>) read) => [
        for (final r in data[table] as List)
          if (r is Map<String, Object?>) read(r) else throw _bad(table, 'a row is not an object'),
      ];

  static int? _int(Map<String, Object?> r, String key, String table, {bool nullable = false}) {
    final v = r[key];
    if (v is int) return v;
    if (v == null && nullable) return null;
    throw _bad(table, '"$key" must be a whole number');
  }

  static String? _str(Map<String, Object?> r, String key, String table, {bool nullable = false}) {
    final v = r[key];
    if (v is String && (nullable || v.trim().isNotEmpty)) return v;
    if (v == null && nullable) return null;
    throw _bad(table, '"$key" must be text');
  }

  static bool _flag(Map<String, Object?> r, String key, String table) {
    final v = r[key] ?? 0;
    if (v == 0 || v == 1) return v == 1;
    throw _bad(table, '"$key" must be 0 or 1');
  }

  static T? _enum<T extends Enum>(List<T> values, Map<String, Object?> r, String key, String table,
      {bool nullable = false}) {
    final v = r[key];
    if (v == null && nullable) return null;
    for (final x in values) {
      if (x.name == v) return x;
    }
    throw _bad(table, '"$key" has an unknown value');
  }

  static void _unique(Iterable<Object> keys, String table, {String what = 'id'}) {
    final seen = <Object>{};
    for (final k in keys) {
      if (!seen.add(k)) throw _bad(table, 'two rows share one $what');
    }
  }
}
