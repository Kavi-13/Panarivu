import 'package:budget_tracker/controllers/app_controller.dart';
import 'package:budget_tracker/controllers/quick_entry_controller.dart';
import 'package:budget_tracker/data/memory_repository.dart';
import 'package:budget_tracker/models/categories.dart';
import 'package:budget_tracker/models/entry.dart';
import 'package:budget_tracker/models/notes.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fixtures.dart';

void main() {
  Entry food(int day, String note, {String cat = 'Food & groceries'}) =>
      Entry(kind: EntryKind.expense, amountPaise: 100, day: day, category: cat, note: note);

  test('most used first, then most recent; same note in any case counts once', () {
    final list = [
      food(1, 'Lunch'),
      food(2, 'breakfast'),
      food(3, 'Breakfast'),
      food(4, 'Tea'),
      food(5, 'Lunch'),
      food(6, ' '),
      food(7, 'Petrol', cat: 'Transport'),
    ];
    expect(noteSuggestions(list, category: 'Food & groceries'), ['Lunch', 'Breakfast', 'Tea']);
    expect(noteSuggestions(list, category: 'Food & groceries', limit: 1), ['Lunch']);
    expect(noteSuggestions(list, category: 'Transport'), ['Petrol']);
    expect(noteSuggestions(list), isEmpty);
  });

  test('people entries suggest by person', () {
    final list = [
      const Entry(kind: EntryKind.lent, amountPaise: 100, day: 1, personId: 3, note: 'Dinner share'),
      const Entry(kind: EntryKind.lent, amountPaise: 100, day: 2, personId: 4, note: 'Movie'),
    ];
    expect(noteSuggestions(list, personId: 3), ['Dinner share']);
  });

  test('settle-up notes are not offered for new loans', () {
    final list = [
      const Entry(kind: EntryKind.repayment, amountPaise: 100, day: 3, personId: 3, note: 'UPI · June'),
      const Entry(kind: EntryKind.lent, amountPaise: 100, day: 2, personId: 3, note: 'Given earlier'),
      const Entry(kind: EntryKind.lent, amountPaise: 100, day: 1, personId: 3, note: 'Petrol'),
    ];
    expect(noteSuggestions(list, personId: 3), ['Petrol']);
  });

  test('quick entry saves the note and suggests it next time', () async {
    final repo = MemoryRepository();
    await repo.addCategory('Food & groceries', Need.need);
    final app = AppController(repo, clock: () => DateTime(2026, 11, 24, 9));
    await app.load();
    final c = QuickEntryController(app, DateTime(2026, 11, 24));
    c.setCategory(EntrySection.expense, 0, 'Food & groceries');
    c.setAmount(EntrySection.expense, 0, '85');
    c.setNote(EntrySection.expense, 0, '  Breakfast ');
    expect(await c.save(), 1);
    expect(app.entriesOn(n(24)).single.note, 'Breakfast');
    c.setCategory(EntrySection.expense, 0, 'Food & groceries');
    expect(c.noteSuggestions(c.rows[EntrySection.expense]!.first), ['Breakfast']);
    expect(c.rows[EntrySection.expense]!.first.note, '', reason: 'rows reset after save');
  });
}
