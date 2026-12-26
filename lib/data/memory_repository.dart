import '../models/backup.dart';
import '../models/categories.dart';
import '../models/entry.dart';
import '../models/goals.dart';
import '../models/reconcile/mail_link.dart';
import 'repository.dart';

/// In-memory implementation for tests and previews. Same behaviour as SQLite.
class MemoryRepository implements BudgetRepository {
  final List<Entry> _entries = [];
  final List<Person> _people = [];
  final Map<int, Map<String, int>> _budgets = {}; // month → category → limit
  final List<BudgetCategory> _categories = [];
  int _nextCategory = 1;
  final Set<int> _noSpend = {};
  final Map<String, int> _settings = {};
  int _nextEntry = 1, _nextPerson = 1;
  final List<Goal> _goals = [];
  int _nextGoal = 1;

  @override
  Future<List<Entry>> entriesBetween(int fromDay, int toDay) async =>
      _entries.where((e) => e.day >= fromDay && e.day <= toDay).toList()
        ..sort((a, b) => b.day != a.day ? b.day.compareTo(a.day) : b.id!.compareTo(a.id!));

  @override
  Future<List<Entry>> entriesOfKinds(Set<EntryKind> kinds) async =>
      _entries.where((e) => kinds.contains(e.kind)).toList()..sort((a, b) => a.day.compareTo(b.day));

  @override
  Future<void> saveEntries(List<Entry> entries, {List<Person> newPeople = const [], List<int> replaceBatches = const []}) async {
    if (entries.any((e) => e.amountPaise <= 0)) throw ArgumentError('amount must be > 0');
    _entries.removeWhere((e) => e.batchId != null && replaceBatches.contains(e.batchId));
    final ids = <int>[];
    for (final p in newPeople) {
      final id = _nextPerson++;
      _people.add(Person(id: id, name: p.name, phone: p.phone));
      ids.add(id);
    }
    for (final e in entries) {
      final pid = e.personId;
      _entries.add(e.copyWith(id: _nextEntry++, personId: pid != null && pid < 0 ? ids[-pid - 1] : pid));
    }
  }

  @override
  Future<void> deleteEntry(int id) async => _entries.removeWhere((e) => e.id == id);

  @override
  Future<void> updateEntries(
      {List<Entry> update = const [],
      List<Entry> insert = const [],
      List<int> delete = const [],
      List<Person> newPeople = const [],
      List<UsedMail> usedMails = const []}) async {
    if ([...update, ...insert].any((e) => e.amountPaise <= 0)) throw ArgumentError('amount must be > 0');
    final missing = update.where((u) => !_entries.any((e) => e.id == u.id));
    if (missing.isNotEmpty) throw StateError('entry ${missing.first.id} not found');
    final ids = <int>[];
    for (final p in newPeople) {
      final id = _nextPerson++;
      _people.add(Person(id: id, name: p.name, phone: p.phone));
      ids.add(id);
    }
    Entry resolve(Entry e) {
      final pid = e.personId;
      return pid != null && pid < 0 ? e.copyWith(personId: ids[-pid - 1]) : e;
    }

    _entries.removeWhere((e) => delete.contains(e.id));
    for (final u in update) {
      final i = _entries.indexWhere((e) => e.id == u.id);
      if (i >= 0) _entries[i] = resolve(u);
    }
    for (final e in insert) {
      _entries.add(resolve(e).copyWith(id: _nextEntry++));
    }
    await addUsedMails(usedMails);
  }

  @override
  Future<int> deleteBatch(int batchId) async {
    final before = _entries.length;
    _entries.removeWhere((e) => e.batchId == batchId);
    return before - _entries.length;
  }

  @override
  Future<List<Person>> people() async =>
      [..._people]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));

  @override
  Future<Person> addPerson(Person person) async {
    final p = Person(id: _nextPerson++, name: person.name, phone: person.phone);
    _people.add(p);
    return p;
  }

  @override
  Future<void> updatePerson(Person person) async {
    final i = _people.indexWhere((p) => p.id == person.id);
    if (person.id == null || i < 0) throw StateError('No person with id ${person.id}');
    _people[i] = person;
  }

  @override
  Future<List<BudgetCategory>> categories() async =>
      [..._categories]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));

  bool _taken(String name, MasterType type, {int? exceptId}) => _categories
      .any((c) => c.id != exceptId && c.type == type && c.name.toLowerCase() == name.toLowerCase());

  static EntryKind _entryKindOf(MasterType t) => switch (t) {
        MasterType.expense => EntryKind.expense,
        MasterType.income => EntryKind.income,
        MasterType.investment => EntryKind.investment,
      };

  @override
  Future<BudgetCategory> addCategory(String name, Need kind,
      {MasterType type = MasterType.expense, Liquidity? liquidity, MeasureUnit unit = MeasureUnit.rupees}) async {
    if (_taken(name, type)) throw DuplicateCategoryError(name, type);
    final c = BudgetCategory(id: _nextCategory++, type: type, name: name, kind: kind, liquidity: liquidity, unit: unit);
    _categories.add(c);
    return c;
  }

  @override
  Future<void> updateCategory(BudgetCategory c) async {
    final i = _categories.indexWhere((x) => x.id == c.id);
    if (i < 0) throw StateError('No category with id ${c.id}');
    final type = _categories[i].type; // fixed at creation
    if (_taken(c.name, type, exceptId: c.id)) throw DuplicateCategoryError(c.name, type);
    final oldName = _categories[i].name;
    _categories[i] = BudgetCategory(
        id: c.id, type: type, name: c.name, kind: c.kind, liquidity: c.liquidity,
        unit: c.unit, archived: c.archived, isObligation: c.isObligation);
    if (oldName != c.name && type == MasterType.investment) {
      for (var j = 0; j < _goals.length; j++) {
        final g = _goals[j];
        _goals[j] = g.copyWith(targets: [
          for (final t in g.targets) t.category == oldName ? GoalTarget(category: c.name, amount: t.amount) : t,
        ]);
      }
    }
    if (oldName != c.name) {
      for (var j = 0; j < _entries.length; j++) {
        final e = _entries[j];
        if (e.kind == _entryKindOf(type) && e.category == oldName) {
          _entries[j] = e.copyWith(category: c.name);
        }
      }
      if (type == MasterType.expense) {
        for (final m in _budgets.values) {
          final v = m.remove(oldName);
          if (v != null) m[c.name] = v;
        }
      }
    }
  }

  @override
  Future<Map<String, int>> budgets(int monthKey) async => Map.of(_budgets[monthKey] ?? const {});

  @override
  Future<Map<int, Map<String, int>>> budgetsBetween(int fromMonth, int toMonth) async => {
        for (final e in _budgets.entries)
          if (e.key >= fromMonth && e.key <= toMonth && e.value.isNotEmpty) e.key: Map.of(e.value),
      };

  @override
  Future<void> setBudget(int monthKey, String category, int limitPaise) async {
    final m = _budgets.putIfAbsent(monthKey, () => {});
    limitPaise <= 0 ? m.remove(category) : m[category] = limitPaise;
  }

  @override
  Future<int?> latestBudgetMonthBefore(int monthKey) async {
    final months = _budgets.entries.where((e) => e.key < monthKey && e.value.isNotEmpty).map((e) => e.key);
    return months.isEmpty ? null : months.reduce((a, b) => a > b ? a : b);
  }

  @override
  Future<int> copyBudgets(int fromMonth, int toMonth) async {
    final src = _budgets[fromMonth] ?? const {};
    final dst = _budgets.putIfAbsent(toMonth, () => {});
    var n = 0;
    src.forEach((c, v) {
      if (!dst.containsKey(c)) {
        dst[c] = v;
        n++;
      }
    });
    return n;
  }

  @override
  Future<Set<int>> noSpendDays(int fromDay, int toDay) async =>
      _noSpend.where((d) => d >= fromDay && d <= toDay).toSet();

  @override
  Future<void> setNoSpend(int day, bool value) async => value ? _noSpend.add(day) : _noSpend.remove(day);

  @override
  Future<int> getInt(String key, {int fallback = 0}) async => _settings[key] ?? fallback;

  @override
  Future<void> setInt(String key, int value) async => _settings[key] = value;

  // ---- Reconcile (Gmail) ----
  final _usedMails = <String, DateTime>{};
  final _mailLists = <MailList, Set<String>>{};

  @override
  Future<Set<String>> usedMailIds(Iterable<String> messageIds) async => messageIds.where(_usedMails.containsKey).toSet();

  @override
  Future<void> addUsedMails(List<UsedMail> mails) async {
    for (final m in mails) {
      _usedMails.putIfAbsent(m.messageId, () => m.mailAt);
    }
  }

  @override
  Future<void> deleteUsedMailsBefore(DateTime floor) async => _usedMails.removeWhere((_, at) => at.isBefore(floor));

  @override
  Future<List<String>> mailList(MailList list) async => (_mailLists[list] ?? const <String>{}).toList()..sort();

  @override
  Future<void> setMailList(MailList list, List<String> values) async =>
      _mailLists[list] = {for (final v in values) v.trim().toLowerCase()}..remove('');

  // ---- backup ----

  // ---- goals ----

  @override
  Future<List<Goal>> goals() async =>
      [..._goals]..sort((a, b) => a.targetDay != b.targetDay ? a.targetDay.compareTo(b.targetDay) : a.id!.compareTo(b.id!));

  @override
  Future<Goal> saveGoal(Goal goal) async {
    _checkGoal(goal);
    final id = goal.id;
    if (id == null) {
      final g = goal.copyWith(id: _nextGoal++, targets: [...goal.targets]);
      _goals.add(g);
      return g;
    }
    final i = _goals.indexWhere((g) => g.id == id);
    if (i < 0) throw StateError('No goal with id $id');
    return _goals[i] = goal.copyWith(targets: [...goal.targets]);
  }

  /// The same rules the SQLite tables enforce (CHECK and UNIQUE), so both stores agree.
  static void _checkGoal(Goal g) {
    if (g.targetDay <= g.startDay) throw ArgumentError('Goal target date must be after its start date');
    final seen = <String>{};
    for (final t in g.targets) {
      if (t.amount <= 0) throw ArgumentError('Goal target amount must be positive');
      if (!seen.add(t.category.toLowerCase())) throw ArgumentError('Goal target categories must be unique');
    }
  }

  @override
  Future<void> deleteGoal(int id) async {
    _goals.removeWhere((g) => g.id == id);
    for (var j = 0; j < _entries.length; j++) {
      if (_entries[j].goalId == id) _entries[j] = _entries[j].copyWith(clearGoal: true);
    }
  }

  /// Same schema version the SQLite store writes, so backups move between them.
  static const schemaVersion = dataSchemaVersion;

  @override
  Future<BackupSnapshot> exportAll() async => BackupSnapshot(
        schema: schemaVersion,
        exportedAt: DateTime.now(),
        people: [..._people]..sort((a, b) => a.id!.compareTo(b.id!)),
        categories: [..._categories]..sort((a, b) => a.id!.compareTo(b.id!)),
        entries: [..._entries]..sort((a, b) => a.id!.compareTo(b.id!)),
        budgets: {
          for (final m in _budgets.entries)
            if (m.value.isNotEmpty) m.key: Map.of(m.value),
        },
        noSpend: {..._noSpend},
        settings: Map.of(_settings)..removeWhere((k, _) => MailSettings.deviceState.contains(k)), // device state, not data
        goals: [..._goals]..sort((a, b) => a.id!.compareTo(b.id!)),
      );

  @override
  Future<void> importAll(BackupSnapshot s) async {
    // Check everything SQLite's constraints would, before touching anything.
    final personIds = {for (final p in s.people) p.id};
    if (s.people.any((p) => p.id == null) || personIds.length != s.people.length) {
      throw ArgumentError('people need unique ids');
    }
    if (s.categories.any((c) => c.id == null) || {for (final c in s.categories) c.id}.length != s.categories.length) {
      throw ArgumentError('categories need unique ids');
    }
    final names = <String>{};
    for (final c in s.categories) {
      if (!names.add('${c.type.name}/${c.name.toLowerCase()}')) throw DuplicateCategoryError(c.name, c.type);
    }
    if (s.entries.any((e) => e.id == null) || {for (final e in s.entries) e.id}.length != s.entries.length) {
      throw ArgumentError('entries need unique ids');
    }
    for (final e in s.entries) {
      if (e.amountPaise <= 0) throw ArgumentError('amount must be > 0');
      if (e.personId != null && !personIds.contains(e.personId)) throw ArgumentError('unknown person ${e.personId}');
    }
    if (s.budgets.values.any((m) => m.values.any((v) => v <= 0))) throw ArgumentError('limit must be > 0');
    final goalIds = {for (final g in s.goals) g.id};
    if (s.goals.any((g) => g.id == null) || goalIds.length != s.goals.length) throw ArgumentError('goals need unique ids');
    if (s.entries.any((e) => e.goalId != null && !goalIds.contains(e.goalId))) throw ArgumentError('unknown goal');

    _people
      ..clear()
      ..addAll(s.people);
    _categories
      ..clear()
      ..addAll(s.categories);
    _entries
      ..clear()
      ..addAll(s.entries);
    _budgets
      ..clear()
      ..addAll({for (final m in s.budgets.entries) m.key: Map.of(m.value)});
    _noSpend
      ..clear()
      ..addAll(s.noSpend);
    _goals
      ..clear()
      ..addAll(s.goals);
    _settings
      ..clear()
      ..addAll(s.settings)
      ..removeWhere((k, _) => MailSettings.deviceState.contains(k));
    // Same as SQLite: used-mail ids are cleared and Gmail is never searched before now.
    _usedMails.clear();
    _settings[MailRetention.floorKey] = DateTime.now().millisecondsSinceEpoch;
    int next(Iterable<int?> ids) => ids.fold(0, (a, b) => b! > a ? b : a) + 1;
    _nextPerson = next(s.people.map((p) => p.id));
    _nextCategory = next(s.categories.map((c) => c.id));
    _nextEntry = next(s.entries.map((e) => e.id));
    _nextGoal = next(s.goals.map((g) => g.id));
  }
}
