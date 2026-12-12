import 'package:flutter/foundation.dart';

import '../core/format.dart';
import '../data/qr_images.dart';
import '../data/upi_launcher.dart';
import '../models/entry.dart';
import '../models/split.dart';
import '../models/upi.dart';
import 'app_controller.dart';
import 'quick_entry_controller.dart' show PersonRef;

/// Who shares a payment and how much each pays. Index 0 of [customText] is you.
/// Used by Pay & log and by "Split this expense" on a saved expense.
class SplitDraft {
  final List<PersonRef> people = [];
  bool custom = false;
  final List<String> customText = ['']; // [you, ...people]

  void add(PersonRef p) {
    if (people.any((x) => (p.id != null && x.id == p.id) || x.name.toLowerCase() == p.name.toLowerCase())) return;
    people.add(p);
    customText.add('');
  }

  void removeAt(int i) {
    people.removeAt(i);
    customText.removeAt(i + 1);
  }

  /// (yours, others) in paise for [totalPaise], or an error to show.
  /// What the others owe you in total for [totalPaise].
  int owedFor(int? totalPaise) => shares(totalPaise).others.fold(0, (a, b) => a + b);

  ({int mine, List<int> others, String? error}) shares(int? totalPaise) {
    final total = totalPaise ?? 0;
    if (total <= 0) return (mine: 0, others: const [], error: 'Enter an amount');
    if (!custom) {
      final (m, o) = Split.equal(total, people.length);
      return (mine: m, others: o, error: people.isEmpty ? 'Add at least one person to split with' : Split.check(total, m, o));
    }
    final others = [for (final t in customText.skip(1)) parsePaise(t) ?? 0];
    final mine = parsePaise(customText.first) ?? 0;
    return (mine: mine, others: others, error: Split.check(total, mine, others));
  }

  /// Turns picked people into split shares; new names become placeholders in [newPeople].
  List<SplitShare> toShares(List<int> amounts, List<Person> newPeople) => [
        for (var i = 0; i < people.length; i++)
          SplitShare(people[i].id ?? _placeholder(people[i], newPeople), amounts[i]),
      ];

  static int _placeholder(PersonRef p, List<Person> newPeople) {
    newPeople.add(Person(name: p.name, phone: p.phone));
    return -newPeople.length;
  }
}

/// [closed]: finished without a Paid screen ("Not sure"); the view pops.
enum PayStage { pick, details, paying, paid, ask, closed }

/// The Pay & log flow: pick or scan a payee, enter amount, category, note and an
/// optional split, share a QR image to the UPI app, then ask whether it went through.
///
/// The payment is saved as pending *before* the UPI app opens, so a payment is never
/// lost if Android closes this app meanwhile; the answer then settles it. The QR
/// image is deleted from the cache as soon as the payment is answered (or the flow
/// is closed); leftovers are swept at app start.
class PayController extends ChangeNotifier {
  final AppController app;
  final UpiLauncher upi;
  final QrImages images;
  PayController(this.app, this.upi, this.images);

  PayStage stage = PayStage.pick;
  UpiPayee? payee;
  String amountText = '';
  String? category;
  String note = '';
  bool splitOn = false;
  final split = SplitDraft();
  List<UpiApp> apps = const [];
  String? message; // last error or notice, shown once
  String? _image; // QR image of the open payment, in cache/upi_qr/
  String? _gallery; // its copy in Pictures/Panarivu, for apps that scan from the gallery
  String? _preferred; // UPI app picked last time
  List<int> _ids = const []; // entries saved for the open payment
  bool busy = false;

  int? get amount => payee?.fixedAmountPaise ?? parsePaise(amountText);
  bool get amountFixed => payee?.fixedAmountPaise != null;
  UpiApp? get paytm => apps.where((a) => a.isPaytm).firstOrNull;

  /// The app Pay opens: the one picked last time, else Paytm, else the first UPI app.
  UpiApp? get defaultApp => apps.where((a) => a.package == _preferred).firstOrNull ?? paytm ?? apps.firstOrNull;

  /// The QR reaches [defaultApp] through the gallery (the app refuses shared images).
  bool get viaGallery => defaultApp?.takesImage == false;

  /// The UPI app asks for the amount (a shop's signed QR can't be changed).
  bool get typeAmountInApp => payee != null && amountTypedInUpiApp(payee!);

  /// Entries saved for the current payment (expense first, then shares).
  List<Entry> get saved =>
      app.entriesWithIds(_ids)..sort((a, b) => a.kind == EntryKind.expense ? -1 : b.kind == EntryKind.expense ? 1 : 0);

  /// What was paid in total (your share + others').
  int get savedTotal => saved.fold(0, (a, e) => a + e.amountPaise);

  Future<void> loadApps() async {
    final r = await Future.wait([upi.apps(), upi.preferred()]);
    apps = r[0] as List<UpiApp>;
    _preferred = r[1] as String?;
    notifyListeners();
  }

  /// A scanned QR. Returns false when it is not a UPI payment QR.
  bool scanned(String raw) {
    final p = UpiPayee.fromQr(raw);
    if (p == null) return false;
    choose(p, category: app.lastCategoryFor(p.vpa));
    return true;
  }

  void choose(UpiPayee p, {String? category}) {
    payee = p;
    splitOn = false;
    split.people.clear();
    split.custom = false;
    split.customText
      ..clear()
      ..add('');
    this.category = category ?? app.lastCategoryFor(p.vpa);
    amountText = '';
    note = '';
    message = null;
    stage = PayStage.details;
    notifyListeners();
  }

  void back() {
    stage = PayStage.pick;
    notifyListeners();
  }

  void setAmount(String t) {
    amountText = t;
    notifyListeners();
  }

  void setCategory(String c) {
    category = c;
    notifyListeners();
  }

  void setNote(String t) => note = t;

  void toggleSplit(bool on) {
    splitOn = on;
    notifyListeners();
  }

  void setCustom(bool on) {
    split.custom = on;
    notifyListeners();
  }

  void setShareText(int i, String t) {
    split.customText[i] = t;
    notifyListeners();
  }

  void addPerson(PersonRef p) {
    split.add(p);
    notifyListeners();
  }

  void removePerson(int i) {
    split.removeAt(i);
    notifyListeners();
  }

  /// Why Pay can't be pressed yet, or null.
  String? get problem {
    if (payee == null) return 'Pick who to pay';
    if ((amount ?? 0) <= 0) return 'Enter an amount';
    if (category == null) return 'Pick a category';
    if (splitOn) return split.shares(amount).error;
    return null;
  }

  /// Shares the payment QR to [package] (default: [defaultApp]) and asks how it went.
  /// Never leaves the screen stuck: any error goes back to the details with a message.
  Future<void> pay({String? package}) async {
    if (problem != null || busy) return;
    final pkg = package ?? defaultApp?.package;
    if (pkg == null) {
      message = 'No UPI app on this phone can open a payment QR.';
      notifyListeners();
      return;
    }
    busy = true;
    final p = payee!, total = amount!;
    final ref = 'BT${app.clock().microsecondsSinceEpoch}';
    stage = PayStage.paying;
    message = null;
    notifyListeners();
    try {
      // Saved on today: make sure today's month is loaded so it can be found again.
      await app.showMonthOf(app.today);
      final newPeople = <Person>[];
      var others = <SplitShare>[];
      if (splitOn) others = split.toShares(split.shares(total).others, newPeople);
      await app.savePayment(
        payee: p,
        totalPaise: total,
        category: category!,
        day: app.today,
        note: note,
        upiRef: ref,
        pending: true,
        others: others,
        newPeople: newPeople,
      );
      _ids = [for (final e in app.entriesWithRef(ref)) e.id!];
      try {
        _image = await images.create(qrTextForImage(p, amountPaise: total));
        final app = apps.where((a) => a.package == pkg).firstOrNull;
        if (app?.takesImage == false) {
          _gallery = await upi.galleryQr(_image!, package: pkg);
        } else {
          await upi.shareQr(_image!, package: pkg);
        }
        if (pkg != _preferred) {
          _preferred = pkg;
          await upi.setPreferred(pkg).catchError((_) {});
        }
      } catch (e) {
        // The UPI app was never opened: undo the pending save.
        await _dropImage();
        await app.removeEntries(saved);
        _ids = const [];
        _back(e is UpiLaunchError ? e.message : 'Could not make the payment QR. Nothing was saved.');
        return;
      }
      stage = PayStage.ask;
    } catch (e) {
      await _dropImage();
      // Saved as pending (if it got that far): Home shows it to confirm.
      _back(_ids.isEmpty ? 'Could not save the payment: $e' : 'Something went wrong. The payment is saved as pending on Home.');
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  /// Deletes the QR image from the cache and, if it was put there, from the gallery.
  Future<void> _dropImage() async {
    final img = _image, gal = _gallery;
    _image = null;
    _gallery = null;
    if (img != null) await images.delete(img).catchError((_) {});
    if (gal != null) await upi.deleteGalleryQr(gal).catchError((_) {});
  }

  void _back(String msg) {
    message = msg;
    stage = PayStage.details;
  }

  /// Answer to "Did the payment go through?": true = paid, false = failed, null = not sure.
  /// Any answer deletes the QR image: a retry makes a fresh one.
  Future<void> answer(bool? paid) async {
    if (busy) return;
    busy = true;
    notifyListeners();
    try {
      await _dropImage();
      final items = saved;
      if (paid == true) {
        await app.markPaid(items);
        stage = PayStage.paid;
      } else if (paid == false) {
        await app.removeEntries(items);
        _ids = const [];
        _back('Nothing was saved.');
      } else {
        message = 'Saved as pending. Confirm it from Home.';
        stage = PayStage.closed;
      }
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  /// Undo right after paying: removes the entries (the UPI payment itself is not reversed).
  Future<void> undo() async {
    if (busy) return;
    busy = true;
    try {
      await app.removeEntries(saved);
      _ids = const [];
    } finally {
      busy = false;
    }
  }

  @override
  void dispose() {
    _dropImage(); // closed without answering: the payment stays pending on Home
    super.dispose();
  }
}
