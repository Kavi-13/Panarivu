import 'package:budget_tracker/controllers/app_controller.dart';
import 'package:budget_tracker/controllers/quick_entry_controller.dart';
import 'package:budget_tracker/data/memory_repository.dart';
import 'package:budget_tracker/models/categories.dart';
import 'package:budget_tracker/models/entry.dart';
import 'package:budget_tracker/models/split.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fixtures.dart';

/// A split share is a Receivable, exactly like a row typed in the Receivable section:
/// same section in Quick entry, same "owes you" totals everywhere.
void main() {
  test('split share sits under Receivable and adds to every receivable total', () async {
    final repo = MemoryRepository();
    await repo.addCategory('Food & groceries', Need.need);
    final amma = await repo.addPerson(const Person(name: 'Amma'));
    await repo.saveEntries([
      exp(100, n(24)),
      e(EntryKind.lent, 200, n(24), person: amma.id), // typed in the Receivable section
    ]);
    final app = AppController(repo, clock: () => DateTime(2026, 11, 24));
    await app.load();
    final expense = app.entriesOn(n(24)).firstWhere((x) => x.kind == EntryKind.expense);

    await app.splitExpense(expense, rs(50), [SplitShare(amma.id!, rs(50))]);

    final q = QuickEntryController(app, DateTime(2026, 11, 24, 12));
    final groups = {for (final g in q.savedGroups) g.section: g};
    expect(groups.keys, [EntrySection.expense, EntrySection.receivable]);
    expect(groups[EntrySection.receivable]!.entries.length, 2); // typed + split share
    expect(groups[EntrySection.receivable]!.total, rs(250));
    expect(groups[EntrySection.expense]!.total, rs(50));
    expect(q.savedSummary, 'Saved: Out ₹50 · In ₹0 · Receivable ₹250');
    expect(q.savedExpanded, isFalse); // collapsed by default
    expect(app.ledger.totalOwedToYou, rs(250)); // Home + People "Others owe you"
    expect(app.owesYouNow(amma.id), rs(250));
  });
}
