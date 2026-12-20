import 'dart:convert';

import 'package:budget_tracker/controllers/app_controller.dart';
import 'package:budget_tracker/controllers/reconcile_controller.dart';
import 'package:budget_tracker/data/gmail_source.dart';
import 'package:budget_tracker/data/memory_repository.dart';
import 'package:budget_tracker/models/categories.dart';
import 'package:budget_tracker/models/entry.dart';
import 'package:budget_tracker/models/reconcile/payment_email.dart';
import 'package:budget_tracker/models/reconcile/reconciler.dart';
import 'package:budget_tracker/models/split.dart';
import 'package:budget_tracker/models/upi.dart';
import 'package:budget_tracker/views/reconcile_view.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

class FakeMail implements PaymentEmailSource {
  FakeMail(this.mails);
  final List<RawEmail> mails;
  String? _account;
  DateTime? askedFrom;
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
  Future<List<RawEmail>> fetch(DateTime from, DateTime to, {int max = 60}) async {
    if (failWith != null) throw failWith!;
    askedFrom = from;
    return mails.where((m) => !m.receivedAt.isBefore(from) && !m.receivedAt.isAfter(to)).toList();
  }
}

final _now = DateTime(2026, 12, 19, 10, 0);
final _paidAt = DateTime(2026, 12, 19, 9, 30);

RawEmail hdfc(String id, String rupees, String vpa, String name, DateTime at, {String ref = '435212345678'}) => RawEmail(
      id: id,
      from: 'alerts@bank.example',
      subject: 'You have done a UPI txn',
      body: 'Rs.$rupees has been debited from account **1234 to VPA $vpa $name on 19-12-26. '
          'Your UPI transaction reference number is $ref.',
      receivedAt: at,
    );

void main() {
  late MemoryRepository repo;
  late AppController app;

  setUp(() async {
    repo = MemoryRepository();
    await repo.addCategory('Food & groceries', Need.need);
    app = AppController(repo, clock: () => _now);
    await app.load();
  });

  // Saves a pending payment the way PayController does: ref = BT<µs> at pay time.
  Future<void> pending(String vpa, String name, int rupees, DateTime at, {List<SplitShare> others = const []}) => app.savePayment(
        payee: UpiPayee.manual(vpa, name),
        totalPaise: rupees * 100,
        category: 'Food & groceries',
        day: at,
        upiRef: 'BT${at.microsecondsSinceEpoch}',
        pending: true,
        others: others,
      );

  test('paid time comes from the BT ref', () async {
    await pending('milk@okaxis', 'Santhi Milks', 50, _paidAt);
    expect(ReconcileController.paidAtOf(app.pendingPayments.single), _paidAt);
  });

  test('without Gmail every pending payment waits for the user', () async {
    await pending('milk@okaxis', 'Santhi Milks', 50, _paidAt);
    final c = ReconcileController(app, FakeMail(const []));
    await c.init();
    expect(c.connected, isFalse);
    expect(c.open.single.verdict, Verdict.noEvidence);
  });

  test('connect + scan knocks off a sure match and stores the bank ref', () async {
    await pending('milk@okaxis', 'Santhi Milks', 50, _paidAt);
    await pending('tea@ybl', 'Tea Stall', 20, _paidAt.add(const Duration(minutes: 5)));
    final mail = FakeMail([hdfc('a', '50.00', 'milk@okaxis', 'SANTHI MILKS', _paidAt.add(const Duration(minutes: 2)))]);
    final c = ReconcileController(app, mail);
    await c.connect();

    expect(c.error, isNull);
    expect(c.autoConfirmed.single.payment.payee, 'Santhi Milks');
    expect(app.pendingPayments.single.payee, 'Tea Stall', reason: 'the unmatched one stays pending');
    expect(app.entriesWithRef('435212345678').single.pending, isFalse);
    expect(c.open.single.verdict, Verdict.noEvidence);
    expect(mail.askedFrom, _paidAt.subtract(Reconciler.before), reason: 'search starts just before the oldest payment');
  });

  test('split payment: full amount matched, shares confirmed with it', () async {
    await app.saveEntries(const [], [const Person(name: 'Ravi')]);
    final ravi = app.people.single.id!;
    await pending('hotel@icici', 'Saravana Bhavan', 1200, _paidAt, others: [SplitShare(ravi, 40000)]);
    final c = ReconcileController(app, FakeMail([hdfc('a', '1,200.00', 'hotel@icici', 'SARAVANA BHAVAN', _paidAt)]));
    await c.connect();
    expect(app.pendingPayments, isEmpty);
    expect(app.entriesWithRef('435212345678').length, 2, reason: 'expense + Ravi\'s share');
  });

  test('a failed mail is only suggested; user removes the payment', () async {
    await pending('swiggy@icici', 'Swiggy', 180, _paidAt);
    final c = ReconcileController(
        app,
        FakeMail([
          RawEmail(id: 'f', from: 'x', subject: 'UPI transaction failed', body: 'Your payment of Rs 180 to Swiggy has failed.', receivedAt: _paidAt),
        ]));
    await c.connect();
    expect(app.pendingPayments, hasLength(1), reason: 'never removed automatically');
    final r = c.open.single;
    expect(r.verdict, Verdict.looksFailed);
    await c.markFailed(r);
    expect(app.pendingPayments, isEmpty);
    expect(c.open, isEmpty);
  });

  test('amount + time only: one tap confirms', () async {
    await pending('milk@okaxis', 'Santhi Milks', 50, _paidAt);
    final c = ReconcileController(
        app, FakeMail([RawEmail(id: 'a', from: 'x', subject: 'Debit alert', body: 'INR 50.00 debited from A/c XX1234.', receivedAt: _paidAt)]));
    await c.connect();
    expect(c.open.single.verdict, Verdict.confirmPaid);
    await c.confirmPaid(c.open.single);
    expect(app.pendingPayments, isEmpty);
  });

  test('expired access shows a reconnect message', () async {
    await pending('milk@okaxis', 'Santhi Milks', 50, _paidAt);
    final mail = FakeMail(const [])..failWith = const GmailNotConnected();
    final c = ReconcileController(app, mail);
    await c.connect();
    expect(c.error, contains('Connect again'));
    expect(c.busy, isFalse);
  });

  test('Gmail API message JSON decodes to text, sender and time', () {
    String b64(String s) => base64Url.encode(utf8.encode(s)).replaceAll('=', '');
    final raw = GmailSource.decodeMessage({
      'id': '18c',
      'internalDate': '${_paidAt.millisecondsSinceEpoch}',
      'payload': {
        'mimeType': 'multipart/alternative',
        'headers': [
          {'name': 'From', 'value': 'HDFC Bank <alerts@hdfcbank.net>'},
          {'name': 'Subject', 'value': 'You have done a UPI txn'},
        ],
        'parts': [
          {'mimeType': 'text/html', 'body': {'data': b64('<p>Rs.50.00 has been <b>debited</b>&nbsp;to VPA milk@okaxis</p>')}},
        ],
      },
    });
    expect(raw.from, contains('hdfcbank'));
    expect(raw.receivedAt, _paidAt);
    expect(raw.body, 'Rs.50.00 has been debited to VPA milk@okaxis');
    expect(const PaymentEmailParser().parse(raw)!.amountPaise, 5000);
  });

  testWidgets('Reconcile screen: connect, see the suggestion, confirm it', (tester) async {
    await pending('milk@okaxis', 'Santhi Milks', 50, _paidAt);
    final c = ReconcileController(
        app, FakeMail([RawEmail(id: 'a', from: 'x', subject: 'Debit alert', body: 'INR 50.00 debited from A/c XX1234.', receivedAt: _paidAt)]));
    await tester.pumpWidget(MultiProvider(
      providers: [ChangeNotifierProvider.value(value: app), ChangeNotifierProvider.value(value: c)],
      child: const MaterialApp(home: ReconcileView()),
    ));
    expect(find.textContaining('Did it go through?'), findsOneWidget);
    await tester.tap(find.text('Connect Gmail'));
    await tester.pumpAndSettle();
    expect(find.text('kavi@example.com'), findsOneWidget);
    expect(find.textContaining('A payment mail matches'), findsOneWidget);
    await tester.tap(find.text('It was paid'));
    await tester.pumpAndSettle();
    expect(app.pendingPayments, isEmpty);
    expect(find.text('No payments waiting for confirmation.'), findsOneWidget);
  });
}
