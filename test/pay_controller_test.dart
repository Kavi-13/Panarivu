import 'dart:io';

import 'package:budget_tracker/controllers/app_controller.dart';
import 'package:budget_tracker/controllers/pay_controller.dart';
import 'package:budget_tracker/controllers/quick_entry_controller.dart' show PersonRef;
import 'package:budget_tracker/core/format.dart';
import 'package:budget_tracker/models/categories.dart';
import 'package:budget_tracker/data/memory_repository.dart';
import 'package:budget_tracker/data/qr_images.dart';
import 'package:budget_tracker/data/upi_launcher.dart';
import 'package:budget_tracker/models/entry.dart';
import 'package:budget_tracker/models/split.dart';
import 'package:budget_tracker/models/upi.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fixtures.dart';

const _qr = 'upi://pay?pa=saravanabhavan@icici&pn=Saravana%20Bhavan&mc=5812';

void main() {
  late MemoryRepository repo;
  late AppController app;
  late FakeUpiLauncher upi;
  late PayController pay;
  late FakeQrImages images;

  setUp(() async {
    repo = MemoryRepository();
    await repo.addCategory('Food & groceries', Need.need);
    await repo.setBudget(202611, 'Food & groceries', rs(6000));
    await repo.saveEntries([e(EntryKind.lent, 1500, n(8), person: -1)], newPeople: [const Person(name: 'Ravi Kumar')]);
    app = AppController(repo, clock: () => DateTime(2026, 11, 24, 20, 42));
    await app.load();
    upi = FakeUpiLauncher();
    images = FakeQrImages();
    pay = PayController(app, upi, images);
    await pay.loadApps();
  });

  List<Entry> today() => app.entriesOn(n(24));
  int ravi() => app.people.firstWhere((p) => p.name == 'Ravi Kumar').id!;

  Future<void> fillDinner({bool split = true}) async {
    expect(pay.scanned(_qr), isTrue);
    pay.setAmount('1200');
    pay.setCategory('Food & groceries');
    pay.setNote('Team dinner');
    if (split) {
      pay.toggleSplit(true);
      pay.addPerson(PersonRef(id: ravi(), name: 'Ravi Kumar'));
      pay.addPerson(const PersonRef(name: 'Suresh M'));
    }
  }

  test('a QR that is not UPI is refused', () {
    expect(pay.scanned('https://example.com'), isFalse);
    expect(pay.stage, PayStage.pick);
  });

  test('Paytm is the default app when installed', () {
    expect(pay.paytm?.package, UpiApp.paytmPackage);
  });

  test('cannot pay without amount and category', () async {
    pay.scanned(_qr);
    expect(pay.problem, 'Enter an amount');
    pay.setAmount('100');
    expect(pay.problem, 'Pick a category');
  });

  test('Pay shares a QR image to Paytm, saved as pending; "Yes" confirms and deletes the image', () async {
    await fillDinner();
    await pay.pay();

    expect(pay.stage, PayStage.ask, reason: 'a share gives no result back: always ask');
    final shared = upi.shared.single;
    expect(shared.package, UpiApp.paytmPackage);
    expect(images.files[shared.path], '$_qr&am=1200.00', reason: 'the scanned QR plus the amount');
    expect(today().every((x) => x.pending), isTrue, reason: 'already saved, so it survives the app being killed');

    await pay.answer(true);
    expect(pay.stage, PayStage.paid);
    expect(images.files, isEmpty, reason: 'image removed from cache once paid');
    final t = today();
    final ex = t.singleWhere((x) => x.kind == EntryKind.expense);
    expect(ex.amountPaise, rs(400));
    expect(ex.category, 'Food & groceries');
    expect(ex.vpa, 'saravanabhavan@icici');
    expect(ex.pending, isFalse);
    final shares = t.where((x) => x.kind == EntryKind.lent).toList();
    expect(shares.map((x) => x.amountPaise), [rs(400), rs(400)]);
    expect(shares.every((x) => x.splitGroup == ex.splitGroup && !x.pending), isTrue);
    expect(app.ledger.of(ravi())!.owesYou, rs(1900));
    expect(app.people.any((p) => p.name == 'Suresh M'), isTrue, reason: 'new person created');
    expect(pay.saved.length, 3);
    expect(app.summary.budgetOf('Food & groceries').spent, rs(400));
    expect(app.pendingPayments, isEmpty);
  });

  test('an app that refuses shared images gets the QR through the gallery; answering deletes both', () async {
    upi.installed = const [UpiApp(UpiApp.paytmPackage, 'Paytm', takesImage: false), UpiApp('com.google.android.apps.nbu.paisa.user', 'GPay')];
    await pay.loadApps();
    expect(pay.defaultApp?.package, UpiApp.paytmPackage, reason: 'Paytm stays the default even without image share');
    expect(pay.viaGallery, isTrue);
    await fillDinner(split: false);
    await pay.pay();
    expect(upi.shared, isEmpty);
    expect(upi.galleried.single.package, UpiApp.paytmPackage);
    expect(upi.gallery, hasLength(1));
    await pay.answer(true);
    expect(upi.gallery, isEmpty, reason: 'gallery copy removed once answered');
    expect(images.files, isEmpty);
  });

  test('the app picked is remembered and becomes the default', () async {
    await fillDinner(split: false);
    await pay.pay(package: 'com.phonepe.app');
    expect(upi.preferredPackage, 'com.phonepe.app');
    final again = PayController(app, upi, images);
    await again.loadApps();
    expect(again.defaultApp?.package, 'com.phonepe.app');
  });

  test('closing without answering also removes the gallery copy', () async {
    upi.installed = const [UpiApp(UpiApp.paytmPackage, 'Paytm', takesImage: false)];
    await pay.loadApps();
    await fillDinner(split: false);
    await pay.pay();
    pay.dispose();
    await Future<void>.delayed(Duration.zero);
    expect(upi.gallery, isEmpty);
  });

  test('another UPI app can be chosen', () async {
    await fillDinner(split: false);
    await pay.pay(package: 'com.phonepe.app');
    expect(upi.shared.single.package, 'com.phonepe.app');
  });

  test('"No, it failed" removes everything and the image', () async {
    await fillDinner();
    await pay.pay();
    await pay.answer(false);
    expect(pay.stage, PayStage.details);
    expect(today(), isEmpty);
    expect(images.files, isEmpty);
    expect(app.ledger.of(ravi())!.owesYou, rs(1500));
  });

  test('"Not sure" keeps it pending for Home; the image is still removed', () async {
    await fillDinner();
    await pay.pay();
    await pay.answer(null);
    expect(pay.stage, PayStage.closed);
    expect(images.files, isEmpty);
    expect(today().every((x) => x.pending), isTrue);
    final p = app.pendingPayments.single;
    await app.markPaid(app.paymentOf(p));
    expect(today().any((x) => x.pending), isFalse);
  });

  test('closing the screen without answering removes the image, payment stays pending', () async {
    await fillDinner(split: false);
    await pay.pay();
    expect(images.files, hasLength(1));
    pay.dispose();
    await Future<void>.delayed(Duration.zero);
    expect(images.files, isEmpty);
    expect(today().single.pending, isTrue);
  });

  test('share fails: nothing is left behind, image included', () async {
    upi.error = 'That UPI app is not on this phone any more.';
    await fillDinner();
    await pay.pay();
    expect(pay.stage, PayStage.details);
    expect(pay.message, 'That UPI app is not on this phone any more.');
    expect(today(), isEmpty);
    expect(images.files, isEmpty);
  });

  test('the QR image cannot be made: nothing is left pending', () async {
    final broken = PayController(app, upi, _BrokenImages());
    await broken.loadApps();
    broken.scanned(_qr);
    broken.setAmount('50');
    broken.setCategory('Food & groceries');
    await broken.pay();
    expect(broken.stage, PayStage.details);
    expect(broken.message, contains('Nothing was saved'));
    expect(today(), isEmpty);
    expect(upi.shared, isEmpty);
  });

  test('no UPI app that takes a QR image: nothing is saved', () async {
    final none = PayController(app, FakeUpiLauncher(installed: const []), images);
    await none.loadApps();
    none.scanned(_qr);
    none.setAmount('50');
    none.setCategory('Food & groceries');
    await none.pay();
    expect(none.stage, PayStage.details);
    expect(none.message, contains('No UPI app'));
    expect(today(), isEmpty);
    expect(images.files, isEmpty);
  });

  test('a signed shop QR is shared unchanged; the amount is typed in the UPI app', () async {
    const signed = 'upi://pay?pa=shop@icici&pn=Shop&mc=5812&sign=XYZ';
    pay.scanned(signed);
    pay.setAmount('250');
    pay.setCategory('Food & groceries');
    expect(pay.typeAmountInApp, isTrue);
    await pay.pay();
    expect(images.files.values.single, signed);
  });

  test('undo right after paying removes the entries', () async {
    await fillDinner();
    await pay.pay();
    await pay.answer(true);
    await pay.undo();
    expect(today(), isEmpty);
  });

  test('custom split must add up before Pay is allowed', () async {
    await fillDinner();
    pay.setCustom(true);
    pay.setShareText(0, '500');
    pay.setShareText(1, '400');
    pay.setShareText(2, '200');
    expect(pay.problem, contains('less'));
    pay.setShareText(2, '300');
    expect(pay.problem, isNull);
  });

  test('a fixed-amount QR uses the QR amount', () async {
    pay.scanned('upi://pay?pa=till@icici&pn=Till&am=99.50');
    expect(pay.amountFixed, isTrue);
    expect(pay.amount, 9950);
  });

  test('recent payees and last category come from saved payments', () async {
    await fillDinner(split: false);
    await pay.pay();
    await pay.answer(true);
    expect(app.recentPayees.single.payee.vpa, 'saravanabhavan@icici');
    expect(app.lastCategoryFor('SARAVANABHAVAN@icici'), 'Food & groceries');
    final again = PayController(app, upi, images)..scanned(_qr);
    expect(again.category, 'Food & groceries');
  });

  test('paying while an older month is on screen still confirms the payment', () async {
    await app.changeMonth(-1);
    await fillDinner();
    await pay.pay();
    await pay.answer(true);
    expect(pay.stage, PayStage.paid);
    expect(pay.savedTotal, rs(1200));
    expect(app.pendingPayments, isEmpty);
  });

  test('a double tap on the answer buttons only counts the first', () async {
    await fillDinner();
    await pay.pay(); // always asks
    await Future.wait([pay.answer(true), pay.answer(false)]);
    expect(pay.stage, PayStage.paid);
    expect(today().length, 3, reason: 'the "No" tap did not delete the paid payment');
  });

  test('an equal split too small to share is caught before paying', () async {
    await fillDinner();
    pay.setAmount('0.02');
    expect(pay.problem, isNotNull);
  });

  test('choosing a new payee clears the last split', () async {
    await fillDinner();
    pay.choose(UpiPayee.manual('other@ybl', 'Other'));
    expect(pay.splitOn, isFalse);
    expect(pay.split.people, isEmpty);
  });

  group('split later', () {
    late Entry dinner;
    setUp(() async {
      await app.saveEntries([exp(1200, n(24))], const []);
      dinner = today().single;
    });

    test('splitting reduces the expense and adds owes-you; removing restores it', () async {
      await app.splitExpense(dinner, rs(600), [SplitShare(ravi(), rs(300)), const SplitShare(-1, 300 * 100)], newPeople: [const Person(name: 'Suresh M')]);
      var ex = today().singleWhere((x) => x.kind == EntryKind.expense);
      expect(ex.amountPaise, rs(600));
      expect(app.splitPartsOf(ex).map((x) => x.amountPaise), [rs(300), rs(300)]);
      expect(app.ledger.of(ravi())!.owesYou, rs(1800));

      // re-split replaces the old shares
      await app.splitExpense(ex, rs(400), [SplitShare(ravi(), rs(800))]);
      ex = today().singleWhere((x) => x.kind == EntryKind.expense);
      expect(app.splitPartsOf(ex).single.amountPaise, rs(800));
      expect(Split.originalTotal(ex, today()), rs(1200));

      await app.removeSplit(ex);
      ex = today().single;
      expect(ex.amountPaise, rs(1200));
      expect(ex.splitGroup, isNull);
      expect(app.ledger.of(ravi())!.owesYou, rs(1500));
    });

    test('shares that do not add up are refused and nothing changes', () async {
      await expectLater(app.splitExpense(dinner, rs(600), [SplitShare(ravi(), rs(100))]), throwsArgumentError);
      expect(today().single.amountPaise, rs(1200));
    });

    test('deleting a split expense removes its shares too', () async {
      await app.splitExpense(dinner, rs(600), [SplitShare(ravi(), rs(600))]);
      await app.deleteExpenseWithSplit(today().singleWhere((x) => x.kind == EntryKind.expense));
      expect(today(), isEmpty);
      expect(app.ledger.of(ravi())!.owesYou, rs(1500));
    });
  });

  test('split group ids never repeat even with a stuck clock', () {
    final a = app.newSplitGroup(), b = app.newSplitGroup();
    expect(b, greaterThan(a));
    expect(dayKey(DateTime(2026, 11, 24)), nov(24));
  });
}

class _BrokenImages extends FakeQrImages {
  @override
  Future<String> create(String text) async => throw const FileSystemException('No space left on device');
}
