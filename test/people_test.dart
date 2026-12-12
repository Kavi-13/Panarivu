import 'package:budget_tracker/controllers/app_controller.dart';
import 'package:budget_tracker/data/memory_repository.dart';
import 'package:budget_tracker/models/entry.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fixtures.dart';

void main() {
  late MemoryRepository repo;
  late AppController app;

  setUp(() async {
    repo = MemoryRepository();
    await repo.saveEntries([e(EntryKind.lent, 500, n(4), person: -1)], newPeople: const [Person(name: 'Ravi Kumar')]);
    app = AppController(repo, clock: () => DateTime(2026, 11, 24));
    await app.load();
  });

  int ravi() => app.people.firstWhere((p) => p.name.startsWith('Ravi')).id!;

  test('addPerson trims, refuses blanks and duplicate names (any case)', () async {
    final p = await app.addPerson('  Suresh ', phone: ' 98400 12345 ');
    expect(p.name, 'Suresh');
    expect(app.personById(p.id)!.phone, '98400 12345');
    expect(() => app.addPerson(''), throwsArgumentError);
    expect(() => app.addPerson('ravi kumar'), throwsArgumentError);
  });

  test('updatePerson changes the number; blank clears it; name clash refused', () async {
    await app.updatePerson(ravi(), name: 'Ravi Kumar', phone: '9840012345');
    expect(app.personById(ravi())!.phone, '9840012345');
    await app.updatePerson(ravi(), name: 'Ravi K', phone: '  ');
    expect(app.personById(ravi())!.phone, isNull);
    await app.addPerson('Suresh');
    expect(() => app.updatePerson(ravi(), name: 'SURESH'), throwsArgumentError);
  });

  test('personFromContact: matches by name and fills a missing number', () async {
    final r = await app.personFromContact('ravi kumar', '+91 98400 12345');
    expect(r.id, ravi());
    expect(app.personById(ravi())!.phone, '+91 98400 12345');
  });

  test('personFromContact: matches by number when the contact name differs', () async {
    await app.updatePerson(ravi(), name: 'Ravi Kumar', phone: '9840012345');
    final r = await app.personFromContact('Ravi (office)', '+91 98400-12345');
    expect(r.id, ravi());
    expect(app.personById(ravi())!.phone, '9840012345'); // kept
  });

  test('personFromContact: a new contact is a new person (saved with the entry)', () async {
    final r = await app.personFromContact('Meena', '98400 99999');
    expect(r.isNew, isTrue);
    expect(r.phone, '98400 99999');
    expect(app.people.length, 1);
  });

  test('dueStatementOf, entriesOfPerson, daysOwing and oldestOwing', () async {
    final s = await app.addPerson('Suresh');
    await app.saveEntries([e(EntryKind.lent, 200, n(20), person: s.id), e(EntryKind.repayment, 100, n(22), person: ravi())], const []);
    expect(app.dueStatementOf(ravi()).totalPaise, rs(400));
    expect([for (final x in app.entriesOfPerson(ravi())) x.kind], [EntryKind.repayment, EntryKind.lent]); // newest first
    expect(app.daysOwing(app.ledger.of(ravi())!), 20);
    expect(app.oldestOwing!.person.id, ravi());
    expect([for (final b in app.owingYou) b.person.id], [ravi(), s.id]);
  });

  test('personFromContact: same name, different number is someone else', () async {
    await app.updatePerson(ravi(), name: 'Ravi Kumar', phone: '9840012345');
    final r = await app.personFromContact('Ravi Kumar', '98400 77777');
    expect(r.isNew, isTrue);
    expect(r.name, 'Ravi Kumar (7777)');
    expect(app.personById(ravi())!.phone, '9840012345'); // untouched
  });

  test('personFromContact: number match wins over a different name match', () async {
    final s = await app.addPerson('Suresh', phone: '98400 22222');
    final r = await app.personFromContact('Ravi Kumar', '+91 98400 22222');
    expect(r.id, s.id);
  });
}
