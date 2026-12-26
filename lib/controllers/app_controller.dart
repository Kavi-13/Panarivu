import 'package:flutter/foundation.dart';

import '../core/format.dart';
import '../data/repository.dart';
import '../models/settlement.dart';
import '../models/notes.dart';
import '../models/bulk_split.dart';
import '../models/categories.dart';
import '../models/entry.dart';
import '../models/goals.dart';
import '../models/usual.dart';
import '../models/insights.dart';
import '../models/investment_summary.dart';
import '../models/dues.dart';
import '../models/ledger.dart';
import '../models/mindset/mindset_insights.dart';
import '../models/mindset/score.dart';
import '../models/month_money.dart';
import '../models/month_summary.dart';
import '../models/split.dart';
import '../models/upi.dart';
import 'quick_entry_controller.dart' show PersonRef;

/// App appearance: follow the phone, or force light / dark.
enum ThemePref { system, light, dark }

extension ThemePrefX on ThemePref {
  String get label => const ['System', 'Light', 'Dark'][index];
}

/// Owns the month being viewed and everything derived from storage.
/// Views read the getters and call the methods; they never touch the repository.
class AppController extends ChangeNotifier {
  final BudgetRepository repo;
  final DateTime Function() clock;

  AppController(this.repo, {DateTime Function()? clock}) : clock = clock ?? DateTime.now {
    month = monthStart(this.clock());
  }

  late DateTime month;
  bool loading = true;

  /// True once the first load finished. Later month switches keep showing the
  /// previous data until the new month arrives (screens stay mounted).
  bool hasData = false;

  List<Entry> _trendEntries = [];
  List<Entry> _ledgerEntries = [];
  List<Entry> _investments = [];
  List<Person> people = [];
  /// The viewed month's limits (category → paise). Each month has its own.
  Map<String, int> budgets = {};

  /// All master records (expense categories, income sources, investment types), archived included.
  List<BudgetCategory> masters = [];

  /// Expense categories only, archived included.
  List<BudgetCategory> get categories => mastersOf(MasterType.expense);

  /// Latest earlier month that has budgets (to offer "Copy from …"), or null.
  DateTime? previousBudgetMonth;
  Set<int> _noSpend = {};
  Map<int, Map<String, int>> _budgetHistory = {};
  int investGoal = 0;

  /// Spec M2: show a limit derived from income when no budgets are set (Settings).
  bool autoLimitOn = true;

  /// Day of the month the salary arrives (1–31). Drives pay-yourself-first (A9).
  int payday = SettingKeys.paydayDefault;

  /// Appearance chosen in Settings. Light by default, whatever the phone uses.
  ThemePref themePref = ThemePref.light;

  /// Last shown level of each hysteresis-banded mindset metric (current month only).
  Map<MindsetMetric, InsightLevel> _shownLevels = {};

  /// Calendar months of entries kept in memory: 13 for the mindset history
  /// (12 finished months + the viewed one) and one more for last month-end's score.
  static const historyMonths = 14;

  // ---- derived, rebuilt after every load ----
  late MonthSummary summary;
  late List<MonthTotal> trend; // 6 months ending at [month]
  late Ledger ledger;
  late InvestmentSummary investment;

  /// Savings goals (nearest target date first) and their progress, same order.
  List<Goal> goals = [];

  /// Spec Part 4c C1/C2: the viewed month against your usual (like for like).
  MonthCompare? compare;
  final Map<int, PeriodCompare> _periods = {};
  List<GoalProgress> goalProgress = [];

  /// The Insights feed: mindset metrics merged with the plain rules, risks first, at most 5.
  late List<Insight> insights;

  /// All 14 money-mindset metrics (A1–A14) as of the viewed month: today for the
  /// current month, the month's last day for a past one. `mindset.score` is the
  /// Wealth Mindset Score card; every result has `available`, `level`, `title`,
  /// `body` and `why`.
  late MindsetReport mindset;

  DateTime get today => dateOnly(clock());
  bool get canGoForward => month.isBefore(monthStart(today));

  Future<void> load() async {
    final m = month;
    final firstMonth = addMonths(m, -(historyMonths - 1));
    final first = dayKey(firstMonth);
    final last = dayKey(DateTime(m.year, m.month, daysInMonth(m)));
    final results = await Future.wait([
      repo.entriesBetween(first, last),
      repo.entriesOfKinds({EntryKind.lent, EntryKind.repayment, EntryKind.borrowed, EntryKind.paidBack}),
      repo.entriesOfKinds({EntryKind.investment}),
      repo.people(),
      repo.budgetsBetween(monthKey(firstMonth), monthKey(m)),
      repo.noSpendDays(first, last),
      repo.getInt(SettingKeys.investGoal),
      repo.categories(),
      repo.latestBudgetMonthBefore(monthKey(m)),
      repo.getInt(SettingKeys.payday, fallback: SettingKeys.paydayDefault),
      Future.wait([for (final b in MindsetReport.banded) repo.getInt(SettingKeys.mindsetLevel(b.id))]),
      repo.getInt(SettingKeys.autoLimit, fallback: 1),
      repo.goals(),
    ]);
    if (m != month) return; // user moved on while loading
    _trendEntries = results[0] as List<Entry>;
    _ledgerEntries = results[1] as List<Entry>;
    _investments = results[2] as List<Entry>;
    people = results[3] as List<Person>;
    _budgetHistory = results[4] as Map<int, Map<String, int>>;
    budgets = Map.of(_budgetHistory[monthKey(m)] ?? const {});
    _noSpend = results[5] as Set<int>;
    investGoal = results[6] as int;
    masters = results[7] as List<BudgetCategory>;
    final prev = results[8] as int?;
    previousBudgetMonth = prev == null ? null : fromMonthKey(prev);
    payday = results[9] as int;
    final stored = results[10] as List<int>;
    autoLimitOn = results[11] as int == 1;
    goals = results[12] as List<Goal>;
    _shownLevels = {
      for (final (i, b) in MindsetReport.banded.indexed)
        if (stored[i] > 0 && stored[i] <= InsightLevel.values.length) b: InsightLevel.values[stored[i] - 1],
    };
    _derive();
    loading = false;
    hasData = true;
    notifyListeners();
    await _rememberShownLevels();
  }

  /// Saves the levels of banded metrics that changed, so the next load keeps them
  /// steady near a band edge. Only the current month takes part in hysteresis.
  Future<void> _rememberShownLevels() async {
    if (!summary.isCurrentMonth) return;
    for (final e in mindset.bandedLevels.entries) {
      final stored = _shownLevels[e.key];
      if (stored == e.value) continue;
      await repo.setInt(SettingKeys.mindsetLevel(e.key.id), e.value == null ? 0 : e.value!.index + 1);
      final v = e.value;
      v == null ? _shownLevels.remove(e.key) : _shownLevels[e.key] = v;
    }
  }

  void _derive() {
    _recent = null;
    final from = dayKey(month);
    final monthEntries = _trendEntries.where((e) => e.day >= from).toList();
    final kinds = {for (final c in categories) c.name: c.kind};
    trend = MonthTotal.lastMonths(_trendEntries, month, 6);
    final base = MonthSummary(
      month: month,
      today: today,
      entries: monthEntries,
      budgets: budgets,
      categoryKinds: kinds,
      noSpendDays: _noSpend,
    );
    // Spec M1/M2: plan on expected income; derive a limit only when no budgets are set.
    final expected = MonthMoney.expectedIncome(base.income, [for (final t in trend.take(trend.length - 1)) t.income]);
    // Current month only: a past month keeps what it had (no auto limit was set then).
    final auto = autoLimitOn && base.budgetTotal == 0 && base.isCurrentMonth
        ? MonthMoney.autoLimit(expectedIncome: expected, investGoal: investGoal, investedThisMonth: base.invested)
        : 0;
    summary = MonthSummary(
      month: month,
      today: today,
      entries: monthEntries,
      budgets: budgets,
      categoryKinds: kinds,
      noSpendDays: _noSpend,
      autoLimit: auto,
      expectedIncome: expected,
    );
    ledger = Ledger.from(people, _ledgerEntries);
    investment = InvestmentSummary(
      investments: _investments,
      currentMonth: month,
      monthlyGoal: investGoal,
    );
    final legacy = InsightEngine.build(
      month: summary,
      ledger: ledger,
      investGoal: investGoal,
      investedThisMonth: investment.thisMonth,
      investStreak: investment.streak,
    );
    final asOf = summary.isCurrentMonth ? today : DateTime(month.year, month.month, daysInMonth(month));
    final lastMonthEnd = DateTime(month.year, month.month, 0);
    final previous = MindsetReport.compute(_history(lastMonthEnd));
    mindset = MindsetReport.compute(
      _history(asOf),
      previousLevels: summary.isCurrentMonth ? _shownLevels : const {},
      previousScore: previous.score.score,
    );
    insights = MindsetInsights.feed(report: mindset, legacy: legacy);
    compare = MonthCompare.of(_trendEntries, month, cutDay: _cutDay);
    _periods.clear();
    // Goals are measured against today, whichever month is being viewed.
    goalProgress = [for (final g in goals) GoalProgress.of(g, _investments, unitOf, today)];
  }

  /// Mindset inputs as of [asOf] (13 calendar months ending at its month).
  MindsetHistory _history(DateTime asOf) {
    final k = dayKey(asOf);
    final ledgerAsOf = k >= dayKey(today) ? ledger : Ledger.from(people, [..._ledgerEntries.where((e) => e.day <= k)]);
    return MindsetHistory(
      asOf: asOf,
      entries: _trendEntries,
      noSpendDays: _noSpend,
      budgets: _budgetHistory,
      categories: masters,
      investments: _investments,
      ledger: ledgerAsOf,
      investGoal: investGoal,
      payday: payday,
      monthCount: historyMonths - 1,
    );
  }

  Future<void> changeMonth(int delta) => _goTo(addMonths(month, delta));

  /// Switches to the month containing [day] (if not already viewed) and loads it,
  /// so [entriesOn] / [isNoSpend] cover that day. Used before opening quick entry.
  Future<void> showMonthOf(DateTime day) => _goTo(monthStart(day));

  Future<void> _goTo(DateTime next) async {
    if (next == month || next.isAfter(monthStart(today))) return;
    month = next;
    loading = true;
    notifyListeners();
    await load();
  }

  /// Entries saved on one calendar day (for the quick-entry sheet).
  /// Only days in the viewed month are loaded: call [showMonthOf] first.
  List<Entry> entriesOn(DateTime day) {
    final k = dayKey(day);
    return _trendEntries.where((e) => e.day == k).toList();
  }

  /// True when [day] has a manual (non-bulk) entry or is marked "Nothing spent" —
  /// the Home calendar's rule. Only days inside the loaded 14 months are known.
  bool isDayLogged(DateTime day) {
    final k = dayKey(day);
    return _noSpend.contains(k) || _trendEntries.any((e) => e.day == k && !e.isBulk);
  }

  bool isNoSpend(DateTime day) => _noSpend.contains(dayKey(day));

  Person? personById(int? id) => id == null ? null : people.where((p) => p.id == id).firstOrNull;

  // ---- people ----
  Person? _sameName(String name, {int? except}) =>
      people.where((p) => p.id != except && p.name.trim().toLowerCase() == name.trim().toLowerCase()).firstOrNull;

  static String? _phoneOrNull(String? phone) => phone == null || phone.trim().isEmpty ? null : phone.trim();

  /// Adds a person from the People tab. The name must be new (any case).
  Future<Person> addPerson(String name, {String? phone}) async {
    final n = name.trim();
    if (n.isEmpty) throw ArgumentError('Enter a name');
    if (_sameName(n) != null) throw ArgumentError('$n is already in People');
    final p = await repo.addPerson(Person(name: n, phone: _phoneOrNull(phone)));
    await load();
    return p;
  }

  /// Renames a person or changes their phone (WhatsApp) number.
  Future<void> updatePerson(int id, {required String name, String? phone}) async {
    final n = name.trim();
    if (n.isEmpty) throw ArgumentError('Enter a name');
    if (_sameName(n, except: id) != null) throw ArgumentError('$n is already in People');
    await repo.updatePerson(Person(id: id, name: n, phone: _phoneOrNull(phone)));
    await load();
  }

  /// A contact picked from the phone, as a person for an entry.
  /// Same WhatsApp number → that person. Same name → that person only when the numbers
  /// agree or one side has none (their missing number is filled in). Same name with a
  /// different number is someone else: a new person, told apart by the number's end.
  Future<PersonRef> personFromContact(String name, String? phone) async {
    final n = name.trim();
    final ph = _phoneOrNull(phone);
    final wa = whatsappNumber(ph);
    final byNumber = wa == null ? null : people.where((p) => whatsappNumber(p.phone) == wa).firstOrNull;
    if (byNumber != null) return PersonRef(id: byNumber.id, name: byNumber.name, phone: byNumber.phone);
    final byName = _sameName(n);
    if (byName == null) return PersonRef(name: n, phone: ph);
    final theirs = _phoneOrNull(byName.phone);
    if (theirs == null && ph != null) {
      await updatePerson(byName.id!, name: byName.name, phone: ph);
      return PersonRef(id: byName.id, name: byName.name, phone: ph);
    }
    if (theirs == null || ph == null) return PersonRef(id: byName.id, name: byName.name, phone: theirs);
    final digits = ph.replaceAll(RegExp(r'\D'), '');
    final tag = digits.length > 4 ? digits.substring(digits.length - 4) : digits;
    return PersonRef(name: '$n ($tag)', phone: ph);
  }

  /// Lent / repaid / borrowed / paid back entries with this person, newest first.
  List<Entry> entriesOfPerson(int id) => [..._ledgerEntries.where((e) => e.personId == id)]
    ..sort((a, b) => a.day != b.day ? b.day.compareTo(a.day) : (b.id ?? 0).compareTo(a.id ?? 0));

  /// The lines behind what [id] owes you now (for the WhatsApp reminder).
  DueStatement dueStatementOf(int id) => DueStatement.of(personById(id) ?? Person(id: id, name: 'Friend'), _ledgerEntries);

  /// Whole days since [b]'s current receivable started (0 = today), or null.
  int? daysOwing(PersonBalance b) => b.openSinceDay == null ? null : dayKey(today) - b.openSinceDay!;

  /// People who owe you, largest first.
  List<PersonBalance> get owingYou => [...ledger.balances.where((b) => b.owesYou > 0)]..sort((a, b) => b.owesYou.compareTo(a.owesYou));

  /// The person who has owed you the longest, or null.
  PersonBalance? get oldestOwing => ledger.balances
      .where((b) => b.owesYou > 0 && b.openSinceDay != null)
      .fold<PersonBalance?>(null, (best, b) => best == null || b.openSinceDay! < best.openSinceDay! ? b : best);

  /// "Got paid" / "I paid" on a person (see [Settlement.entries]).
  Future<void> settle({
    required int personId,
    required bool theyPay,
    required int amountPaise,
    required DateTime on,
    String note = '',
    ExtraIs? extraIs,
    DateTime? earlierOn,
    String earlierNote = '',
  }) {
    final b = ledger.of(personId);
    final open = (theyPay ? b?.owesYou : b?.youOwe) ?? 0;
    final entries = Settlement.entries(
      theyPay: theyPay,
      personId: personId,
      amountPaise: amountPaise,
      openPaise: open,
      day: dayKey(on),
      note: note,
      extraIs: extraIs,
      earlierDay: earlierOn == null ? null : dayKey(earlierOn),
      earlierNote: earlierNote,
    );
    return saveEntries(entries, const []);
  }

  Future<void> saveEntries(List<Entry> entries, List<Person> newPeople) async {
    await repo.saveEntries(entries, newPeople: newPeople);
    if (entries.isNotEmpty) await repo.setNoSpend(entries.first.day, false);
    await load();
  }

  /// Bulk splits saved in the viewed month.
  List<Batch> get batchesInMonth => Batch.from(summary.entries);

  int _lastBatchId = 0;

  /// A fresh id for a bulk split: the clock in µs, but always above every batch
  /// loaded or issued so far, so a repeated/backward clock can't merge two batches.
  int newBatchId() {
    var id = clock().microsecondsSinceEpoch;
    for (final e in _trendEntries) {
      final b = e.batchId;
      if (b != null && b >= id) id = b + 1;
    }
    if (id <= _lastBatchId) id = _lastBatchId + 1;
    return _lastBatchId = id;
  }

  /// Saves a bulk split, first removing [replace] batches (so a salary isn't counted twice).
  Future<void> saveBulk(List<Entry> entries, {Iterable<int> replace = const []}) async {
    await repo.saveEntries(entries, replaceBatches: replace.toList()); // one transaction
    await load();
  }

  Future<int> deleteBatch(int batchId) async {
    final n = await repo.deleteBatch(batchId);
    await load();
    return n;
  }

  Future<void> deleteEntry(int id) async {
    await repo.deleteEntry(id);
    await load();
  }

  // ---- Pay & log, splits ----

  /// The other entries of [e]'s split (the "owes you" shares), or empty.
  List<Entry> splitPartsOf(Entry e) => e.splitGroup == null
      ? const []
      : _trendEntries.where((x) => x.splitGroup == e.splitGroup && x.id != e.id && x.kind == EntryKind.lent).toList();

  /// Payments still waiting for "did it go through?" (expenses only; their shares follow).
  List<Entry> get pendingPayments =>
      _trendEntries.where((e) => e.pending && e.kind == EntryKind.expense).toList()..sort((a, b) => b.day.compareTo(a.day));

  /// People and shops paid before, newest first, with the category used last time.
  List<({UpiPayee payee, String? category, int lastPaise})>? _recent;
  List<({UpiPayee payee, String? category, int lastPaise})> get recentPayees => _recent ??= _findRecentPayees();
  List<({UpiPayee payee, String? category, int lastPaise})> _findRecentPayees() {
    final seen = <String>{};
    final out = <({UpiPayee payee, String? category, int lastPaise})>[];
    final sorted = [..._trendEntries]..sort((a, b) => b.day != a.day ? b.day.compareTo(a.day) : (b.id ?? 0).compareTo(a.id ?? 0));
    for (final e in sorted) {
      final v = e.vpa;
      if (v == null || e.kind != EntryKind.expense || !seen.add(v.toLowerCase())) continue;
      out.add((payee: UpiPayee.manual(v, e.payee ?? ''), category: e.category, lastPaise: originalTotalOf(e)));
    }
    return out;
  }

  /// Category used last time for this UPI ID (null when never paid).
  String? lastCategoryFor(String vpa) {
    for (final p in recentPayees) {
      if (p.payee.vpa.toLowerCase() == vpa.toLowerCase()) return p.category;
    }
    return null;
  }

  int _lastSplitGroup = 0;
  int newSplitGroup() {
    var id = clock().microsecondsSinceEpoch;
    for (final e in _trendEntries) {
      final g = e.splitGroup;
      if (g != null && g >= id) id = g + 1;
    }
    if (id <= _lastSplitGroup) id = _lastSplitGroup + 1;
    return _lastSplitGroup = id;
  }

  /// Saves a UPI payment: your share as an expense in [category], others' shares as
  /// "owes you". [others] may refer to [newPeople] by negative ids. One transaction.
  Future<void> savePayment({
    required UpiPayee payee,
    required int totalPaise,
    required String category,
    required DateTime day,
    String note = '',
    String? upiRef,
    bool pending = false,
    List<SplitShare> others = const [],
    List<Person> newPeople = const [],
  }) async {
    final otherSum = others.fold(0, (a, s) => a + s.amountPaise);
    final mine = totalPaise - otherSum;
    if (totalPaise <= 0 || others.any((s) => s.amountPaise <= 0) || (others.isNotEmpty ? mine <= 0 : mine != totalPaise)) {
      throw ArgumentError('Shares must be above zero and add up to the total');
    }
    final group = others.isEmpty ? null : newSplitGroup();
    final base = Entry(
      kind: EntryKind.expense,
      amountPaise: mine,
      day: dayKey(day),
      category: category,
      note: note.trim(),
      upiRef: upiRef,
      payee: payee.name,
      vpa: payee.vpa,
      pending: pending,
      splitGroup: group,
    );
    await saveEntries([base, ...Split.receivables(base, others, group ?? 0)], newPeople);
  }

  /// What was paid before any split: the expense plus its "owes you" shares.
  int originalTotalOf(Entry e) => Split.originalTotal(e, splitPartsOf(e));

  /// For an "owes you" share of a split: the expense it was split from.
  Entry? splitExpenseOf(Entry share) => share.splitGroup == null
      ? null
      : _trendEntries.where((x) => x.splitGroup == share.splitGroup && x.kind == EntryKind.expense).firstOrNull;

  /// How much this person owes you now (0 when nothing or unknown).
  int owesYouNow(int? personId) => personId == null ? 0 : ledger.of(personId)?.owesYou ?? 0;

  /// Entries by id (for a flow that remembers what it saved).
  List<Entry> entriesWithIds(Iterable<int> ids) {
    final s = ids.toSet();
    return _trendEntries.where((e) => s.contains(e.id)).toList();
  }

  /// Every entry saved for one payment (its expense and shares), by UPI ref.
  List<Entry> entriesWithRef(String ref) => _trendEntries.where((e) => e.upiRef == ref).toList();

  /// "Yes, it was paid": clears the pending flag on [items] (a payment and its
  /// shares) and stores the bank's reference when the UPI app sent one.
  Future<void> markPaid(List<Entry> items, {String? bankRef}) async {
    if (items.isEmpty) return;
    await repo.updateEntries(update: [for (final x in items) x.copyWith(pending: false, upiRef: bankRef)]);
    await load();
  }

  /// Removes [items] in one go ("No, it failed", or undo right after paying).
  Future<void> removeEntries(List<Entry> items) async {
    if (items.isEmpty) return;
    await repo.updateEntries(delete: [for (final x in items) x.id!]);
    await load();
  }

  /// The payment [e] belongs to: itself plus its split shares.
  List<Entry> paymentOf(Entry e) => [e, ...splitPartsOf(e)];

  /// Splits (or re-splits) a saved expense: it becomes [minePaise], and each of
  /// [others] owes you their share. Existing shares of this split are replaced.
  Future<void> splitExpense(Entry e, int minePaise, List<SplitShare> others, {List<Person> newPeople = const []}) async {
    final total = Split.originalTotal(e, splitPartsOf(e));
    final err = Split.check(total, minePaise, [for (final s in others) s.amountPaise]);
    if (err != null) throw ArgumentError(err);
    if (minePaise == 0) throw ArgumentError('Keep a share for yourself, or delete the expense');
    final group = e.splitGroup ?? newSplitGroup();
    final updated = e.copyWith(amountPaise: minePaise, splitGroup: group);
    await repo.updateEntries(
      update: [updated],
      delete: [for (final x in splitPartsOf(e)) x.id!],
      insert: Split.receivables(updated, others, group),
      newPeople: newPeople,
    );
    await load();
  }

  /// Undoes a split: the expense goes back to the full amount and its shares are removed.
  Future<void> removeSplit(Entry e) async {
    final parts = splitPartsOf(e);
    await repo.updateEntries(
      update: [e.copyWith(amountPaise: Split.originalTotal(e, parts), clearSplit: true)],
      delete: [for (final x in parts) x.id!],
    );
    await load();
  }

  /// Deletes an expense together with the "owes you" shares split from it.
  Future<void> deleteExpenseWithSplit(Entry e) async {
    await repo.updateEntries(delete: [e.id!, for (final x in splitPartsOf(e)) x.id!]);
    await load();
  }

  Future<void> setNoSpend(DateTime day, bool value) async {
    await repo.setNoSpend(dayKey(day), value);
    await load();
  }

  // ---- master data (user-created, like Frappe link targets) ----

  /// Entries loaded for the last 14 months (for "recently used" ordering in link fields).
  List<Entry> get loadedEntries => _trendEntries;

  /// Notes used before with [category] (or [personId]), most used first: one tap
  /// for "Breakfast" under Food & groceries, "Amma's Jio" under Mobile recharge.
  List<String> noteSuggestionsFor({String? category, int? personId, int limit = 5}) {
    final seen = <int>{};
    final all = [
      for (final e in [..._trendEntries, ..._ledgerEntries])
        if (e.id == null || seen.add(e.id!)) e,
    ];
    return noteSuggestions(all, category: category, personId: personId, limit: limit);
  }

  List<BudgetCategory> mastersOf(MasterType t) => masters.where((c) => c.type == t).toList();
  List<BudgetCategory> activeMastersOf(MasterType t) => masters.where((c) => c.type == t && !c.archived).toList();
  List<String> activeMasterNames(MasterType t) => [for (final c in activeMastersOf(t)) c.name];
  BudgetCategory? masterNamed(MasterType t, String name) =>
      masters.where((c) => c.type == t && c.name.toLowerCase() == name.toLowerCase()).firstOrNull;

  List<BudgetCategory> get activeCategories => activeMastersOf(MasterType.expense);
  List<String> get activeCategoryNames => activeMasterNames(MasterType.expense);
  BudgetCategory? categoryNamed(String name) => masterNamed(MasterType.expense, name);

  /// Creates a master record (default: an expense category). Throws [ArgumentError] for an
  /// empty/too-long name and [DuplicateCategoryError] when the name is taken in that type.
  /// Investment types without a [liquidity] get the suggestion default.
  /// Investment types without a [unit] get the suggestion default (grams for gold and silver).
  Future<BudgetCategory> addCategory(String name, Need kind,
      {MasterType type = MasterType.expense, Liquidity? liquidity, MeasureUnit? unit}) async {
    final clean = Categories.cleanName(name);
    if (clean == null) throw ArgumentError('Name must be 1–${Categories.maxNameLength} characters');
    final inv = type == MasterType.investment;
    final c = await repo.addCategory(clean, kind,
        type: type,
        liquidity: inv ? (liquidity ?? Categories.liquidityOf(clean)) : null,
        unit: inv ? (unit ?? Categories.unitOf(clean)) : MeasureUnit.rupees);
    await load();
    return c;
  }

  /// Returns the record named [name] of type [t], creating it if missing (used where a
  /// default like "Salary" is offered before the user has created it).
  Future<BudgetCategory> ensureMaster(MasterType t, String name) async =>
      masterNamed(t, name) ?? await addCategory(name, Need.want, type: t);

  /// Rename, re-tag or archive/unarchive any master record. A rename carries past
  /// entries (and, for expense categories, budgets) along.
  /// Throws [ArgumentError] (message for the user) for a bad name, or for a unit change on
  /// an investment type that goals or weighed investments already depend on: their stored
  /// numbers would change meaning (8 g would read as ₹80).
  Future<void> updateCategory(BudgetCategory c) async {
    final clean = Categories.cleanName(c.name);
    if (clean == null) throw ArgumentError('Name must be 1–${Categories.maxNameLength} characters');
    final old = masters.where((m) => m.id == c.id).firstOrNull;
    if (old != null && old.type == MasterType.investment && old.unit != c.unit) {
      final name = old.name.toLowerCase();
      final inGoal = goals.any((g) => g.needs(old.name));
      final weighed = _investments.any((e) => e.quantityMg != null && e.category?.toLowerCase() == name);
      if (inGoal || weighed) {
        throw ArgumentError('${old.name} is ${inGoal ? 'used by a goal' : 'already counted in grams'}, '
            'so its unit can\'t change. Make a new investment type instead.');
      }
    }
    await repo.updateCategory(c.copyWith(name: clean));
    await load();
  }

  // ---- monthly budgets (always for the viewed [month]) ----

  Future<void> setBudget(String category, int limitPaise) async {
    await repo.setBudget(monthKey(month), category, limitPaise);
    await load();
  }

  /// Copies limits from [previousBudgetMonth] into the viewed month (existing ones kept).
  /// Returns how many limits were copied.
  Future<int> copyPreviousBudgets() async {
    final from = previousBudgetMonth;
    if (from == null) return 0;
    final n = await repo.copyBudgets(monthKey(from), monthKey(month));
    await load();
    return n;
  }

  Future<void> setInvestGoal(int paise) async {
    await repo.setInt(SettingKeys.investGoal, paise);
    await load();
  }

  /// Day of the month the salary arrives (clamped to 1–31).
  /// Reads saved preferences needed before the first frame (appearance), so the app
  /// never flashes the wrong theme. Call before runApp.
  /// Turns the income-based limit on or off (Settings; spec M2).
  Future<void> setAutoLimit(bool on) async {
    await repo.setInt(SettingKeys.autoLimit, on ? 1 : 0);
    autoLimitOn = on;
    _derive();
    notifyListeners();
  }

  Future<void> loadPrefs() async {
    final i = await repo.getInt(SettingKeys.themePref, fallback: ThemePref.light.index);
    themePref = ThemePref.values[i.clamp(0, ThemePref.values.length - 1)];
  }

  Future<void> setThemePref(ThemePref p) async {
    if (p == themePref) return;
    themePref = p;
    notifyListeners(); // apply immediately
    await repo.setInt(SettingKeys.themePref, p.index);
  }

  Future<void> setPayday(int day) async {
    await repo.setInt(SettingKeys.payday, day.clamp(1, 31));
    await load();
  }

  /// Marks an expense category as a fixed obligation (EMI, loan, rent) for FOIR (A10).
  Future<void> setCategoryObligation(BudgetCategory c, bool isObligation) =>
      updateCategory(c.copyWith(isObligation: isObligation));

  // ---- savings goals ----

  /// What an investment type is counted in (rupees for unknown names).
  MeasureUnit unitOf(String category) => masterNamed(MasterType.investment, category)?.unit ?? MeasureUnit.rupees;

  /// Goals pinned to the Home board, with their progress (nearest target date first, at most 3).
  List<GoalProgress> get homeGoals {
    final pinned = Goals.forHome(goals).map((g) => g.id).toSet();
    return [for (final p in goalProgress) if (pinned.contains(p.goal.id)) p];
  }

  GoalProgress? progressOf(int goalId) => goalProgress.where((p) => p.goal.id == goalId).firstOrNull;

  /// Goals an investment of [category] made on [day] can be kept for.
  List<Goal> goalsForInvestment(String category, DateTime day) => Goals.forInvestment(goals, category, dayKey(day),
      done: {for (final p in goalProgress) if (p.status == GoalStatus.done) p.goal.id!});

  /// Saves a new or changed goal. Returns null when saved, else the reason it was not.
  Future<String?> saveGoal(Goal goal) async {
    final g = goal.copyWith(name: goal.name.trim().replaceAll(RegExp(r'\s+'), ' '));
    final why = Goals.check(g);
    if (why != null) return why;
    await repo.saveGoal(g);
    await load();
    return null;
  }

  Future<void> setGoalOnHome(Goal goal, bool on) async {
    await repo.saveGoal(goal.copyWith(onHome: on));
    await load();
  }

  Future<void> deleteGoal(int id) async {
    await repo.deleteGoal(id);
    await load();
  }

  // ---- comparisons (spec Part 4c C1–C3) ----

  /// The current month is compared on its first days only; a past month whole.
  int? get _cutDay => summary.isCurrentMonth ? today.day : null;

  /// All investments (goal plan input).
  List<Entry> get investmentsForPlan => _investments;

  /// C3: the n months ending at the viewed month against the n months before.
  PeriodCompare comparePeriod(int months) =>
      _periods[months] ??= PeriodCompare.of(_trendEntries, month, months, cutDay: _cutDay);
}
