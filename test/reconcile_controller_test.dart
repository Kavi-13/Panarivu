import 'dart:convert';

import 'package:budget_tracker/controllers/app_controller.dart';
import 'package:budget_tracker/controllers/reconcile_controller.dart';
import 'package:budget_tracker/core/format.dart' show dayKey;
import 'package:budget_tracker/data/gmail_source.dart';
import 'package:budget_tracker/data/memory_repository.dart';
import 'package:budget_tracker/models/categories.dart';
import 'package:budget_tracker/models/entry.dart';
import 'package:budget_tracker/models/reconcile/mail_link.dart';
import 'package:budget_tracker/models/reconcile/payment_email.dart';
import 'package:budget_tracker/models/reconcile/reconciler.dart';
import 'package:budget_tracker/models/split.dart';
import 'package:budget_tracker/models/upi.dart';
import 'package:budget_tracker/views/reconcile_view.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

/// Gmail stand-in: a mailbox; listIds filters by window (sender/wording filter is Gmail's job).
class FakeMail implements PaymentEmailSource {
  FakeMail([List<RawEmail> mails = const []]) : mails = [...mails];
  final List<RawEmail> mails;
  String? _account;
  final windows = <(DateTime, DateTime)>[];
  final gets = <String>[];
  Object? failWith;

  @override
  bool get available => true;
  @override
  String? get account => _account;
  @override
  Future<void> restore() async {}
  @override
  Future<void> connect() async => _account = 'kavi@example.com';
  @override
  Future<void> disconnect() async => _account = null;
  @override
  Future<List<String>> listIds(DateTime from, DateTime to, List<String> senders, {int max = 300}) async {
    if (failWith != null) throw failWith!;
    windows.add((from, to));
    return [for (final m in mails.reversed) if (!m.receivedAt.isBefore(from) && !m.receivedAt.isAfter(to)) m.id];
  }

  @override
  Future<RawEmail> get(String id) async {
    gets.add(id);
    return mails.firstWhere((m) => m.id == id);
  }
}

const _hdfc = 'HDFC Bank InstaAlerts <alerts@hdfcbank.bank.in>';
final _paidAt = DateTime(2026, 12, 19, 9, 30);

/// HDFC's current debit layout (payee in brackets).
RawEmail debit(String id, String rupees, String vpa, String name, DateTime at, {String ref = '435212345678', String from = _hdfc}) =>
    RawEmail(
      id: id,
      from: from,
      subject: 'You have done a UPI txn. Check details!',
      body: 'Rs.$rupees is debited from your account ending 9354 towards VPA $vpa ($name) on 19-12-26. '
          'UPI transaction reference no.: $ref.',
      receivedAt: at,
    );

RawEmail credit(String id, String rupees, String name, String vpa, DateTime at, {String ref = '830200000002'}) => RawEmail(
      id: id,
      from: _hdfc,
      subject: 'View: Account update for your HDFC Bank A/c',
      body: 'Rs.$rupees has been successfully credited to your HDFC Bank account ending in 9354. '
          'Transaction Details: a. Date: 19-12-26 b. Sender: $name (VPA: $vpa) c. UPI Reference No.: $ref',
      receivedAt: at,
    );

void main() {
  late MemoryRepository repo;
  late AppController app;
  var now = DateTime(2026, 12, 19, 10, 0);

  setUp(() async {
    now = DateTime(2026, 12, 19, 10, 0);
    repo = MemoryRepository();
    await repo.addCategory('Food & groceries', Need.need);
    await repo.addCategory('Salary', Need.need, type: MasterType.income);
    app = AppController(repo, clock: () => now);
    await app.load();
  });

  // Saves a pending payment the way PayController does (ref = Entry.appRef at pay time).
  Future<void> pending(String vpa, String name, int rupees, DateTime at, {List<SplitShare> others = const []}) => app.savePayment(
        payee: UpiPayee.manual(vpa, name),
        totalPaise: rupees * 100,
        category: 'Food & groceries',
        day: at,
        upiRef: Entry.appRef(at),
        pending: true,
        others: others,
      );

  Future<ReconcileController> connected(FakeMail mail) async {
    final c = ReconcileController(app, mail);
    await c.init();
    await c.connect();
    expect(c.error, isNull);
    return c;
  }

  test('Entry keeps the pay time in its app ref; bankRef hides it', () async {
    await pending('milk@okaxis', 'Santhi Milks', 50, _paidAt);
    final e = app.pendingPayments.single;
    expect((e.paidAt, e.bankRef), (_paidAt, null));
    expect(e.copyWith(upiRef: '00296114').bankRef, '00296114');
  });

  test('without Gmail every pending payment waits for the user', () async {
    await pending('milk@okaxis', 'Santhi Milks', 50, _paidAt);
    final c = ReconcileController(app, FakeMail());
    await c.init();
    expect(c.connected, isFalse);
    expect(c.toConfirm.single.verdict, Verdict.noEvidence);
  });

  test('owner\'s case: masked UPI ID knocks off and stores the 8-digit bank ref', () async {
    await pending('euronetrecharge2@okpayaxis', 'Euronet', 600, _paidAt);
    final c = await connected(FakeMail([
      debit('m1', '600.00', '*********rge2@okpayaxis', 'Euronet Services India Pvt Ltd', _paidAt.add(const Duration(minutes: 1)), ref: '00296114'),
    ]));
    expect(app.pendingPayments, isEmpty);
    expect(app.entriesWithRef('00296114').single.pending, isFalse);
    expect(c.autoConfirmed, hasLength(1));
    expect(await repo.usedMailIds(['m1']), {'m1'});
  });

  test('₹50 twice: the mail that confirmed the first payment never confirms the second', () async {
    final mail = FakeMail([debit('m1', '50.00', 'tea@ybl', 'TEA STALL', _paidAt.add(const Duration(minutes: 1)), ref: '111111111111')]);
    await pending('tea@ybl', 'Tea Stall', 50, _paidAt);
    final c = await connected(mail);
    expect(app.pendingPayments, isEmpty);

    // Second ₹50 to the same stall 10 minutes later; its own mail hasn't arrived yet.
    now = DateTime(2026, 12, 19, 10, 15);
    final second = _paidAt.add(const Duration(minutes: 10));
    await pending('tea@ybl', 'Tea Stall', 50, second);
    await c.scan();
    expect(app.pendingPayments, hasLength(1), reason: 'm1 is used; it must not knock off the second payment');
    expect(c.toConfirm.single.verdict, Verdict.noEvidence);

    // Its mail arrives: now it is knocked off by m2.
    mail.mails.add(debit('m2', '50.00', 'tea@ybl', 'TEA STALL', second.add(const Duration(minutes: 2)), ref: '222222222222'));
    await c.scan();
    expect(app.pendingPayments, isEmpty);
    expect(app.entriesWithRef('222222222222'), hasLength(1));
  });

  test('split payment: matched on the full amount, shares confirmed with it', () async {
    await app.saveEntries(const [], [const Person(name: 'Ravi')]);
    await pending('hotel@icici', 'Saravana Bhavan', 1200, _paidAt, others: [SplitShare(app.people.single.id!, 40000)]);
    await connected(FakeMail([debit('m1', '1,200.00', 'hotel@icici', 'SARAVANA BHAVAN', _paidAt)]));
    expect(app.pendingPayments, isEmpty);
    expect(app.entriesWithRef('435212345678'), hasLength(2));
  });

  test('a failed mail is only suggested; the user removes the payment and the mail is used', () async {
    await pending('swiggy@icici', 'Swiggy', 180, _paidAt);
    final c = await connected(FakeMail([
      RawEmail(id: 'f', from: _hdfc, subject: 'UPI transaction failed', body: 'Your payment of Rs 180 to Swiggy has failed.', receivedAt: _paidAt),
    ]));
    expect(app.pendingPayments, hasLength(1), reason: 'never removed automatically');
    expect(c.toConfirm.single.verdict, Verdict.looksFailed);
    await c.markFailed(c.toConfirm.single);
    expect(app.pendingPayments, isEmpty);
    expect(await repo.usedMailIds(['f']), {'f'});
  });

  test('amount + time only: one tap confirms', () async {
    await pending('milk@okaxis', 'Santhi Milks', 50, _paidAt);
    final c = await connected(FakeMail([
      RawEmail(id: 'a', from: _hdfc, subject: 'Debit alert', body: 'INR 50.00 debited from A/c XX1234. UPI Ref 123456789012', receivedAt: _paidAt),
    ]));
    expect(c.toConfirm.single.verdict, Verdict.confirmPaid);
    await c.confirmPaid(c.toConfirm.single);
    expect(app.pendingPayments, isEmpty);
  });

  group('Unknown tab', () {
    test('a debit with no entry is tagged as an expense; the sender is learned', () async {
      final c = await connected(FakeMail([
        debit('u1', '299.00', 'jio@paytm', 'JIO PREPAID', DateTime(2026, 12, 18, 20), from: 'Alerts <alerts@newbank.bank.in>', ref: '999988887777'),
      ]));
      expect(c.unknown.single.messageId, 'u1');
      await c.tag(c.unknown.single, const AsExpense('Food & groceries'));
      expect(c.error, isNull);
      final e = app.entriesWithRef('999988887777').single;
      expect((e.kind, e.amountPaise, e.category, e.payee, e.note), (EntryKind.expense, 29900, 'Food & groceries', 'JIO PREPAID', 'From newbank mail'));
      expect(c.unknown, isEmpty);
      expect(await repo.mailSenders(), ['alerts@newbank.bank.in']);
      await c.scan();
      expect(c.unknown, isEmpty, reason: 'used mail never comes back');
    });

    test('a credit is tagged as income, or as a repayment from a new person', () async {
      final c = await connected(FakeMail([
        credit('s', '50,000.00', 'ACME PVT LTD', 'acme@icici', DateTime(2026, 12, 18, 9), ref: '100000000001'),
        credit('r', '400.00', 'RAVI KUMAR', 'ravi@okaxis', DateTime(2026, 12, 18, 21), ref: '100000000002'),
      ]));
      expect(c.unknown, hasLength(2));
      await c.tag(c.unknown.firstWhere((e) => e.messageId == 's'), const AsIncome('Salary'));
      await c.tag(c.unknown.single, const AsRepayment(personId: null, name: 'Ravi Kumar'));
      expect(app.entriesWithRef('100000000001').single.kind, EntryKind.income);
      final rep = app.entriesWithRef('100000000002').single;
      expect(rep.kind, EntryKind.repayment);
      expect(app.personById(rep.personId!)!.name, 'Ravi Kumar');
    });

    test('a debit cannot be tagged as income', () async {
      final c = await connected(FakeMail([debit('u1', '299.00', 'jio@paytm', 'JIO', DateTime(2026, 12, 18, 20))]));
      await c.tag(c.unknown.single, const AsIncome('Salary'));
      expect(c.error, contains('expense'));
      expect(c.unknown, hasLength(1));
    });

    test('ignore hides the mail for good; mails already logged by hand are not unknown', () async {
      final logged = DateTime(2026, 12, 18);
      await app.saveEntries([Entry(kind: EntryKind.expense, amountPaise: 29900, day: dayKey(logged), category: 'Food & groceries')], const []);
      final c = await connected(FakeMail([
        debit('hand', '299.00', 'jio@paytm', 'JIO', DateTime(logged.year, logged.month, logged.day, 12), ref: '300000000001'),
        debit('self', '5,000.00', 'me@okaxis', 'KAVI', DateTime(2026, 12, 18, 12), ref: '300000000002'),
      ]));
      expect(c.unknown.map((e) => e.messageId), ['self']);
      await c.ignore(c.unknown.single);
      await c.scan();
      expect(c.unknown, isEmpty);
    });

    test('only the last 7 days are listed', () async {
      final c = await connected(FakeMail([debit('old', '10.00', 'a@ybl', 'A', now.subtract(const Duration(days: 8)))]));
      expect(c.unknown, isEmpty);
    });

    test('a shop mail from an unknown sender without ref or UPI ID is ignored', () async {
      final c = await connected(FakeMail([
        RawEmail(id: 'shop', from: 'orders@shop.example', subject: 'Order placed', body: 'You paid ₹500 for your order.', receivedAt: now),
      ]));
      expect(c.unknown, isEmpty);
    });
  });

  group('3-month rule', () {
    test('ids before the floor are deleted, the floor moves, Gmail is never searched before it', () async {
      await repo.addUsedMails([UsedMail('aug', DateTime(2026, 8, 31)), UsedMail('sep', DateTime(2026, 9, 1))]);
      final mail = FakeMail();
      await connected(mail);
      expect(await repo.usedMailIds(['aug', 'sep']), {'sep'});
      expect(await repo.getInt(MailRetention.floorKey), DateTime(2026, 9).millisecondsSinceEpoch);
      expect(mail.windows.single.$1.isBefore(DateTime(2026, 9)), isFalse);

      now = DateTime(2027, 1, 1, 8);
      final c = ReconcileController(app, mail);
      await c.connect();
      expect(await repo.usedMailIds(['sep']), isEmpty, reason: 'September drops out on 1 Jan');
      expect(await repo.getInt(MailRetention.floorKey), DateTime(2026, 10).millisecondsSinceEpoch);
    });

    test('after a restore the floor is "now": old pending payments are not searched before it', () async {
      await pending('tea@ybl', 'Tea', 50, _paidAt);
      await repo.setInt(MailRetention.floorKey, now.subtract(const Duration(minutes: 10)).millisecondsSinceEpoch);
      final mail = FakeMail();
      await connected(mail);
      expect(mail.windows.single.$1, now.subtract(const Duration(minutes: 10)));
    });
  });

  group('review fixes (controller)', () {
    test('"It failed" on a success mail keeps the mail free: it shows on Unknown next time', () async {
      await pending('milk@okaxis', 'Santhi Milks', 50, _paidAt);
      final c = await connected(FakeMail([
        RawEmail(id: 'a', from: _hdfc, subject: 'Debit alert', body: 'INR 50.00 debited from A/c XX1234. UPI Ref 123456789012', receivedAt: _paidAt),
      ]));
      expect(c.toConfirm.single.verdict, Verdict.confirmPaid);
      expect(await c.markFailed(c.toConfirm.single), isTrue);
      expect(await repo.usedMailIds(['a']), isEmpty);
      now = now.add(const Duration(minutes: 5));
      await c.scan();
      expect(c.unknown.single.messageId, 'a');
    });

    test('a monthly bulk salary explains its credit mail', () async {
      final days = [for (var d = 1; d <= 31; d++) DateTime(2026, 12, d)];
      await app.saveEntries([
        for (final d in days)
          Entry(kind: EntryKind.income, amountPaise: d.day == 31 ? 3000000 - 30 * 96774 : 96774, day: dayKey(d), category: 'Salary', batchId: 77),
      ], const []);
      final c = await connected(FakeMail([credit('sal', '30,000.00', 'ACME PVT LTD', 'acme@icici', DateTime(2026, 12, 15, 9))]));
      expect(c.unknown, isEmpty);
    });

    test('an action tapped while a check runs says so and returns false', () async {
      final c = await connected(FakeMail());
      c.busy = true;
      expect(await c.ignore(PaymentEvidence(messageId: 'x', at: now, amountPaise: 100, sender: 's')), isFalse);
      expect(c.error, contains('Still checking'));
    });

    test('search windows: one per pending payment plus the last 7 days, merged, clipped', () {
      final p1 = PendingPayment(entryId: 1, totalPaise: 1, day: DateTime(2026, 11, 25), paidAt: DateTime(2026, 11, 25, 9));
      final p2 = PendingPayment(entryId: 2, totalPaise: 1, day: DateTime(2026, 11, 25), paidAt: DateTime(2026, 11, 25, 9, 20));
      final p3 = PendingPayment(entryId: 3, totalPaise: 1, day: DateTime(2026, 12, 15)); // day only, inside the 7 days
      final w = ReconcileController.searchWindows([p1, p2, p3], now, DateTime(2026, 11, 19));
      expect(w, [
        (DateTime(2026, 11, 25, 8, 58), DateTime(2026, 11, 25, 9, 50)),
        (now.subtract(const Duration(days: 7)), now),
      ]);
    });
  });

  test('GmailSource.listIds pages through results and stops at the cap', () async {
    final calls = <Uri>[];
    final client = MockClient((req) async {
      calls.add(req.url);
      final page = req.url.queryParameters['pageToken'];
      final ids = [for (var i = 0; i < 100; i++) {'id': '${page ?? 'p0'}-$i'}];
      return http.Response(jsonEncode({'messages': ids, 'nextPageToken': page == null ? 'p1' : page == 'p1' ? 'p2' : 'p3'}), 200);
    });
    final g = GmailSource(client: client, authHeaders: () async => {'Authorization': 'Bearer t'});
    final ids = await g.listIds(DateTime(2026, 12, 1), DateTime(2026, 12, 2), ['alerts@hdfcbank.bank.in'], max: 250);
    expect(ids, hasLength(250));
    expect(calls, hasLength(3));
    expect(calls.last.queryParameters['maxResults'], '50');
    expect(calls.first.queryParameters['q'], contains('from:alerts@hdfcbank.bank.in'));
  });

  test('a re-check downloads only mails not seen this session', () async {
    final mail = FakeMail([debit('u1', '299.00', 'jio@paytm', 'JIO', DateTime(2026, 12, 18, 20))]);
    final c = await connected(mail);
    await c.scan();
    expect(mail.gets, ['u1']);
  });

  test('onResume checks only when something is pending, and not twice within 2 minutes', () async {
    final mail = FakeMail();
    final c = await connected(mail);
    expect(mail.windows, hasLength(1));
    now = now.add(const Duration(minutes: 5));
    await c.onResume();
    expect(mail.windows, hasLength(1), reason: 'nothing pending');
    await pending('tea@ybl', 'Tea', 50, now);
    await c.onResume();
    await c.onResume();
    expect(mail.windows, hasLength(2));
  });

  test('expired access shows a reconnect message', () async {
    final mail = FakeMail()..failWith = const GmailNotConnected();
    final c = ReconcileController(app, mail);
    await c.connect();
    expect(c.error, contains('Connect again'));
    expect(c.busy, isFalse);
  });

  test('Gmail query: known senders OR alert wording, exact epoch window', () {
    final q = GmailSource.query(DateTime.fromMillisecondsSinceEpoch(1000000), DateTime.fromMillisecondsSinceEpoch(2000000),
        ['alerts@hdfcbank.bank.in']);
    expect(q, '{from:alerts@hdfcbank.bank.in debited credited} after:1000 before:2001 -category:promotions -category:social');
  });

  test('Gmail API message JSON decodes to text, sender and time', () {
    String b64(String s) => base64Url.encode(utf8.encode(s)).replaceAll('=', '');
    final raw = GmailSource.decodeMessage({
      'id': '18c',
      'internalDate': '${_paidAt.millisecondsSinceEpoch}',
      'payload': {
        'mimeType': 'multipart/alternative',
        'headers': [
          {'name': 'From', 'value': _hdfc},
          {'name': 'Subject', 'value': 'You have done a UPI txn'},
        ],
        'parts': [
          {'mimeType': 'text/html', 'body': {'data': b64('<p>Rs.50.00 is <b>debited</b>&nbsp;towards VPA milk@okaxis</p>')}},
        ],
      },
    });
    expect(raw.senderAddress, 'alerts@hdfcbank.bank.in');
    expect(raw.receivedAt, _paidAt);
    expect(raw.body, 'Rs.50.00 is debited towards VPA milk@okaxis');
    expect(const PaymentEmailParser().parse(raw)!.amountPaise, 5000);
  });

  testWidgets('Reconcile screen: confirm tab, then tag on the Unknown tab', (tester) async {
    await pending('milk@okaxis', 'Santhi Milks', 50, _paidAt);
    final c = ReconcileController(
        app,
        FakeMail([
          RawEmail(id: 'a', from: _hdfc, subject: 'Debit alert', body: 'INR 50.00 debited from A/c XX1234. UPI Ref 123456789012', receivedAt: _paidAt),
          debit('u1', '299.00', 'jio@paytm', 'JIO PREPAID', DateTime(2026, 12, 18, 20), ref: '999988887777'),
        ]));
    await tester.pumpWidget(MultiProvider(
      providers: [ChangeNotifierProvider.value(value: app), ChangeNotifierProvider.value(value: c)],
      child: const MaterialApp(home: ReconcileView()),
    ));
    expect(find.textContaining('Did it go through?'), findsOneWidget);
    await tester.tap(find.text('Connect Gmail'));
    await tester.pumpAndSettle();
    expect(find.text('Unknown (1)'), findsOneWidget);
    expect(find.textContaining('matches the amount and time'), findsOneWidget);
    await tester.tap(find.text('It was paid'));
    await tester.pumpAndSettle();
    expect(app.pendingPayments, isEmpty);
    expect(find.text('To confirm (0)'), findsOneWidget);

    await tester.tap(find.text('Unknown (1)'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Paid ₹299'), findsOneWidget);
    await tester.tap(find.text('Ignore'));
    await tester.pumpAndSettle();
    expect(find.text('Unknown (0)'), findsOneWidget);
    expect(find.text('Every bank mail has an entry.'), findsOneWidget);
  });
}
