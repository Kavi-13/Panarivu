import 'package:budget_tracker/models/reconcile/payment_email.dart';
import 'package:budget_tracker/models/reconcile/reconciler.dart';
import 'package:flutter_test/flutter_test.dart';

// The first sample is a real HDFC mail the owner shared (2026-12-19). The other HDFC
// layouts follow public parser fixtures (docs/design/reconcile-notes.md). Add more
// real, redacted samples per bank as they are collected.
final _t = DateTime(2026, 12, 19, 9, 30);
RawEmail mail(String subject, String body, {String id = 'm1', DateTime? at, String from = 'HDFC Bank InstaAlerts <alerts@hdfcbank.bank.in>'}) =>
    RawEmail(id: id, from: from, subject: subject, body: body, receivedAt: at ?? _t);

const ownerSample = '''Dear Customer,

Greetings from HDFC Bank!

Rs.600.90 is debited from your account ending 9354 towards VPA *********rge2@okpayaxis (Euronet Services India Pvt Ltd) on 19-12-26.

UPI transaction reference no.:
00296114.

If you did not authorize this transaction, please report it immediately at:
a. When in India (Toll free): 1800 258 6161
b. When abroad: 9122 61606160
c. Or SMS 'BLOCK UPI' to 7308080808.

We're here to support you in every step of the way.''';

void main() {
  const parser = PaymentEmailParser();

  group('PaymentEmailParser', () {
    test('owner\'s real HDFC mail: masked UPI ID, payee in brackets, 8-digit ref with leading zeros', () {
      final ev = parser.parse(mail('You have done a UPI txn. Check details!', ownerSample))!;
      expect(ev.amountPaise, 60090);
      expect(ev.direction, Direction.out);
      expect(ev.status, EvidenceStatus.success);
      expect(ev.vpa, '*********rge2@okpayaxis');
      expect(ev.payee, 'Euronet Services India Pvt Ltd');
      expect(ev.upiRef, '00296114');
      expect(ev.sender, 'alerts@hdfcbank.bank.in');
    });

    test('HDFC new layout, unmasked', () {
      final ev = parser.parse(mail('You have done a UPI txn. Check details!',
          'Dear Customer, Greetings from HDFC Bank! Rs.70.00 is debited from your account ending 8762 towards VPA Q659683641@ybl '
          '(SHOEB NAZIR DALVI) on 08-05-26. UPI transaction reference no.: 196835150941. If you did not authorize…'))!;
      expect((ev.amountPaise, ev.vpa, ev.payee, ev.upiRef), (7000, 'q659683641@ybl', 'SHOEB NAZIR DALVI', '196835150941'));
    });

    test('HDFC legacy layout: payee after the UPI ID, no brackets', () {
      final ev = parser.parse(mail('You have done a UPI txn',
          'Rs.300.00 has been debited from account 8762 to VPA paytm.s25dbpf@pty Aflatoon Khan on 05-05-26. '
          'Your UPI transaction reference number is 137244521366.'))!;
      expect((ev.amountPaise, ev.vpa, ev.payee, ev.upiRef), (30000, 'paytm.s25dbpf@pty', 'Aflatoon Khan', '137244521366'));
    });

    test('HDFC UPI credit: money in, sender name and UPI ID', () {
      final ev = parser.parse(mail('View: Account update for your HDFC Bank A/c',
          'We\'re writing to inform you that Rs.2,775.00 has been successfully credited to your HDFC Bank account ending in 8762. '
          'Transaction Details: a. Date: 02-10-26 b. Sender: EKART (VPA: ekart2.payu@axisbank) c. UPI Reference No.: 830200000002'))!;
      expect(ev.direction, Direction.inward);
      expect((ev.amountPaise, ev.payee, ev.vpa, ev.upiRef), (277500, 'EKART', 'ekart2.payu@axisbank', '830200000002'));
    });

    test('₹1–2 verification credits are skipped', () {
      expect(parser.parse(mail('Account update', 'Rs.1.00 has been successfully credited to your account. Sender: GOOGLE (VPA: verify@okaxis)')), isNull);
    });

    test('rupee sign, Indian grouping and paise; UPI-app wording', () {
      final ev = parser.parse(mail('Payment successful', 'Paid ₹1,23,456.5 to Ravi Stores via UPI. UPI Ref No: 512345678901'))!;
      expect((ev.amountPaise, ev.payee, ev.upiRef), (12345650, 'Ravi Stores', '512345678901'));
    });

    test('failed payment is marked failed, money out', () {
      final ev = parser.parse(mail('UPI transaction failed', 'Your payment of Rs 180 to Swiggy has failed.'))!;
      expect((ev.status, ev.direction, ev.amountPaise), (EvidenceStatus.failed, Direction.out, 18000));
    });

    test('OTPs, offers and plain mail are not evidence', () {
      expect(parser.parse(mail('OTP for transaction', 'Your OTP for payment of Rs 2,000 is 482913. Do not share.')), isNull);
      expect(parser.parse(mail('Big Diwali offer', 'Get cashback up to ₹100 on your next recharge!')), isNull);
      expect(parser.parse(mail('Hello', 'No money here.')), isNull);
    });

    test('an e-mail address in the text is not taken as a UPI ID', () {
      final ev = parser.parse(mail('Debit alert', 'Write to support@hdfcbank.net. Rs 20 debited to VPA tea@ybl TEA STALL on 19-12-26.'))!;
      expect(ev.vpa, 'tea@ybl');
    });
  });

  group('vpaMatches (UPI ID mapping)', () {
    test('masked mail ID matches the scanned QR ID by visible tail + handle', () {
      expect(vpaMatches('euronetrecharge2@okpayaxis', '*********rge2@okpayaxis'), isTrue);
      expect(vpaMatches('EuronetRecharge2@okpayaxis', '*********rge2@okpayaxis'), isTrue);
    });
    test('different handle, different tail, or too little visible: no match', () {
      expect(vpaMatches('euronetrecharge2@ybl', '*********rge2@okpayaxis'), isFalse);
      expect(vpaMatches('euronetcharge9@okpayaxis', '*********rge2@okpayaxis'), isFalse);
      expect(vpaMatches('abc12@okaxis', '*******12@okaxis'), isFalse);
    });
    test('unmasked IDs must be equal', () {
      expect(vpaMatches('tea@ybl', 'tea@ybl'), isTrue);
      expect(vpaMatches('tea@ybl', 'tea2@ybl'), isFalse);
      expect(vpaMatches(null, 'tea@ybl'), isFalse);
    });
  });

  group('review fixes (parser)', () {
    test('"payment of … credited to your account" is money in', () {
      final ev = parser.parse(mail('Transaction alert', 'A payment of Rs 5,000.00 has been credited to your account XX1234. UPI Ref 123456789012'))!;
      expect(ev.direction, Direction.inward);
    });

    test('a refund promise is not a transaction', () {
      expect(parser.parse(mail('Refund initiated', 'Your refund of Rs 499 will be credited in 5-7 days. Transaction ID: 40912345678',
          from: 'orders@shop.example.com')), isNull);
    });

    test('a failure word in a footer does not mark a success as failed', () {
      final ev = parser.parse(mail('You have done a UPI txn', '$ownerSample ${'Thank you for banking with us. ' * 6}'
          'In case of failed transactions the amount is auto-reversed within 48 hours.'))!;
      expect(ev.status, EvidenceStatus.success);
    });

    test('payee stops before "Refno"', () {
      final ev = parser.parse(mail('Debit alert', 'Your a/c XX1234 is debited by Rs 50.00 trf to SANTHI MILKS Refno 634512345678.'))!;
      expect(ev.payee, 'SANTHI MILKS');
    });
  });

  group('owner\'s HDFC samples (2026-12-20)', () {
    test('sample 1: credit from KAVIRAJ P.R, masked UPI ID', () {
      final ev = parser.parse(mail('View: Account update for your HDFC Bank A/c', '''Dear Customer,

Greetings from HDFC Bank!

We're writing to inform you that Rs.12600.00 has been successfully credited to your HDFC Bank account ending in 9354.

Transaction Details:
a. Date: 19-12-26
b. Sender: KAVIRAJ P.R (VPA: ******7344@ptyes)
c. UPI Reference No.: 223232094591

Need Help?
India (Toll-Free): 1800 258 6161'''))!;
      expect((ev.direction, ev.amountPaise, ev.payee, ev.vpa, ev.upiRef),
          (Direction.inward, 1260000, 'KAVIRAJ P.R', '******7344@ptyes', '223232094591'));
    });

    test('sample 2: debit to Ms Haritha S', () {
      final ev = parser.parse(mail('You have done a UPI txn. Check details!',
          'Rs.300.00 is debited from your account ending 9354 towards VPA **********3313@okaxis (Ms Haritha S) on 16-12-26.\n\n'
          'UPI transaction reference no.: 620309714645.\n\nIf you did not authorize this transaction, please report it immediately'))!;
      expect((ev.direction, ev.amountPaise, ev.payee, ev.vpa, ev.upiRef),
          (Direction.out, 30000, 'Ms Haritha S', '**********3313@okaxis', '620309714645'));
    });

    test('sample 3: debit to Zepto', () {
      final ev = parser.parse(mail('You have done a UPI txn. Check details!',
          'Rs.594.00 is debited from your account ending 9354 towards VPA *********line@axl (ZEPTO MARKETPLACE PRIVATE LIMITED) on 11-12-26.\n\n'
          'UPI transaction reference no.: 634509257279.\n\nWarm regards,\nHDFC Bank'))!;
      expect((ev.direction, ev.amountPaise, ev.payee, ev.upiRef), (Direction.out, 59400, 'ZEPTO MARKETPLACE PRIVATE LIMITED', '634509257279'));
    });
  });

  group('MailSync settings helpers', () {
    test('senders: comma separated, trimmed, lower case, unique; bad parts reported', () {
      final p = MailSync.parseSenders(' Alerts@HDFCbank.bank.in , alerts@hdfcbank.bank.in,, not-a-mail , x@axis.bank.in');
      expect(p.valid, ['alerts@hdfcbank.bank.in', 'x@axis.bank.in']);
      expect(p.invalid, ['not-a-mail']);
    });

    test('self list: names and UPI IDs, short bits dropped', () {
      expect(MailSync.parseSelf('Kaviraj P.R, kavi7344@ptyes, , ab'), ['kaviraj p.r', 'kavi7344@ptyes']);
    });

    test('self transfer: by name words or by (masked) UPI ID', () {
      PaymentEvidence ev({String? payee, String? vpa}) =>
          PaymentEvidence(messageId: 'x', at: _t, amountPaise: 1260000, sender: 's', payee: payee, vpa: vpa, direction: Direction.inward);
      expect(MailSync.isSelfTransfer(ev(payee: 'KAVIRAJ P.R'), ['kaviraj']), isFalse, reason: 'part of a name is not you');
      expect(MailSync.isSelfTransfer(ev(payee: 'KAVIRAJ S'), ['kaviraj p.r']), isFalse, reason: 'another Kaviraj');
      expect(MailSync.isSelfTransfer(ev(payee: 'Kaviraj Stores'), ['kaviraj']), isFalse);
      expect(MailSync.isSelfTransfer(ev(payee: 'P R KAVIRAJ'), ['kaviraj p.r']), isTrue, reason: 'word order and dots ignored');
      expect(MailSync.isSelfTransfer(ev(vpa: '*****344@ptyes'), ['kavi7344@ptyes']), isFalse, reason: '3 visible characters is too weak');
      expect(MailSync.isSelfTransfer(ev(vpa: 'kavi7344@ptyes'), ['kavi7344@ptyes']), isTrue);
      expect(MailSync.isSelfTransfer(ev(payee: 'KAVIRAJ P.R'), ['kaviraj p.r']), isTrue);
      expect(MailSync.isSelfTransfer(ev(vpa: '******7344@ptyes'), ['kavi7344@ptyes']), isTrue);
      expect(MailSync.isSelfTransfer(ev(payee: 'Ms Haritha S', vpa: '**********3313@okaxis'), ['kaviraj', 'kavi7344@ptyes']), isFalse);
      expect(MailSync.isSelfTransfer(ev(payee: 'RAJ KUMAR'), ['kaviraj']), isFalse, reason: 'whole words, not substrings');
    });
  });

  group('Reconciler', () {
    const r = Reconciler();
    final day = DateTime(2026, 12, 19);
    PendingPayment pay(int id, int paise, {DateTime? at, String? payee, String? vpa, String? ref}) =>
        PendingPayment(entryId: id, totalPaise: paise, day: day, paidAt: at, payee: payee, vpa: vpa, upiRef: ref);
    PaymentEvidence ev(String id, int paise, DateTime at,
            {String? payee, String? vpa, String? ref, EvidenceStatus s = EvidenceStatus.success, Direction d = Direction.out}) =>
        PaymentEvidence(messageId: id, at: at, amountPaise: paise, status: s, direction: d, sender: 'x', payee: payee, vpa: vpa, upiRef: ref);
    Verdict one(List<PendingPayment> p, List<PaymentEvidence> e) => r.match(p, e).pending.single.verdict;
    Duration m(int minutes) => Duration(minutes: minutes);

    test('owner\'s mail knocks off the payment to the scanned UPI ID (masked match)', () {
      final ev = const PaymentEmailParser().parse(mail('You have done a UPI txn', ownerSample, at: _t.add(m(1))))!;
      final res = r.match([pay(1, 60090, at: _t, payee: 'Euronet', vpa: 'euronetrecharge2@okpayaxis')], [ev]).pending.single;
      expect(res.verdict, Verdict.autoPaid);
      expect(res.evidence!.upiRef, '00296114');
    });

    test('amount + time + payee or UPI ID knocks off; amount + time alone asks', () {
      expect(one([pay(1, 5000, at: _t, payee: 'Santhi Milks')], [ev('a', 5000, _t.add(m(3)), payee: 'SANTHI MILKS')]), Verdict.autoPaid);
      expect(one([pay(1, 5000, at: _t, vpa: 'Shop@okaxis')], [ev('a', 5000, _t, vpa: 'shop@okaxis')]), Verdict.autoPaid);
      expect(one([pay(1, 5000, at: _t, payee: 'Santhi Milks')], [ev('a', 5000, _t.add(m(1)))]), Verdict.confirmPaid);
    });

    test('window is −2 to +30 minutes; amount must be equal', () {
      final p = [pay(1, 5000, at: _t, payee: 'Tea')];
      expect(one(p, [ev('a', 5000, _t.subtract(m(3)), payee: 'Tea')]), Verdict.noEvidence);
      expect(one(p, [ev('a', 5000, _t.add(m(31)), payee: 'Tea')]), Verdict.confirmPaid, reason: 'a late mail is only suggested');
      expect(one(p, [ev('a', 5000, _t.add(const Duration(days: 2)), payee: 'Tea')]), Verdict.noEvidence, reason: 'two days later is not it');
      expect(one(p, [ev('a', 5000, _t.add(m(30)), payee: 'Tea')]), Verdict.autoPaid);
      expect(one(p, [ev('a', 5001, _t, payee: 'Tea')]), Verdict.noEvidence);
    });

    test('a credit never confirms a payment', () {
      expect(one([pay(1, 5000, at: _t, payee: 'Tea')], [ev('a', 5000, _t, payee: 'Tea', d: Direction.inward)]), Verdict.noEvidence);
    });

    test('a failure is only suggested; a successful retry wins over the failed try', () {
      expect(one([pay(1, 18000, at: _t, payee: 'Swiggy')], [ev('a', 18000, _t, payee: 'Swiggy', s: EvidenceStatus.failed)]), Verdict.looksFailed);
    });

    test('two ₹50 payments, two mails: paired in time order, both knocked off, no mail used twice', () {
      final res = r.match(
        [pay(2, 5000, at: _t.add(m(10)), payee: 'Tea Stall'), pay(1, 5000, at: _t, payee: 'Tea Stall')],
        [ev('late', 5000, _t.add(m(11)), payee: 'TEA STALL'), ev('early', 5000, _t.add(m(1)), payee: 'TEA STALL')],
      ).pending;
      expect({for (final x in res) x.payment.entryId: (x.verdict, x.evidence!.messageId)}, {
        1: (Verdict.autoPaid, 'early'),
        2: (Verdict.autoPaid, 'late'),
      });
    });

    test('two ₹50 payments, one mail: nothing guessed, the mail serves one payment', () {
      final res = r.match(
        [pay(1, 5000, at: _t, payee: 'Tea Stall'), pay(2, 5000, at: _t.add(m(5)), payee: 'Tea Stall')],
        [ev('a', 5000, _t.add(m(6)), payee: 'TEA STALL')],
      ).pending;
      expect(res.map((x) => x.verdict), isNot(contains(Verdict.autoPaid)));
      expect(res.where((x) => x.evidence != null).length, 1);
    });

    test('unknown time: same day + payee only asks; matching ref knocks off', () {
      expect(one([pay(1, 5000, payee: 'Tea')], [ev('a', 5000, day.add(const Duration(hours: 20)), payee: 'Tea')]), Verdict.confirmPaid);
      expect(one([pay(1, 5000, payee: 'Tea', ref: '435212345678')], [ev('a', 5000, day.add(const Duration(days: 1)), ref: '435212345678')]),
          Verdict.autoPaid);
    });

    group('unknown mails', () {
      KnownEntry known(int id, int paise, {Direction d = Direction.out, DateTime? on, String? ref}) =>
          KnownEntry(entryId: id, direction: d, totalPaise: paise, day: on ?? day, upiRef: ref);

      test('a debit or credit with no entry is unknown; failures never are', () {
        final out = r.match(const [], [
          ev('d', 29900, _t),
          ev('c', 277500, _t, d: Direction.inward),
          ev('f', 18000, _t, s: EvidenceStatus.failed),
        ]);
        expect(out.unknown.map((e) => e.messageId), unorderedEquals(['d', 'c']));
      });

      test('a saved entry with the same direction, amount and day explains a mail', () {
        final out = r.match(const [], [ev('d', 29900, _t), ev('c', 29900, _t, d: Direction.inward)], known: [known(1, 29900)]);
        expect(out.unknown.map((e) => e.messageId), ['c'], reason: 'the expense explains the debit, not the credit');
      });

      test('one entry explains one mail: a second ₹50 mail is still unknown', () {
        final out = r.match(const [], [ev('a', 5000, _t), ev('b', 5000, _t.add(m(40)))], known: [known(1, 5000)]);
        expect(out.unknown.single.messageId, 'b');
      });

      test('a mail just after midnight is explained by yesterday\'s entry; a ref match works any day', () {
        final out = r.match(const [], [
          ev('a', 5000, DateTime(2026, 12, 20, 0, 10)),
          ev('b', 7000, DateTime(2026, 12, 25), ref: '111122223333'),
        ], known: [known(1, 5000), known(2, 7000, on: DateTime(2026, 12, 1), ref: '111122223333')]);
        expect(out.unknown, isEmpty);
      });

      test('an entry with a different bank ref does not explain the mail', () {
        final out = r.match(const [], [ev('b', 5000, _t, ref: '222222222222')], known: [known(1, 5000, ref: '111111111111')]);
        expect(out.unknown.single.messageId, 'b');
      });

      test('a bulk split explains its credit on any of its days, and the day before', () {
        final salary = KnownEntry(
            entryId: 9, direction: Direction.inward, totalPaise: 3000000, day: DateTime(2026, 12, 1), until: DateTime(2026, 12, 31));
        for (final d in [DateTime(2026, 11, 30, 18), DateTime(2026, 12, 5, 10)]) {
          expect(r.match(const [], [ev('s', 3000000, d, d: Direction.inward)], known: [salary]).unknown, isEmpty, reason: '$d');
        }
      });

      test('a mail that confirmed a pending payment is not also unknown', () {
        final out = r.match([pay(1, 5000, at: _t, payee: 'Tea')], [ev('a', 5000, _t, payee: 'Tea')]);
        expect(out.unknown, isEmpty);
      });
    });

    test('pass 2 gives an ambiguous mail to the closest payment, not the first in the list', () {
      final res = r.match(
        [pay(1, 5000, at: _t, payee: 'Shop'), pay(2, 5000, at: _t.add(m(20)), payee: 'Shop')],
        [ev('a', 5000, _t.add(m(21)), payee: 'SHOP')],
      ).pending;
      expect({for (final x in res) x.payment.entryId: x.verdict}, {1: Verdict.noEvidence, 2: Verdict.confirmPaid});
    });

    test('name similarity', () {
      expect(Reconciler.nameSimilar('SANTHI MILKS', 'Santhi Milk Agency'), isTrue);
      expect(Reconciler.nameSimilar('Ravi Stores', 'Kumar Traders'), isFalse);
      expect(Reconciler.nameSimilar(null, 'x'), isFalse);
    });
  });
}
