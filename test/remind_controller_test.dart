import 'package:budget_tracker/controllers/app_controller.dart';
import 'package:budget_tracker/controllers/remind_controller.dart';
import 'package:budget_tracker/data/memory_repository.dart';
import 'package:budget_tracker/data/whatsapp_launcher.dart';
import 'package:budget_tracker/models/entry.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fixtures.dart';

void main() {
  late MemoryRepository repo;
  late AppController app;
  late FakeWhatsAppLauncher wa;
  late int ravi, suresh, priya, settled;

  setUp(() async {
    repo = MemoryRepository();
    ravi = (await repo.addPerson(const Person(name: 'Ravi Kumar', phone: '98400 11111'))).id!;
    suresh = (await repo.addPerson(const Person(name: 'Suresh', phone: '+91 98400 22222'))).id!;
    priya = (await repo.addPerson(const Person(name: 'Priya'))).id!; // no number
    settled = (await repo.addPerson(const Person(name: 'Arun', phone: '9840033333'))).id!;
    await repo.saveEntries([
      e(EntryKind.lent, 500, n(5), person: ravi),
      e(EntryKind.lent, 2000, n(6), person: suresh),
      e(EntryKind.lent, 700, n(7), person: priya),
      e(EntryKind.lent, 100, n(8), person: settled),
      e(EntryKind.repayment, 100, n(9), person: settled),
    ]);
    app = AppController(repo, clock: () => DateTime(2026, 11, 24));
    await app.load();
    wa = FakeWhatsAppLauncher();
  });

  test('candidates: only people who owe you, largest first', () {
    final c = RemindController(app, wa);
    expect([for (final b in c.candidates) b.person.id], [suresh, priya, ravi]);
  });

  test('preselect ignores people without a number or nothing owed', () {
    final c = RemindController(app, wa, preselect: [ravi, priya, settled]);
    expect(c.selected, {ravi});
  });

  test('select all skips people without a number; toggling them does nothing', () {
    final c = RemindController(app, wa)..toggleAll();
    expect(c.selected, {ravi, suresh});
    expect(c.allSelected, isTrue);
    c.toggle(priya);
    expect(c.selected, {ravi, suresh});
    c.toggleAll();
    expect(c.selected, isEmpty);
  });

  test('sends one by one: open, next, done', () async {
    final c = RemindController(app, wa)..toggleAll();
    expect(await c.start(), isNull);
    expect(c.stage, RemindStage.sending);
    expect(c.queue, [suresh, ravi]); // list order
    expect(wa.opened.single.$1, '919840022222');
    expect(wa.opened.single.$2, startsWith('Dear Suresh,'));
    expect(wa.opened.single.$2, contains('Total pending: ₹2,000'));
    expect(c.currentOpened, isTrue);
    expect(c.nextId, ravi);

    expect(await c.next(), isNull);
    expect(c.current, ravi);
    expect(wa.opened.last.$1, '919840011111');
    expect(c.nextId, isNull);

    await c.next();
    expect(c.stage, RemindStage.done);
    expect(c.opened, {suresh, ravi});
    expect(wa.opened.length, 2);
  });

  test('nothing selected → message, still choosing', () async {
    final c = RemindController(app, wa);
    expect(await c.start(), isNotNull);
    expect(c.stage, RemindStage.select);
  });

  test('WhatsApp missing → message; open again works later', () async {
    wa.installed = false;
    final c = RemindController(app, wa, preselect: [ravi]);
    expect(await c.start(), 'WhatsApp is not installed on this phone');
    expect(c.currentOpened, isFalse);
    wa.installed = true;
    expect(await c.openCurrent(), isNull);
    expect(c.currentOpened, isTrue);
  });

  test('adding a number makes a person selectable', () async {
    await app.updatePerson(priya, name: 'Priya', phone: '98400 44444');
    final c = RemindController(app, wa)..toggle(priya);
    expect(c.selected, {priya});
  });

  test('someone settled while sending is skipped', () async {
    final c = RemindController(app, wa)..toggleAll(); // suresh, ravi
    await c.start();
    await app.saveEntries([e(EntryKind.repayment, 500, n(24), person: ravi)], const []);
    expect(c.nextId, isNull);
    await c.next();
    expect(c.stage, RemindStage.done);
    expect(wa.opened.length, 1);
  });

  test('no notify after dispose', () async {
    final c = RemindController(app, wa, preselect: [ravi]);
    final f = c.start();
    c.dispose();
    await f; // must not throw
  });
}
