import 'package:budget_tracker/controllers/app_controller.dart';
import 'package:budget_tracker/controllers/contacts_controller.dart';
import 'package:budget_tracker/controllers/link_options.dart';
import 'package:budget_tracker/data/contacts_source.dart';
import 'package:budget_tracker/data/memory_repository.dart';
import 'package:budget_tracker/models/entry.dart';
import 'package:budget_tracker/views/widgets/link_field.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

const _book = [
  PhoneContact('Ramesh Anna', '+91 94433 12890'),
  PhoneContact('Rahul Office', '90031 55402'),
  PhoneContact('Ravi Kumar', '+91 98400 12345'), // already a person (same number)
  PhoneContact('Karthik Raman', '98765 43210'),
  PhoneContact('Priya', '98400 99999'),
];

void main() {
  group('ContactsController', () {
    test('loads only when permission was given; never asks by itself', () async {
      final src = FakeContactsSource(_book, allowed: false);
      final c = ContactsController(src);
      await c.ensureLoaded();
      expect(c.status, ContactsStatus.denied);
      expect(src.requests, 0);
      src.allowed = true;
      await c.allow();
      expect(c.status, ContactsStatus.ready);
      expect(src.requests, 1);
    });

    test('after a refusal, Allow opens settings; coming back with it on loads', () async {
      final src = FakeContactsSource(_book, allowed: false);
      final c = ContactsController(src);
      await Future.wait([c.allow(), c.allow()]);
      expect(src.requests, 1, reason: 'a double tap asks once');
      expect((c.status, c.refused), (ContactsStatus.denied, true));
      await c.allow();
      expect((src.requests, src.settingsOpened), (1, 1));
      src.allowed = true; // turned on in settings
      await c.ensureLoaded();
      expect((c.status, c.refused), (ContactsStatus.ready, false));
    });

    test('a list older than five minutes reloads quietly', () async {
      var now = DateTime(2026, 12, 1, 10);
      final src = FakeContactsSource(_book);
      final c = ContactsController.withClock(src, () => now);
      await c.ensureLoaded();
      await c.ensureLoaded();
      expect(src.loads, 1);
      now = now.add(const Duration(minutes: 6));
      await c.ensureLoaded();
      expect((src.loads, c.status), (2, ContactsStatus.ready));
    });

    test('search: name prefix first, then word, then number digits; people left out', () async {
      final c = ContactsController(FakeContactsSource(_book));
      await c.ensureLoaded();
      const people = [Person(id: 1, name: 'Ravi K', phone: '9840012345')];
      expect(c.search('ra', people).map((x) => x.name), ['Rahul Office', 'Ramesh Anna', 'Karthik Raman']);
      expect(c.search('', people), isEmpty);
      expect(c.search('98400', people).map((x) => x.name), ['Priya'], reason: 'Ravi has that number already');
      expect(c.search('priya', const [Person(id: 2, name: 'priya')]), isEmpty, reason: 'same name as a person');
    });

    test('numbers compare on the last 10 digits', () {
      expect(ContactsController.key('+91 98400-12345'), '9840012345');
      expect(ContactsController.key('098400 12345'), '9840012345');
    });
  });

  testWidgets('person field: a contact is picked inside the dropdown and becomes a new person', (tester) async {
    final app = AppController(MemoryRepository(), clock: () => DateTime(2026, 11, 24));
    await app.load();
    final contacts = ContactsController(FakeContactsSource(_book));
    LinkOption? picked;
    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: app),
        ChangeNotifierProvider.value(value: contacts),
      ],
      child: MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (ctx) => LinkField(target: LinkTarget.person, value: null, hint: 'Name', onSelected: (o) => picked = o),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('Name'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Ram');
    await tester.pumpAndSettle();
    expect(find.text('FROM CONTACTS'), findsOneWidget);
    expect(find.text('+ Create a new Person'), findsOneWidget);
    await tester.tap(find.text('Ramesh Anna'));
    await tester.pumpAndSettle();
    expect(picked?.title, 'Ramesh Anna');
    expect(picked?.phone, '+91 94433 12890');
    expect(picked?.id, isNull, reason: 'saved with the entry, like a typed name');
    expect(tester.takeException(), isNull);
  });
}
