import 'package:flutter/foundation.dart';

import '../core/format.dart';
import '../models/categories.dart';
import '../models/entry.dart';
import '../models/goals.dart';
import '../models/settlement.dart';
import 'app_controller.dart';

/// The five collapsible sections of the quick-entry sheet.
enum EntrySection { expense, income, investment, receivable, payable }

extension EntrySectionX on EntrySection {
  String get title => const ['Expenses', 'Income', 'Investment', 'Receivable', 'Payable'][index];
  String get subtitle => const [
        '',
        '',
        'Counts as kept, not spent',
        'Money you gave, to get back',
        'Money you borrowed, to pay back',
      ][index];

  /// The two kinds a row can be; the first is the default. Single-kind sections repeat it.
  List<EntryKind> get kinds => switch (this) {
        EntrySection.expense => [EntryKind.expense, EntryKind.expense],
        EntrySection.income => [EntryKind.income, EntryKind.repayment],
        EntrySection.investment => [EntryKind.investment, EntryKind.investment],
        EntrySection.receivable => [EntryKind.lent, EntryKind.lent],
        EntrySection.payable => [EntryKind.borrowed, EntryKind.paidBack],
      };

  bool get hasModes => kinds[0] != kinds[1];

  /// The master list this section's rows link to (null: person-only sections).
  MasterType? get masterType => switch (this) {
        EntrySection.expense => MasterType.expense,
        EntrySection.income => MasterType.income,
        EntrySection.investment => MasterType.investment,
        _ => null,
      };

  static EntrySection of(EntryKind k) => EntrySection.values.firstWhere((s) => s.kinds.contains(k));
}

String modeLabel(EntryKind k) => switch (k) {
      EntryKind.income => 'New income',
      EntryKind.repayment => 'Repayment',
      EntryKind.borrowed => 'Borrowed',
      EntryKind.paidBack => 'Paid back',
      _ => '',
    };

/// A person picked in a row: an existing one (id) or a new name to create on save.
class PersonRef {
  final int? id;
  final String name;
  final String? phone;
  const PersonRef({this.id, required this.name, this.phone});
  bool get isNew => id == null;
}

class DraftRow {
  EntryKind kind;
  String? category;
  PersonRef? person;
  String amountText;

  /// Optional detail: "Breakfast", "Amma's Jio". Saved trimmed.
  String note;

  /// For a repayment / paid-back row over the open balance: what the extra is.
  ExtraIs? extraIs;
  int? earlierDay;
  String earlierNote = '';

  /// Investment rows: grams bought (gram types only) and the goal it is kept for.
  String gramsText = '';
  int? goalId;

  /// Looks up what an investment type is counted in (given by the controller). Read live,
  /// so a unit changed while the sheet is open is followed.
  final MeasureUnit Function(String category)? unitOfType;
  DraftRow({required this.kind, this.category, this.person, this.amountText = '', this.note = '', this.unitOfType});

  /// Investment of a type counted in grams: the grams bought are required.
  bool get needsGrams =>
      kind == EntryKind.investment && category != null && unitOfType?.call(category!) == MeasureUnit.grams;

  int? get amount => parsePaise(amountText);
  int? get quantityMg => needsGrams ? parseMg(gramsText) : null;
  bool get isBlank => amountText.trim().isEmpty && person == null;

  /// Null when OK; a short reason otherwise. Blank rows are ignored, not errors.
  String? get error {
    if (isBlank) return null;
    if (amount == null) return 'Enter an amount';
    if (kind.needsCategory && category == null) return 'Pick a category';
    if (kind.needsPerson && person == null) return 'Pick a person';
    if (needsGrams && quantityMg == null) return 'Enter the grams bought';
    return null;
  }
}

/// State of the quick-entry sheet for one day.
class QuickEntryController extends ChangeNotifier {
  final AppController app;
  final DateTime day;
  final Map<EntrySection, List<DraftRow>> rows = {};
  final Set<EntrySection> expanded = {EntrySection.expense};
  bool saving = false;
  bool showErrors = false;
  bool _disposed = false;

  QuickEntryController(this.app, DateTime day) : day = dateOnly(day) {
    for (final s in EntrySection.values) {
      rows[s] = [_newRow(s)];
    }
  }

  DraftRow _newRow(EntrySection s) =>
      DraftRow(kind: s.kinds.first, unitOfType: app.unitOf);

  /// Link-field choices for a section: the user's active records of its master type.
  List<String> categoriesFor(EntrySection s) {
    final t = s.masterType;
    return t == null ? const [] : app.activeMasterNames(t);
  }

  /// Creates a master record from the sheet ("+ Create a new …") and selects it on that row.
  Future<void> createMasterForRow(EntrySection s, int row, String name, {Need kind = Need.want, Liquidity? liquidity}) async {
    final t = s.masterType;
    if (t == null) throw ArgumentError('$s has no master list');
    final c = await app.addCategory(name, kind, type: t, liquidity: liquidity);
    if (_disposed) return;
    setCategory(s, row, c.name);
  }

  /// Expense shortcut kept for existing callers.
  Future<void> createCategoryForRow(int row, String name, Need kind) =>
      createMasterForRow(EntrySection.expense, row, name, kind: kind);

  List<Entry> get saved => app.entriesOn(day);

  /// The Saved card starts collapsed (the header line already sums it up).
  bool savedExpanded = false;
  void toggleSaved() {
    savedExpanded = !savedExpanded;
    notifyListeners();
  }

  /// Saved entries under their section (a split share is a Receivable, like a row
  /// typed in that section), in section order, with each section's total.
  List<({EntrySection section, List<Entry> entries, int total})> get savedGroups {
    final list = saved;
    return [
      for (final s in EntrySection.values)
        if (list.any((e) => EntrySectionX.of(e.kind) == s))
          (
            section: s,
            entries: [for (final e in list) if (EntrySectionX.of(e.kind) == s) e],
            total: list.where((e) => EntrySectionX.of(e.kind) == s).fold(0, (a, e) => a + e.amountPaise),
          ),
    ];
  }
  bool get isNoSpend => app.isNoSpend(day);

  void toggle(EntrySection s) {
    expanded.contains(s) ? expanded.remove(s) : expanded.add(s);
    notifyListeners();
  }

  void addRow(EntrySection s) {
    rows[s]!.add(_newRow(s));
    expanded.add(s);
    notifyListeners();
  }

  void removeRow(EntrySection s, int i) {
    rows[s]!.removeAt(i);
    if (rows[s]!.isEmpty) rows[s]!.add(_newRow(s));
    notifyListeners();
  }

  void setKind(EntrySection s, int i, EntryKind k) {
    final r = rows[s]![i];
    r.kind = k;
    if (!k.needsCategory) r.category = null;
    if (!k.needsPerson) r.person = null;
    notifyListeners();
  }

  void setCategory(EntrySection s, int i, String c) {
    final r = rows[s]![i]..category = c;
    if (r.kind == EntryKind.investment) {
      // Keep a goal that still fits; otherwise pick the only one that does (or none).
      final fit = goalsFor(r);
      if (!fit.any((g) => g.id == r.goalId)) r.goalId = fit.length == 1 ? fit.single.id : null;
    }
    notifyListeners();
  }

  /// What an investment row's type is counted in.
  MeasureUnit unitOf(DraftRow r) => r.category == null ? MeasureUnit.rupees : app.unitOf(r.category!);

  /// Goals an investment row can be kept for (its type, open on this day).
  List<Goal> goalsFor(DraftRow r) =>
      r.kind != EntryKind.investment || r.category == null ? const [] : app.goalsForInvestment(r.category!, day);

  /// Grams typed for an investment row; the field keeps its own text. No rebuild needed
  /// beyond clearing a shown error.
  void setGrams(EntrySection s, int i, String text) {
    rows[s]![i].gramsText = text;
    if (showErrors) notifyListeners();
  }

  /// The goal an investment row is kept for (null: no goal).
  void setGoal(EntrySection s, int i, int? goalId) {
    rows[s]![i].goalId = goalId;
    notifyListeners();
  }

  void setPerson(EntrySection s, int i, PersonRef p) {
    rows[s]![i].person = p;
    notifyListeners();
  }

  void clearPerson(EntrySection s, int i) {
    rows[s]![i].person = null;
    notifyListeners();
  }

  /// The row's note; the field keeps its own text controller. No rebuild needed.
  void setNote(EntrySection s, int i, String text) => rows[s]![i].note = text;

  /// Notes used before with this row's category (or person), for one-tap chips.
  List<String> noteSuggestions(DraftRow r) {
    if (r.kind.needsCategory) return r.category == null ? const [] : app.noteSuggestionsFor(category: r.category, limit: 4);
    final id = r.person?.id;
    return id == null ? const [] : app.noteSuggestionsFor(personId: id, limit: 4);
  }

  /// Repayment / paid-back rows paying more than the person's open balance, which
  /// need an answer ("what is the extra?") before saving. A new person has nothing open.
  List<({EntrySection section, int index, int open, int extra, String firstName, bool theyPay})> get overpaidRows => [
        for (final s in EntrySection.values)
          for (final (i, r) in rows[s]!.indexed)
            if ((r.kind == EntryKind.repayment || r.kind == EntryKind.paidBack) && r.person != null && r.amount != null)
              if (Settlement.extra(openPaise: _open(r), amountPaise: r.amount!) case final x when x > 0)
                (
                  section: s,
                  index: i,
                  open: _open(r),
                  extra: x,
                  firstName: r.person!.name.trim().split(RegExp(r'\s+')).first,
                  theyPay: r.kind == EntryKind.repayment,
                ),
      ];

  /// What is still open for [r]'s person *at that row*: the saved balance, plus
  /// loans in earlier draft rows, minus repayments earlier rows already used up.
  /// So two "Got paid ₹50" rows against a ₹50 due flag the second as extra.
  int _open(DraftRow r) {
    final rec = <String, int>{}, pay = <String, int>{};
    for (final s in EntrySection.values) {
      for (final x in rows[s]!) {
        final p = x.person, amt = x.amount;
        if (p == null || amt == null) continue;
        final key = p.id != null ? '#${p.id}' : p.name.trim().toLowerCase();
        final r0 = rec[key] ??= openReceivable(p) ?? 0;
        final p0 = pay[key] ??= openPayable(p) ?? 0;
        if (identical(x, r)) return x.kind == EntryKind.repayment ? r0 : p0;
        switch (x.kind) {
          case EntryKind.lent:
            rec[key] = r0 + amt;
          case EntryKind.borrowed:
            pay[key] = p0 + amt;
          case EntryKind.repayment:
            rec[key] = amt < r0 ? r0 - amt : 0;
          case EntryKind.paidBack:
            pay[key] = amt < p0 ? p0 - amt : 0;
          default:
            break;
        }
      }
    }
    return (r.kind == EntryKind.repayment ? openReceivable(r.person) : openPayable(r.person)) ?? 0;
  }

  /// The answer to "what is the extra?" for a row (see [overpaidRows]).
  void setExtra(EntrySection s, int i, ExtraIs choice, {int? earlierDay, String earlierNote = ''}) {
    final r = rows[s]![i];
    r.extraIs = choice;
    r.earlierDay = earlierDay;
    r.earlierNote = earlierNote;
  }

  /// Updates the row's amount; the field keeps its own text controller, so the cursor stays put.
  void setAmount(EntrySection s, int i, String text) {
    rows[s]![i].amountText = text;
    notifyListeners();
  }

  Iterable<DraftRow> _filled(EntrySection s) => rows[s]!.where((r) => !r.isBlank);

  int filledCount(EntrySection s) => _filled(s).length;
  int sectionTotal(EntrySection s) => _filled(s).fold(0, (a, r) => a + (r.amount ?? 0));
  int get totalCount => EntrySection.values.fold(0, (a, s) => a + filledCount(s));
  bool get hasErrors => EntrySection.values.any((s) => rows[s]!.any((r) => r.error != null));
  bool get canSave => totalCount > 0 && !saving;

  /// Balance a person currently has, for the "Settles Ravi's receivable" hint.
  int? openReceivable(PersonRef? p) => p?.id == null ? null : app.ledger.of(p!.id)?.owesYou;
  int? openPayable(PersonRef? p) => p?.id == null ? null : app.ledger.of(p!.id)?.youOwe;

  static const _shortLabels = ['Out', 'In', 'Invested', 'Receivable', 'Payable'];

  /// "Out ₹610 · In ₹2,000 · Invested ₹1,000" — only sections with a non-zero total.
  String get headerSummary => [
        for (final s in EntrySection.values)
          if (sectionTotal(s) > 0) '${_shortLabels[s.index]} ${inr(sectionTotal(s))}',
      ].join(' · ');

  /// "Saved: Out ₹300 · In ₹0" — what is already saved on this day (Out and In always,
  /// other sections when non-zero). Empty when nothing is saved.
  String get savedSummary {
    final list = saved;
    if (list.isEmpty) return '';
    final totals = <EntrySection, int>{};
    for (final e in list) {
      final s = EntrySectionX.of(e.kind);
      totals[s] = (totals[s] ?? 0) + e.amountPaise;
    }
    return 'Saved: ${[
      for (final s in EntrySection.values)
        if (s.index < 2 || (totals[s] ?? 0) > 0) '${_shortLabels[s.index]} ${inr(totals[s] ?? 0)}',
    ].join(' · ')}';
  }

  /// "Adding: Out ₹610" — the unsaved rows. Empty when nothing is filled in.
  String get draftSummary => headerSummary.isEmpty ? '' : 'Adding: $headerSummary';

  /// Header lines under the date; "Nothing added yet" only when nothing is saved or drafted.
  List<String> get headerLines {
    final lines = [savedSummary, draftSummary].where((l) => l.isNotEmpty).toList();
    return lines.isEmpty ? const ['Nothing added yet'] : lines;
  }

  /// Open balance before → after this row, for repayment / paid-back rows of an
  /// existing person. Null when there is nothing to settle.
  ({String firstName, int before, int after, bool receivable})? settlement(DraftRow r) {
    final receivable = r.kind == EntryKind.repayment;
    if (!receivable && r.kind != EntryKind.paidBack) return null;
    final before = receivable ? openReceivable(r.person) : openPayable(r.person);
    if (before == null || before <= 0) return null;
    final after = before - (r.amount ?? 0);
    return (
      firstName: r.person!.name.trim().split(RegExp(r'\s+')).first,
      before: before,
      after: after < 0 ? 0 : after,
      receivable: receivable,
    );
  }

  /// Name shown for a saved entry: category, or the person's name.
  String savedLabel(Entry e) => e.category ?? app.personById(e.personId)?.name ?? '';

  /// Returns the number of entries saved, or null if validation failed.
  Future<int?> save() async {
    if (hasErrors) {
      showErrors = true;
      // open sections that have problems so the user sees them
      for (final s in EntrySection.values) {
        if (rows[s]!.any((r) => r.error != null)) expanded.add(s);
      }
      notifyListeners();
      return null;
    }
    final newPeople = <PersonRef>[];
    int personIdFor(PersonRef p) {
      if (!p.isNew) return p.id!;
      final existing = newPeople.indexWhere((n) => n.name.toLowerCase() == p.name.toLowerCase());
      if (existing >= 0) return -(existing + 1);
      newPeople.add(p);
      return -newPeople.length;
    }

    final k = dayKey(day);
    final entries = <Entry>[
      for (final s in EntrySection.values)
        for (final r in _filled(s))
          if (r.extraIs != null && r.person != null && Settlement.extra(openPaise: _open(r), amountPaise: r.amount!) > 0)
            ...Settlement.entries(
              theyPay: r.kind == EntryKind.repayment,
              personId: personIdFor(r.person!),
              amountPaise: r.amount!,
              openPaise: _open(r),
              day: k,
              note: r.note,
              extraIs: r.extraIs,
              earlierDay: r.earlierDay,
              earlierNote: r.earlierNote,
            )
          else
            Entry(
              kind: r.kind,
              amountPaise: r.amount!,
              day: k,
              category: r.kind.needsCategory ? r.category : null,
              personId: r.kind.needsPerson ? personIdFor(r.person!) : null,
              note: r.note.trim(),
              quantityMg: r.kind == EntryKind.investment ? r.quantityMg : null,
              goalId: r.kind == EntryKind.investment ? r.goalId : null,
            ),
    ];
    saving = true;
    notifyListeners();
    try {
      await app.saveEntries(entries, [for (final p in newPeople) Person(name: p.name, phone: p.phone)]);
    } catch (_) {
      if (_disposed) rethrow;
      saving = false;
      notifyListeners(); // re-enable Save so the user can retry
      rethrow;
    }
    saving = false;
    if (_disposed) return entries.length; // sheet closed while saving
    for (final s in EntrySection.values) {
      rows[s] = [_newRow(s)];
    }
    showErrors = false;
    notifyListeners();
    return entries.length;
  }

  Future<void> markNoSpend() => app.setNoSpend(day, true);
  Future<void> deleteSaved(int id) async {
    await app.deleteEntry(id);
    if (!_disposed) notifyListeners();
  }

  /// Removes every entry of a bulk split. Returns how many were removed.
  Future<int> deleteBatch(int batchId) async {
    final n = await app.deleteBatch(batchId);
    if (!_disposed) notifyListeners();
    return n;
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
