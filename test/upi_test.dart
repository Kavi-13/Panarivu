import 'package:budget_tracker/models/upi.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('UpiPayee.fromQr', () {
    test('reads a shop QR: name, merchant code, no fixed amount', () {
      final p = UpiPayee.fromQr('upi://pay?pa=saravanabhavan@icici&pn=Saravana%20Bhavan&mc=5812&cu=INR')!;
      expect(p.vpa, 'saravanabhavan@icici');
      expect(p.name, 'Saravana Bhavan');
      expect(p.isMerchant, isTrue);
      expect(p.fixedAmountPaise, isNull);
    });
    test('keys in any case; "+" in name; fixed amount', () {
      final p = UpiPayee.fromQr('UPI://pay?PA=ravi.k@okaxis&PN=Ravi+Kumar&AM=150.5')!;
      expect(p.vpa, 'ravi.k@okaxis');
      expect(p.name, 'Ravi Kumar');
      expect(p.isMerchant, isFalse);
      expect(p.fixedAmountPaise, 15050);
    });
    test('name falls back to the UPI ID handle', () {
      expect(UpiPayee.fromQr('upi://pay?pa=shop123@ybl')!.name, 'shop123');
    });
    test('rejects non-UPI and bad UPI IDs', () {
      expect(UpiPayee.fromQr('https://example.com'), isNull);
      expect(UpiPayee.fromQr('upi://pay?pn=NoId'), isNull);
      expect(UpiPayee.fromQr('upi://pay?pa=not-an-id'), isNull);
      expect(UpiPayee.fromQr('upi://mandate?pa=a@b'), isNull);
    });
  });

  test('parseUpiAmount', () {
    expect(parseUpiAmount('150'), 15000);
    expect(parseUpiAmount('150.5'), 15050);
    expect(parseUpiAmount('0.01'), 1);
    expect(parseUpiAmount('0'), isNull);
    expect(parseUpiAmount('1,200'), isNull);
    expect(parseUpiAmount(null), isNull);
  });

  group('qrTextForImage', () {
    test('a typed payee: plain upi://pay with the amount; @ stays literal', () {
      expect(qrTextForImage(UpiPayee.manual('ram@okaxis', 'Ram Stores'), amountPaise: 120050),
          'upi://pay?pa=ram@okaxis&pn=Ram%20Stores&am=1200.50&cu=INR');
    });
    test('an unsigned scanned QR is kept as scanned, plus the amount', () {
      const raw = 'upi://pay?pa=shop@icici&pn=Big%20Shop&mc=5812&tr=SHOPREF';
      expect(qrTextForImage(UpiPayee.fromQr(raw)!, amountPaise: 25000), '$raw&am=250.00');
    });
    test('a zero or broken am= is replaced, not repeated', () {
      expect(qrTextForImage(UpiPayee.fromQr('upi://pay?pa=ab@ybl&AM=0.00&pn=A')!, amountPaise: 15000), 'upi://pay?pa=ab@ybl&pn=A&am=150.00');
      expect(qrTextForImage(UpiPayee.fromQr('upi://pay?pa=ab@ybl&am=1,500')!, amountPaise: 100), 'upi://pay?pa=ab@ybl&am=1.00');
      expect(qrTextForImage(UpiPayee.fromQr('upi://pay?pa=ab@ybl&mam=5')!, amountPaise: 100), 'upi://pay?pa=ab@ybl&mam=5&am=1.00');
    });
    test('a blank am= is replaced, not repeated', () {
      expect(qrTextForImage(UpiPayee.fromQr('upi://pay?pa=ab@ybl&am=&pn=A')!, amountPaise: 100), 'upi://pay?pa=ab@ybl&pn=A&am=1.00');
      expect(qrTextForImage(UpiPayee.fromQr('upi://pay?pa=ab@ybl&am=')!, amountPaise: 100), 'upi://pay?pa=ab@ybl&am=1.00');
    });
    test('a signed QR and a fixed-amount QR are never changed', () {
      const signed = 'upi://pay?pa=shop@icici&pn=Shop&mc=5812&sign=abc';
      final s = UpiPayee.fromQr(signed)!;
      expect(qrTextForImage(s, amountPaise: 50000), signed);
      expect(amountTypedInUpiApp(s), isTrue);
      const fixed = 'upi://pay?pa=till@icici&am=99.00&sign=abc';
      expect(qrTextForImage(UpiPayee.fromQr(fixed)!, amountPaise: 1), fixed);
      expect(amountTypedInUpiApp(UpiPayee.fromQr(fixed)!), isFalse);
      expect(amountTypedInUpiApp(UpiPayee.manual('a@ybl')), isFalse);
    });
  });
}
