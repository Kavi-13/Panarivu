import '../core/format.dart';
import '../models/categories.dart';
import '../models/entry.dart';
import 'app_controller.dart';

/// What a link field points at (Frappe: the Link field's "Options" DocType).
enum LinkTarget { expenseCategory, incomeSource, investmentType, person }

extension LinkTargetX on LinkTarget {
  /// The master type behind this target (null for people).
  MasterType? get masterType => switch (this) {
        LinkTarget.expenseCategory => MasterType.expense,
        LinkTarget.incomeSource => MasterType.income,
        LinkTarget.investmentType => MasterType.investment,
        LinkTarget.person => null,
      };

  /// Singular label: "Create a new Category".
  String get label => masterType?.label ?? 'Person';

  static LinkTarget of(MasterType t) => switch (t) {
        MasterType.expense => LinkTarget.expenseCategory,
        MasterType.income => LinkTarget.incomeSource,
        MasterType.investment => LinkTarget.investmentType,
      };
}

/// One search result in a link field: the record's title plus a short description,
/// like Frappe's link dropdown ("Food & groceries · Need · ₹5,100 of ₹6,000").
class LinkOption {
  final int? id;
  final String title;
  final String subtitle;
  final int uses; // entries in the loaded 14 months (for "recent first")

  /// A person's number (picked from contacts, or already saved).
  final String? phone;
  const LinkOption({this.id, required this.title, this.subtitle = '', this.uses = 0, this.phone});
}

/// Ready-to-render link-field data. Views only display these; all sums are here.
extension LinkOptions on AppController {
  static const _kindOf = {
    LinkTarget.expenseCategory: EntryKind.expense,
    LinkTarget.incomeSource: EntryKind.income,
    LinkTarget.investmentType: EntryKind.investment,
  };

  /// Matching active records, most used first, then by name. An empty [query] lists all.
  /// Names containing the query match; names starting with it rank first.
  List<LinkOption> linkOptions(LinkTarget t, {String query = ''}) {
    final q = query.trim().toLowerCase();
    final all = t == LinkTarget.person ? _people() : _masters(t);
    final hits = all.where((o) => q.isEmpty || o.title.toLowerCase().contains(q)).toList()
      ..sort((a, b) {
        if (q.isNotEmpty) {
          final pa = a.title.toLowerCase().startsWith(q), pb = b.title.toLowerCase().startsWith(q);
          if (pa != pb) return pa ? -1 : 1;
        }
        final byUse = b.uses.compareTo(a.uses);
        return byUse != 0 ? byUse : a.title.toLowerCase().compareTo(b.title.toLowerCase());
      });
    return hits;
  }

  /// True when [name] exactly matches an existing active record (so "Create new" is hidden).
  bool linkExists(LinkTarget t, String name) {
    final n = name.trim().toLowerCase();
    if (n.isEmpty) return true;
    final mt = t.masterType;
    if (mt == null) return people.any((p) => p.name.toLowerCase() == n);
    return activeMastersOf(mt).any((c) => c.name.toLowerCase() == n);
  }

  /// One-tap suggestions not yet created (shown when the list is short or empty).
  List<String> linkSuggestions(LinkTarget t) {
    final mt = t.masterType;
    if (mt == null) return const [];
    final taken = {for (final c in mastersOf(mt)) c.name.toLowerCase()};
    final names = switch (mt) {
      MasterType.expense => [for (final (n, _) in Categories.suggestions) n],
      MasterType.income => Categories.income,
      MasterType.investment => Categories.investment,
    };
    return [for (final n in names) if (!taken.contains(n.toLowerCase())) n];
  }

  List<LinkOption> _masters(LinkTarget t) {
    final kind = _kindOf[t]!;
    final uses = <String, int>{};
    for (final e in loadedEntries.where((e) => e.kind == kind && e.category != null)) {
      uses[e.category!] = (uses[e.category!] ?? 0) + 1;
    }
    return [
      for (final c in activeMastersOf(t.masterType!))
        LinkOption(id: c.id, title: c.name, subtitle: _describe(c), uses: uses[c.name] ?? 0),
    ];
  }

  String _describe(BudgetCategory c) {
    switch (c.type) {
      case MasterType.expense:
        final tag = c.kind == Need.need ? 'Need' : 'Want';
        final spent = summary.spentByCategory[c.name] ?? 0;
        final limit = summary.budgets[c.name] ?? 0;
        final emi = c.isObligation ? ' · EMI/loan' : '';
        final money = limit > 0 ? '${inr(spent)} of ${inr(limit)}' : (spent > 0 ? '${inr(spent)} this month' : 'no spend yet');
        return '$tag$emi · $money';
      case MasterType.income:
        final got = summary.incomeByCategory[c.name] ?? 0;
        return got > 0 ? '${inr(got)} this month' : 'Nothing this month';
      case MasterType.investment:
        final put = investment.byCategory[c.name] ?? 0;
        final liq = switch (c.liquidity ?? Categories.liquidityOf(c.name)) {
          Liquidity.liquid => 'Liquid',
          Liquidity.growth => 'Growth',
          Liquidity.locked => 'Locked',
        };
        final unit = c.unit == MeasureUnit.grams ? ' · in grams' : '';
        return put > 0 ? '$liq$unit · ${inr(put)} put in' : '$liq$unit';
    }
  }

  List<LinkOption> _people() {
    final uses = <int, int>{};
    for (final e in loadedEntries.where((e) => e.personId != null)) {
      uses[e.personId!] = (uses[e.personId!] ?? 0) + 1;
    }
    return [
      for (final p in people)
        LinkOption(
          id: p.id,
          title: p.name,
          uses: uses[p.id] ?? 0,
          subtitle: () {
            final b = ledger.of(p.id);
            if (b == null) return '';
            if (b.owesYou > 0) return 'Owes you ${inr(b.owesYou)}';
            if (b.youOwe > 0) return 'You owe ${inr(b.youOwe)}';
            return 'Settled';
          }(),
        ),
    ];
  }
}
