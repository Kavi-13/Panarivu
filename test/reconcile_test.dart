import 'package:budget_tracker/models/reconcile/payment_email.dart';
import 'package:budget_tracker/models/reconcile/reconciler.dart';
import 'package:flutter_test/flutter_test.dart';

// Sample mails are modelled on common Indian bank alert wording; they are synthetic,
// not copies of real mails. Add real (redacted) samples here as they are collected.
final _t = DateTime(2026, 12, 19, 9, 30);
RawEmail mail(String subject, String body, {String id = 'm1', DateTime? at, String from = 'alerts@bank.example'}) =>
    RawEmail(id: id, from: from, subject: subject, body: body, receivedAt: at ?? _t);

void main() {
  const parser = PaymentEmailParser();

  group('PaymentEmailParser', () {
    test('HDFC-style UPI debit: amount, VPA, payee, ref', () {
      final ev = parser.parse(mail('You have done a UPI txn. Check details!',
          'Dear Customer, Rs.50.00 has been debited from account **1234 to VPA santhimilks@okaxis SANTHI MILKS on 19-12-26. '
          'Your UPI transaction reference number is 435212345678. If you did not authorize this transaction, call us.'))!;
      expect(ev.amountPaise, 5000);
      expect(ev.status, EvidenceStatus.success);
      expect(ev.vpa, 'santhimilks@okaxis');
      expect(ev.payee, 'SANTHI MILKS');
      expect(ev.upiRef, '435212345678');
    });

    test('rupee sign, Indian grouping and paise', () {
      final ev = parser.parse(mail('Payment successful', 'Paid ₹1,23,456.5 to Ravi Stores via UPI. UPI Ref No: 512345678901'))!;
      expect(ev.amountPaise, 12345650);
      expect(ev.payee, 'Ravi Stores');
      expect(ev.upiRef, '512345678901');
    });

    test('INR debit without a ref still counts', () {
      final ev = parser.parse(mail('Transaction alert', 'INR 299.00 debited from A/c XX9876 on 19-Dec-26 towards JIO PREPAID.'))!;
      expect(ev.amountPaise, 29900);
      expect(ev.upiRef, isNull);
      expect(ev.payee, 'JIO PREPAID');
    });

    test('failed payment is marked failed', () {
      final ev = parser.parse(mail('UPI transaction failed', 'Your payment of Rs 180 to Swiggy has failed. Any amount debited will be refunded.'))!;
      expect(ev.status, EvidenceStatus.failed);
      expect(ev.amountPaise, 18000);
    });

    test('credits, OTPs and offers are not evidence', () {
      expect(parser.parse(mail('Money credited', 'Rs.500.00 credited to your account XX1234 by VPA ravi@okicici.')), isNull);
      expect(parser.parse(mail('OTP for transaction', 'Your OTP for payment of Rs 2,000 is 482913. Do not share.')), isNull);
      expect(parser.parse(mail('Big Diwali offer', 'Get cashback up to ₹100 on your next recharge!')), isNull);
      expect(parser.parse(mail('Hello', 'No money here.')), isNull);
    });

    test('the sender address is not taken as a UPI ID', () {
      final ev = parser.parse(mail('Debit alert', 'Contact alerts@hdfcbank.net. Rs 20 debited to VPA tea@ybl TEA STALL on 19-12-26.'))!;
      expect(ev.vpa, 'tea@ybl');
    });
  });

  group('Reconciler', () {
    const r = Reconciler();
    final day = DateTime(2026, 12, 19);
    PendingPayment pay(int id, int paise, {DateTime? at, String? payee, String? vpa, String? ref}) =>
        PendingPayment(entryId: id, totalPaise: paise, day: day, paidAt: at, payee: payee, vpa: vpa, upiRef: ref);
    PaymentEvidence ev(String id, int paise, DateTime at,
            {String? payee, String? vpa, String? ref, EvidenceStatus s = EvidenceStatus.success}) =>
        PaymentEvidence(messageId: id, at: at, amountPaise: paise, status: s, sender: 'x', payee: payee, vpa: vpa, upiRef: ref);

    test('amount + time + payee knocks off automatically', () {
      final res = r.match([pay(1, 5000, at: _t, payee: 'Santhi Milks')], [ev('a', 5000, _t.add(const Duration(minutes: 3)), payee: 'SANTHI MILKS')]);
      expect(res.single.verdict, Verdict.autoPaid);
    });

    test('amount + time + VPA knocks off', () {
      final res = r.match([pay(1, 5000, at: _t, vpa: 'Shop@okaxis')], [ev('a', 5000, _t, vpa: 'shop@okaxis')]);
      expect(res.single.verdict, Verdict.autoPaid);
    });

    test('amount + time only asks to confirm', () {
      final res = r.match([pay(1, 5000, at: _t, payee: 'Santhi Milks')], [ev('a', 5000, _t.add(const Duration(minutes: 1)))]);
      expect(res.single.verdict, Verdict.confirmPaid);
    });

    test('window is −2 to +30 minutes', () {
      final p = [pay(1, 5000, at: _t, payee: 'Tea')];
      expect(r.match(p, [ev('a', 5000, _t.subtract(const Duration(minutes: 3)), payee: 'Tea')]).single.verdict, Verdict.noEvidence);
      expect(r.match(p, [ev('a', 5000, _t.add(const Duration(minutes: 31)), payee: 'Tea')]).single.verdict, Verdict.noEvidence);
      expect(r.match(p, [ev('a', 5000, _t.add(const Duration(minutes: 30)), payee: 'Tea')]).single.verdict, Verdict.autoPaid);
    });

    test('different amount never matches', () {
      expect(r.match([pay(1, 5000, at: _t, payee: 'Tea')], [ev('a', 5001, _t, payee: 'Tea')]).single.verdict, Verdict.noEvidence);
    });

    test('a failure is only suggested', () {
      final res = r.match([pay(1, 18000, at: _t, payee: 'Swiggy')], [ev('a', 18000, _t, payee: 'Swiggy', s: EvidenceStatus.failed)]);
      expect(res.single.verdict, Verdict.looksFailed);
    });

    test('two same-amount payments to the same payee are not guessed', () {
      final res = r.match(
        [pay(1, 4000, at: _t, payee: 'Tea Stall'), pay(2, 4000, at: _t.add(const Duration(minutes: 5)), payee: 'Tea Stall')],
        [ev('a', 4000, _t.add(const Duration(minutes: 6)), payee: 'TEA STALL')],
      );
      expect(res.map((x) => x.verdict), isNot(contains(Verdict.autoPaid)));
      expect(res.where((x) => x.evidence != null).length, 1, reason: 'one mail serves one payment');
    });

    test('unknown time: same day + payee only asks; matching ref knocks off', () {
      final p = [pay(1, 5000, payee: 'Tea')];
      expect(r.match(p, [ev('a', 5000, day.add(const Duration(hours: 20)), payee: 'Tea')]).single.verdict, Verdict.confirmPaid);
      final withRef = [pay(1, 5000, payee: 'Tea', ref: '435212345678')];
      expect(r.match(withRef, [ev('a', 5000, day.add(const Duration(days: 1)), ref: '435212345678')]).single.verdict, Verdict.autoPaid);
    });

    test('name similarity', () {
      expect(Reconciler.nameSimilar('SANTHI MILKS', 'Santhi Milk Agency'), isTrue);
      expect(Reconciler.nameSimilar('Ravi Stores', 'Kumar Traders'), isFalse);
      expect(Reconciler.nameSimilar(null, 'x'), isFalse);
    });
  });
}
