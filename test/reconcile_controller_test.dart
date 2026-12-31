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
import 'package:budget_tracker/views/bank_mail_settings_view.dart';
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
  /// Google still holds the Gmail grant (a silent restore works).
  bool grant = true;
  String? restoredWith;
  int restores = 0;
  int failRestores = 0; // the next N restores throw (no network)
  @override
  Future<void> restore({String? account}) async {
    restores++;
    restoredWith = account;
    _account = null;
    if (failRestores > 0) {
      failRestores--;
      throw Exception('offline');
    }
    if (grant && account != null) _account = account;
  }

  @override
  Future<void> connect() async => _account = 'kavi@example.com';
  @override
  Future<void> disconnect() async {
    _account = null;
    grant = false; // Google revokes the grant
  }
  @override
  Future<List<String>> listIds(DateTime from, DateTime to, List<String> senders, {int max = 300}) async {
    if (failWith != null) throw failWith!;
    windows.add((from, to));
    return [for (final m in mails.reversed) if (!m.receivedAt.isBefore(from) && !m.receivedAt.isAfter(to)) m.id].take(max).toList();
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

  /// Sync on (HDFC sender, "Sync from" = 7 days ago), Gmail connected, first sync done.
  Future<ReconcileController> connected(FakeMail mail, {List<String> self = const []}) async {
    final c = ReconcileController(app, mail);
    await c.init();
    if (self.isNotEmpty) await repo.setMailList(MailList.self, self);
    await c.init();
    expect(await c.setEnabled(true), isTrue);
    await c.connect();
    expect(c.error, isNull);
    return c;
  }

  group('stays connected (no sign-in sheet on reopen)', () {
    test('connect remembers the address; a reopen restores it silently', () async {
      final mail = FakeMail();
      await connected(mail);
      expect(await repo.mailList(MailList.account), ['kavi@example.com']);
      final reopened = FakeMail();
      final c2 = ReconcileController(app, reopened);
      await c2.init();
      expect(reopened.restoredWith, 'kavi@example.com');
      expect(c2.connected, isTrue);
      expect(c2.account, 'kavi@example.com');
    });

    test('Google no longer holds the grant: shown as not connected, nothing forgotten', () async {
      await connected(FakeMail());
      final reopened = FakeMail()..grant = false;
      final c2 = ReconcileController(app, reopened);
      await c2.init();
      expect(c2.connected, isFalse);
      expect(await repo.mailList(MailList.account), ['kavi@example.com'], reason: 'Reconnect reuses it');
    });

    test('after disconnect, a reopen stays disconnected even if Google still held a grant', () async {
      final c = await connected(FakeMail());
      await c.disconnect();
      final reopened = FakeMail(); // grant still true: restore must not connect without a saved address
      final c2 = ReconcileController(app, reopened);
      await c2.init();
      expect(reopened.restoredWith, isNull);
      expect(c2.connected, isFalse);
    });

    test('a restore that fails at open is tried again on the next resume', () async {
      await connected(FakeMail());
      final reopened = FakeMail()..failRestores = 2; // at open, and the retry right after
      final c2 = ReconcileController(app, reopened);
      await c2.init();
      expect(c2.connected, isFalse);
      expect(c2.needsReconnect, isTrue);
      await c2.onResume();
      expect(c2.connected, isTrue, reason: 'retried silently with the saved address');
      expect(c2.needsReconnect, isFalse);
    });

    test('connected before 1.13 (no saved address): asks to reconnect', () async {
      await app.repo.setInt(MailSettings.enabled, 1);
      final c2 = ReconcileController(app, FakeMail());
      await c2.init();
      expect(c2.needsReconnect, isTrue);
    });

    test('sync off: never asks to reconnect', () async {
      final c2 = ReconcileController(app, FakeMail());
      await c2.init();
      expect(c2.needsReconnect, isFalse);
    });

    test('disconnect forgets the address', () async {
      final c = await connected(FakeMail());
      await c.disconnect();
      expect(await repo.mailList(MailList.account), isEmpty);
    });

    test('opening the app syncs when a payment is waiting', () async {
      await connected(FakeMail());
      await pending('hotel@icici', 'Saravana Bhavan', 1200, _paidAt);
      now = _paidAt.add(const Duration(minutes: 10));
      final reopened = FakeMail([debit('m1', '1,200.00', 'hotel@icici', 'SARAVANA BHAVAN', _paidAt.add(const Duration(minutes: 1)))]);
      final c2 = ReconcileController(app, reopened);
      await c2.init();
      expect(reopened.windows, isNotEmpty, reason: 'synced on open');
      expect(c2.autoConfirmed, hasLength(1));
    });

    test('opening the app with nothing waiting does not read Gmail', () async {
      await connected(FakeMail());
      final reopened = FakeMail();
      final c2 = ReconcileController(app, reopened);
      await c2.init();
      expect(reopened.windows, isEmpty);
    });
  });

  group('paid you back', () {
    Future<int> raviOwes(int rupees) async {
      await repo.saveEntries([Entry(kind: EntryKind.lent, amountPaise: rupees * 100, day: dayKey(DateTime(2026, 12, 1)), personId: -1)],
          newPeople: const [Person(name: 'Ravi Kumar')]);
      await app.load();
      return app.ledger.balances.single.person.id!;
    }

    test('a money-in mail from someone who owes you is suggested; Yes records a repayment, not income', () async {
      final id = await raviOwes(1500);
      final mail = FakeMail([credit('c1', '500.00', 'RAVI KUMAR', 'ravi@okaxis', _paidAt.subtract(const Duration(hours: 2)))]);
      final c = await connected(mail);
      expect(c.paidBack, hasLength(1));
      final p = c.paidBack.single;
      expect((p.who.person.id, p.amountPaise), (id, 50000));
      expect(await c.confirmPaidBack(p), isTrue);
      expect(app.ledger.balances.single.owesYou, 100000);
      expect(c.unknownEntries, isEmpty);
      expect(c.paidBack, isEmpty);
      final entries = await repo.entriesBetween(dayKey(DateTime(2026, 12, 1)), dayKey(DateTime(2026, 12, 31)));
      expect(entries.where((e) => e.kind == EntryKind.income), isEmpty, reason: 'a repayment is never income');
    });

    test('a mail from the last hour is suggested too', () async {
      await raviOwes(1500);
      final c = await connected(FakeMail([credit('c1', '500.00', 'RAVI KUMAR', 'ravi@okaxis', _paidAt)]));
      expect(c.paidBack, hasLength(1));
      expect(await c.confirmPaidBack(c.paidBack.single), isTrue);
      expect(app.ledger.balances.single.owesYou, 100000);
      expect(c.newMails, isEmpty);
    });

    test('Not this: hidden from To confirm, stays in Unknown to tag', () async {
      await raviOwes(1500);
      final c = await connected(FakeMail([credit('c1', '500.00', 'RAVI KUMAR', 'ravi@okaxis', _paidAt.subtract(const Duration(hours: 2)))]));
      c.notPaidBack(c.paidBack.single);
      expect(c.paidBack, isEmpty);
      expect(c.unknownEntries, hasLength(1));
    });

    testWidgets('the card in To confirm records it with one tap, and it is not shown twice', (tester) async {
      late ReconcileController c;
      await tester.runAsync(() async {
        await raviOwes(1500);
        c = await connected(FakeMail([credit('c1', '500.00', 'RAVI KUMAR', 'ravi@okaxis', _paidAt.subtract(const Duration(hours: 2)))]));
      });
      await tester.pumpWidget(MultiProvider(
        providers: [ChangeNotifierProvider.value(value: app), ChangeNotifierProvider.value(value: c)],
        child: const MaterialApp(home: ReconcileView()),
      ));
      await tester.pumpAndSettle();
      expect(find.text('Ravi Kumar paid you ₹500'), findsOneWidget);
      expect(find.textContaining('Ravi owes you ₹1,500. After this: ₹1,000.'), findsOneWidget);
      expect(find.text('Unknown (0)'), findsOneWidget, reason: 'offered once, not also in Unknown');
      await tester.runAsync(() async {
        await tester.tap(find.text('Yes, record repayment'));
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await tester.pumpAndSettle();
      expect(app.ledger.balances.single.owesYou, 100000);
      expect(find.text('Ravi Kumar paid you ₹500'), findsNothing);
    });

    test('two mails never offer more than the person owes', () async {
      await raviOwes(500);
      final c = await connected(FakeMail([
        credit('c1', '500.00', 'RAVI KUMAR', 'ravi@okaxis', _paidAt.subtract(const Duration(hours: 3)), ref: '830200000011'),
        credit('c2', '500.00', 'RAVI KUMAR', 'ravi@okaxis', _paidAt.subtract(const Duration(hours: 2)), ref: '830200000012'),
      ]));
      expect(c.paidBack, hasLength(1));
    });

    test('the second card shows what is left after the first', () async {
      await raviOwes(1500);
      final c = await connected(FakeMail([
        credit('c1', '500.00', 'RAVI KUMAR', 'ravi@okaxis', _paidAt.subtract(const Duration(hours: 3)), ref: '830200000021'),
        credit('c2', '500.00', 'RAVI KUMAR', 'ravi@okaxis', _paidAt.subtract(const Duration(hours: 2)), ref: '830200000022'),
      ]));
      final owes = [for (final p in c.paidBack) p.who.owesYou]..sort();
      expect(owes, [100000, 150000]);
    });

    test('money out is never a repayment suggestion', () async {
      await raviOwes(1500);
      final c = await connected(FakeMail([debit('d1', '500.00', 'ravi@okaxis', 'RAVI KUMAR', _paidAt.subtract(const Duration(hours: 2)))]));
      expect(c.paidBack, isEmpty);
    });
  });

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

  group('Unknown: saved as "Unknown" after the grace hour, then re-tagged', () {
    final old = DateTime(2026, 12, 18, 20); // > 1 hour before "now"

    test('an old unknown debit is saved as an Unknown expense with the mail\'s details', () async {
      final c = await connected(FakeMail([debit('u1', '299.00', 'jio@paytm', 'JIO PREPAID', old, ref: '999988887777')]));
      final e = app.entriesWithRef('999988887777').single;
      expect((e.kind, e.amountPaise, e.category, e.payee, e.vpa, e.note),
          (EntryKind.expense, 29900, Categories.unknown, 'JIO PREPAID', 'jio@paytm', 'From hdfcbank mail'));
      expect(app.categoryNamed(Categories.unknown)!.kind, Need.want);
      expect(c.unknownEntries.single.id, e.id);
      expect(c.newMails, isEmpty);
      expect(c.lastResult!.saved, 1);
      await c.scan();
      expect(app.entriesWithRef('999988887777'), hasLength(1), reason: 'never saved twice');
    });

    test('a mail inside the grace hour is "New", not saved; logging it by hand makes it drop off', () async {
      final c = await connected(FakeMail([debit('n1', '299.00', 'jio@paytm', 'JIO', now.subtract(const Duration(minutes: 20)))]));
      expect(c.newMails.single.messageId, 'n1');
      expect(c.unknownEntries, isEmpty);
      await app.saveEntries([Entry(kind: EntryKind.expense, amountPaise: 29900, day: dayKey(now), category: 'Food & groceries')], const []);
      now = now.add(const Duration(hours: 2));
      await c.scan();
      expect(c.newMails, isEmpty);
      expect(c.unknownEntries, isEmpty, reason: 'the hand-logged entry explains it');
    });

    test('a "New" mail can be tagged straight away, or ignored for good', () async {
      final c = await connected(FakeMail([
        debit('n1', '299.00', 'jio@paytm', 'JIO', now.subtract(const Duration(minutes: 20)), ref: '400000000001'),
        debit('n2', '80.00', 'tea@ybl', 'TEA', now.subtract(const Duration(minutes: 10)), ref: '400000000002'),
      ]));
      expect(await c.tagNew(c.newMails.firstWhere((m) => m.messageId == 'n1'), const AsExpense('Food & groceries')), isTrue);
      expect(app.entriesWithRef('400000000001').single.category, 'Food & groceries');
      await c.ignoreNew(c.newMails.single);
      now = now.add(const Duration(hours: 2));
      await c.scan();
      expect(c.unknownCount, 0);
      expect(app.entriesWithRef('400000000002'), isEmpty);
    });

    test('Unknown income is re-tagged to a source, or to a repayment from a new person', () async {
      final c = await connected(FakeMail([
        credit('s', '50,000.00', 'ACME PVT LTD', 'acme@icici', old, ref: '100000000001'),
        credit('r', '400.00', 'RAVI KUMAR', 'ravi@okaxis', old, ref: '100000000002'),
      ]));
      expect(c.unknownEntries.map((e) => e.kind), everyElement(EntryKind.income));
      expect(await c.retag(c.unknownEntries.firstWhere((e) => e.upiRef == '100000000001'), const AsIncome('Salary')), isTrue);
      expect(await c.retag(c.unknownEntries.single, const AsRepayment(personId: null, name: 'Ravi Kumar')), isTrue);
      expect(app.entriesWithRef('100000000001').single.category, 'Salary');
      final rep = app.entriesWithRef('100000000002').single;
      expect((rep.kind, rep.category), (EntryKind.repayment, null));
      expect(app.personById(rep.personId!)!.name, 'Ravi Kumar');
      expect(c.unknownEntries, isEmpty);
    });

    test('Unknown expense re-tag keeps the same entry; wrong direction is refused; delete stays deleted', () async {
      final c = await connected(FakeMail([debit('u1', '299.00', 'jio@paytm', 'JIO', old, ref: '500000000001')]));
      final e = c.unknownEntries.single;
      expect(await c.retag(e, const AsIncome('Salary')), isFalse);
      expect(c.error, contains('expense'));
      expect(await c.retag(e, const AsExpense('Food & groceries')), isTrue);
      expect(app.entriesWithRef('500000000001').single.id, e.id);
      final c2 = await connected(FakeMail([debit('u2', '5,000.00', 'me@okaxis', 'KAVI', old, ref: '500000000002')]));
      await c2.deleteUnknown(c2.unknownEntries.single);
      await c2.scan();
      expect(app.entriesWithRef('500000000002'), isEmpty, reason: 'the mail is used: never comes back');
    });

    test('self transfers are skipped by name or masked UPI ID, and never come back', () async {
      final c = await connected(
        FakeMail([
          credit('self1', '12,600.00', 'KAVIRAJ P.R', '******7344@ptyes', old, ref: '223232094591'),
          debit('self2', '1,000.00', '*********7344@ptyes', 'Own account', old, ref: '223232094592'),
          debit('shop', '594.00', '*********line@axl', 'ZEPTO MARKETPLACE PRIVATE LIMITED', old, ref: '634509257279'),
        ]),
        self: ['Kaviraj P.R', 'kavi7344@ptyes'],
      );
      expect(c.unknownEntries.map((e) => e.payee), ['ZEPTO MARKETPLACE PRIVATE LIMITED']);
      expect(c.lastResult!.selfSkipped, 2);
      expect(await repo.usedMailIds(['self1', 'self2']), {'self1', 'self2'});
    });

    test('mails already logged by hand are not unknown', () async {
      final logged = DateTime(2026, 12, 18);
      await app.saveEntries([Entry(kind: EntryKind.expense, amountPaise: 29900, day: dayKey(logged), category: 'Food & groceries')], const []);
      final c = await connected(FakeMail([debit('hand', '299.00', 'jio@paytm', 'JIO', DateTime(2026, 12, 18, 12), ref: '300000000001')]));
      expect(c.unknownCount, 0);
    });

    test('non-payment mails from the sender are downloaded once, then never again', () async {
      final mail = FakeMail([RawEmail(id: 'notice', from: _hdfc, subject: 'Your nominee details', body: 'Please update.', receivedAt: old)]);
      final c = await connected(mail);
      expect(await repo.usedMailIds(['notice']), {'notice'});
      c.disconnect();
      await c.connect();
      expect(mail.gets, ['notice'], reason: 'used ids are skipped even after the session cache is cleared');
    });
  });

  group('settings', () {
    test('first switch-on fills the HDFC sender and "Sync from" = 7 days ago; off stops syncing', () async {
      final mail = FakeMail();
      final c = ReconcileController(app, mail);
      await c.init();
      expect(c.enabled, isFalse);
      expect(c.senders, isEmpty);
      expect(c.syncFrom, isNull);
      await c.setEnabled(true);
      expect(c.senders, ['alerts@hdfcbank.bank.in']);
      expect(c.syncFrom, DateTime(2026, 12, 12));
      await c.setEnabled(false);
      await c.connect();
      expect(mail.windows, isEmpty, reason: 'off: connecting does not sync');
      expect(await c.scan(), isFalse);
      expect(c.error, contains('off'));
    });

    test('senders: comma separated; a bad part is refused and nothing changes', () async {
      final c = await connected(FakeMail());
      expect(await c.saveSenders('alerts@hdfcbank.bank.in, oops'), isFalse);
      expect(c.error, contains('oops'));
      expect(await c.saveSenders(' ALERTS@hdfcbank.bank.in , alerts@axis.bank.in '), isTrue);
      expect(await repo.mailList(MailList.senders), ['alerts@axis.bank.in', 'alerts@hdfcbank.bank.in']);
      expect(await c.saveSenders(' , '), isFalse);
    });

    test('settings survive a restart (new controller reads them back), including last sync', () async {
      final c = await connected(FakeMail());
      await c.saveSelf('Kaviraj P.R');
      await c.setSyncFrom(DateTime(2026, 12, 1));
      final again = ReconcileController(app, FakeMail());
      await again.init();
      expect((again.enabled, again.syncFrom, again.lastSync), (true, DateTime(2026, 12, 1), now));
      expect(again.senders, ['alerts@hdfcbank.bank.in']);
      expect(again.self, ['kaviraj p.r']);
    });

    test('"Sync from" is clamped to the 3-month floor and to today; nothing before it is read', () async {
      final mail = FakeMail();
      final c = await connected(mail);
      await c.setSyncFrom(DateTime(2026, 1, 1));
      expect(c.syncFrom, DateTime(2026, 9));
      await c.setSyncFrom(DateTime(2027, 1, 1));
      expect(c.syncFrom, DateTime(2026, 12, 19));
      await c.setSyncFrom(DateTime(2026, 12, 15));
      mail.windows.clear();
      await c.scan();
      expect(mail.windows.every((w) => !w.$1.isBefore(DateTime(2026, 12, 15))), isTrue);
    });

    test('later syncs read only new mail; moving "Sync from" earlier reads back to it once', () async {
      final mail = FakeMail();
      final c = await connected(mail);
      expect(mail.windows.first.$1, DateTime(2026, 12, 12));
      now = now.add(const Duration(days: 2));
      mail.windows.clear();
      await c.scan();
      expect(mail.windows.single.$1, DateTime(2026, 12, 18, 10), reason: 'last sync − 1 day overlap');
      await c.setSyncFrom(DateTime(2026, 12, 1));
      mail.windows.clear();
      await c.scan();
      expect(mail.windows.first.$1, DateTime(2026, 12, 1));
      expect(mail.windows, hasLength(3), reason: '1 Dec → 21 Dec in 7-day pieces');
    });
  });

  group('3-month rule', () {
    test('ids before the floor are deleted, the floor moves, Gmail is never searched before it', () async {
      await repo.addUsedMails([UsedMail('aug', DateTime(2026, 8, 31)), UsedMail('sep', DateTime(2026, 9, 1))]);
      final mail = FakeMail();
      await connected(mail);
      expect(await repo.usedMailIds(['aug', 'sep']), {'sep'});
      expect(await repo.getInt(MailRetention.floorKey), DateTime(2026, 9).millisecondsSinceEpoch);
      expect(mail.windows.every((w) => !w.$1.isBefore(DateTime(2026, 9))), isTrue);

      now = DateTime(2027, 1, 1, 8);
      final c = ReconcileController(app, mail);
      await c.init();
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
    test('"It failed" on a success mail saves that debit as Unknown right away (the next sync may not read it)', () async {
      await pending('milk@okaxis', 'Santhi Milks', 50, _paidAt);
      final c = await connected(FakeMail([
        RawEmail(id: 'a', from: _hdfc, subject: 'Debit alert', body: 'INR 50.00 debited from A/c XX1234. UPI Ref 123456789012', receivedAt: _paidAt),
      ]));
      expect(c.toConfirm.single.verdict, Verdict.confirmPaid);
      expect(await c.markFailed(c.toConfirm.single), isTrue);
      expect(c.toConfirm, isEmpty);
      expect(await repo.usedMailIds(['a']), {'a'});
      expect(c.unknownEntries.single.amountPaise, 5000);
      now = now.add(const Duration(hours: 2));
      await c.scan();
      expect(c.unknownEntries, hasLength(1), reason: 'never saved twice');
    });

    test('a monthly bulk salary explains its credit mail', () async {
      final days = [for (var d = 1; d <= 31; d++) DateTime(2026, 12, d)];
      await app.saveEntries([
        for (final d in days)
          Entry(kind: EntryKind.income, amountPaise: d.day == 31 ? 3000000 - 30 * 96774 : 96774, day: dayKey(d), category: 'Salary', batchId: 77),
      ], const []);
      final c = await connected(FakeMail([credit('sal', '30,000.00', 'ACME PVT LTD', 'acme@icici', DateTime(2026, 12, 15, 9))]));
      expect(c.unknownCount, 0);
    });

    test('an action tapped while a check runs says so and returns false', () async {
      final c = await connected(FakeMail());
      c.busy = true;
      expect(await c.ignoreNew(PaymentEvidence(messageId: 'x', at: now, amountPaise: 100, sender: 's')), isFalse);
      expect(c.error, contains('Still syncing'));
    });

    test('search windows: one per pending payment plus the Unknown window, merged, clipped', () {
      final p1 = PendingPayment(entryId: 1, totalPaise: 1, day: DateTime(2026, 11, 25), paidAt: DateTime(2026, 11, 25, 9));
      final p2 = PendingPayment(entryId: 2, totalPaise: 1, day: DateTime(2026, 11, 25), paidAt: DateTime(2026, 11, 25, 9, 20));
      final p3 = PendingPayment(entryId: 3, totalPaise: 1, day: DateTime(2026, 12, 15)); // day only, inside the 7 days
      final w = ReconcileController.searchWindows([p1, p2, p3], now, DateTime(2026, 11, 19), now.subtract(const Duration(days: 3)));
      expect(w, [
        (DateTime(2026, 11, 25, 8, 58), DateTime(2026, 11, 27)), // to the end of the next day: late mails
        (DateTime(2026, 12, 15), now), // the day-only payment merges with the Unknown window
      ]);
    });

    test('a mail later than +30 min is suggested for the pending payment, never saved as Unknown', () async {
      await pending('tea@ybl', 'Tea', 50, _paidAt);
      now = DateTime(2026, 12, 19, 13);
      final c = await connected(FakeMail([debit('late', '50.00', 'tea@ybl', 'TEA STALL', _paidAt.add(const Duration(minutes: 70)))]));
      expect(c.toConfirm.single.verdict, Verdict.confirmPaid);
      expect(c.toConfirm.single.evidence!.messageId, 'late');
      expect(c.unknownCount, 0);
      expect(await repo.usedMailIds(['late']), isEmpty);
      expect(await c.confirmPaid(c.toConfirm.single), isTrue);
      expect(app.pendingPayments, isEmpty);
      expect(await repo.usedMailIds(['late']), {'late'});
    });

    test('a pending payment of another month is seen while an old month is on screen', () async {
      await pending('tea@ybl', 'Tea', 50, _paidAt);
      await app.showMonthOf(DateTime(2026, 6, 1));
      expect(app.pendingPayments, isEmpty, reason: 'the screen shows June');
      final c = await connected(FakeMail([debit('a', '50.00', 'tea@ybl', 'TEA STALL', _paidAt.add(const Duration(minutes: 1)))]));
      expect(c.autoConfirmed.single.evidence!.messageId, 'a');
      expect(c.unknownCount, 0);
    });

    test('a saved entry explains one mail only, ever: the mail is used and its ref stamped', () async {
      await app.saveEntries([Entry(kind: EntryKind.expense, amountPaise: 5000, day: dayKey(DateTime(2026, 12, 18)), category: 'Food & groceries')], const []);
      final mail = FakeMail([debit('m1', '50.00', 'shop@ybl', 'SHOP', DateTime(2026, 12, 18, 8), ref: '111111111111')]);
      final c = await connected(mail);
      expect(c.unknownCount, 0);
      expect(await repo.usedMailIds(['m1']), {'m1'});
      final e = (await repo.entriesBetween(dayKey(DateTime(2026, 12, 18)), dayKey(DateTime(2026, 12, 18)))).single;
      expect(e.upiRef, '111111111111');
      // A second ₹50 the next morning is a new debit, not "explained" by the same entry.
      mail.mails.add(debit('m2', '50.00', 'shop@ybl', 'SHOP', DateTime(2026, 12, 19, 8), ref: '222222222222'));
      now = DateTime(2026, 12, 19, 10, 5);
      await c.scan();
      expect(c.unknownEntries.single.upiRef, '222222222222');
    });

    test('adding a sender or disconnecting reads again from "Sync from"', () async {
      final mail = FakeMail();
      final c = await connected(mail);
      now = now.add(const Duration(hours: 3));
      mail.windows.clear();
      await c.scan();
      expect(mail.windows.first.$1, isNot(c.syncFromShown), reason: 'only since the last sync');
      expect(await c.saveSenders('alerts@hdfcbank.bank.in, alerts@axis.bank.in'), isTrue);
      now = now.add(const Duration(hours: 3));
      mail.windows.clear();
      await c.scan();
      expect(mail.windows.first.$1, c.syncFromShown);
    });

    test('a window that fills the result cap is split, so no mail is dropped', () async {
      final mail = FakeMail([
        for (var i = 0; i < ReconcileController.listCap + 5; i++)
          RawEmail(id: 'n$i', from: _hdfc, subject: 'Offer', body: 'Hello', receivedAt: now.subtract(Duration(minutes: 10 + i))),
      ]);
      await connected(mail);
      expect(mail.gets.toSet(), hasLength(ReconcileController.listCap + 5));
    });

    test('"Sync from" behind the floor is shown (and used) as the floor', () async {
      final c = await connected(FakeMail());
      await repo.setInt(MailSettings.syncFrom, DateTime(2026, 9, 1).millisecondsSinceEpoch);
      now = DateTime(2027, 1, 5, 10);
      await c.init();
      expect(c.syncFromShown, DateTime(2026, 10));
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
    final first = mail.windows.length;
    expect(first, greaterThan(0));
    now = now.add(const Duration(minutes: 5));
    await c.onResume();
    expect(mail.windows, hasLength(first), reason: 'nothing pending');
    await pending('tea@ybl', 'Tea', 50, now);
    await c.onResume();
    final afterOne = mail.windows.length;
    expect(afterOne, greaterThan(first));
    expect(c.lastSync, now);
    await c.onResume();
    expect(mail.windows, hasLength(afterOne), reason: 'not twice within 2 minutes');
  });

  test('expired access shows a reconnect message', () async {
    final mail = FakeMail()..failWith = const GmailNotConnected();
    final c = ReconcileController(app, mail);
    await c.init();
    await c.setEnabled(true);
    await c.connect();
    expect(c.error, contains('Connect again'));
    expect(c.busy, isFalse);
  });

  test('Gmail query: only the configured senders, exact epoch window', () {
    final q = GmailSource.query(DateTime.fromMillisecondsSinceEpoch(1000000), DateTime.fromMillisecondsSinceEpoch(2000000),
        ['alerts@hdfcbank.bank.in', 'alerts@axis.bank.in']);
    expect(q, '{from:alerts@hdfcbank.bank.in from:alerts@axis.bank.in} after:1000 before:2001');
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

  testWidgets('Reconcile screen: confirm tab, then delete on the Unknown tab', (tester) async {
    await pending('milk@okaxis', 'Santhi Milks', 50, _paidAt);
    final c = ReconcileController(
        app,
        FakeMail([
          RawEmail(id: 'a', from: _hdfc, subject: 'Debit alert', body: 'INR 50.00 debited from A/c XX1234. UPI Ref 123456789012', receivedAt: _paidAt),
          debit('u1', '299.00', 'jio@paytm', 'JIO PREPAID', DateTime(2026, 12, 18, 20), ref: '999988887777'),
        ]));
    await c.init();
    await c.setEnabled(true);
    await tester.pumpWidget(MultiProvider(
      providers: [ChangeNotifierProvider.value(value: app), ChangeNotifierProvider.value(value: c)],
      child: const MaterialApp(home: ReconcileView()),
    ));
    expect(find.textContaining('Did it go through?'), findsOneWidget);
    expect(find.textContaining('Connect Gmail'), findsOneWidget);
    await c.connect();
    await tester.pumpAndSettle();
    expect(find.textContaining('Last synced 19 Dec'), findsOneWidget);
    expect(find.text('Unknown (1)'), findsOneWidget);
    expect(find.textContaining('matches the amount and time'), findsOneWidget);
    await tester.tap(find.text('It was paid'));
    await tester.pumpAndSettle();
    expect(app.pendingPayments, isEmpty);
    expect(find.text('To confirm (0)'), findsOneWidget);

    await tester.tap(find.text('Unknown (1)'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Paid ₹299'), findsOneWidget);
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(find.text('Unknown (0)'), findsOneWidget);
    expect(find.text('Nothing to tag.'), findsOneWidget);
  });

  testWidgets('Bank mail sync settings page: switch on, senders shown, last sync visible', (tester) async {
    final c = ReconcileController(app, FakeMail());
    await c.init();
    await tester.pumpWidget(MultiProvider(
      providers: [ChangeNotifierProvider.value(value: app), ChangeNotifierProvider.value(value: c)],
      child: const MaterialApp(home: BankMailSettingsView()),
    ));
    expect(find.text('Sender mail IDs'), findsNothing, reason: 'hidden while off');
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    expect(find.text('Sender mail IDs'), findsOneWidget);
    expect(tester.widget<TextField>(find.byType(TextField).first).controller!.text, 'alerts@hdfcbank.bank.in');
    final hints = [for (final f in tester.widgetList<TextField>(find.byType(TextField))) f.decoration?.hintText ?? ''];
    expect(hints.any((h) => h.toLowerCase().contains('kavi')), isFalse, reason: 'hints must not show a real person');
    expect(find.text('Not synced yet'), findsOneWidget);
    expect(find.text('12 Dec'), findsOneWidget, reason: 'Sync from = 7 days ago');
  });
}
