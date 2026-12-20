import 'package:flutter/foundation.dart' show ChangeNotifier, debugPrint;

import '../core/format.dart' show fromDayKey;
import '../data/gmail_source.dart';
import '../models/entry.dart';
import '../models/reconcile/payment_email.dart';
import '../models/reconcile/reconciler.dart';
import 'app_controller.dart';

/// The Reconcile screen: matches pending UPI payments against payment mails in Gmail.
/// Sure matches are confirmed automatically; everything else waits for one tap.
/// A payment is never removed (marked failed) without the user saying so.
class ReconcileController extends ChangeNotifier {
  ReconcileController(this.app, this.source, {this.parser = const PaymentEmailParser(), this.reconciler = const Reconciler()}) {
    app.addListener(notifyListeners); // pending payments change elsewhere (Home, expense sheet)
  }

  @override
  void dispose() {
    app.removeListener(notifyListeners);
    super.dispose();
  }

  final AppController app;
  final PaymentEmailSource source;
  final PaymentEmailParser parser;
  final Reconciler reconciler;

  /// Mail older than this is not searched, however old the pending payment is.
  static const maxLookBack = Duration(days: 30);

  bool busy = false;
  String? error;
  DateTime? lastScan;
  List<ReconcileResult> results = const [];

  /// Payments confirmed automatically by the last scan (shown as "done").
  List<ReconcileResult> autoConfirmed = const [];

  bool get available => source.available;
  bool get connected => source.account != null;
  String? get account => source.account;

  /// Every payment still pending, newest first, with the last scan's finding for it
  /// (or "no evidence" for one saved since). Confirmed or removed ones drop out.
  List<ReconcileResult> get open {
    final byId = {for (final r in results) r.payment.entryId: r};
    return [for (final p in pendingNow()) byId[p.entryId] ?? ReconcileResult(p, Verdict.noEvidence)];
  }

  Future<void> init() async {
    try {
      await source.restore();
    } catch (e) {
      debugPrint('Gmail restore failed: $e');
    }
    notifyListeners();
  }

  Future<void> connect() => _run(() async {
        await source.connect();
        await _scan();
      });

  Future<void> disconnect() => _run(() async {
        await source.disconnect();
        autoConfirmed = const [];
        results = const [];
      });

  Future<void> scan() => _run(_scan);

  /// Pending payments as the matcher sees them. The UPI flow saves a payment with the
  /// ref `BT<µs since epoch>`, so its exact time is known; other entries have only a day.
  List<PendingPayment> pendingNow() => [
        for (final e in app.pendingPayments)
          PendingPayment(
            entryId: e.id!,
            totalPaise: app.originalTotalOf(e),
            day: fromDayKey(e.day),
            paidAt: paidAtOf(e),
            payee: e.payee,
            vpa: e.vpa,
            upiRef: e.upiRef != null && !e.upiRef!.startsWith('BT') ? e.upiRef : null,
          ),
      ];

  static DateTime? paidAtOf(Entry e) {
    final r = e.upiRef;
    if (r == null || !r.startsWith('BT')) return null;
    final us = int.tryParse(r.substring(2));
    return us == null ? null : DateTime.fromMicrosecondsSinceEpoch(us);
  }

  Future<void> _scan() async {
    final pending = pendingNow();
    if (pending.isEmpty) {
      results = const [];
      lastScan = app.clock();
      return;
    }
    final now = app.clock();
    final earliest = pending
        .map((p) => (p.paidAt ?? p.day).subtract(Reconciler.before))
        .reduce((a, b) => a.isBefore(b) ? a : b);
    final from = earliest.isBefore(now.subtract(maxLookBack)) ? now.subtract(maxLookBack) : earliest;
    final mails = await source.fetch(from, now);
    final evidence = [for (final m in mails) ?parser.parse(m)];
    final matched = reconciler.match(pending, evidence);

    final auto = matched.where((r) => r.verdict == Verdict.autoPaid).toList();
    for (final r in auto) {
      await _markPaid(r.payment.entryId, r.evidence?.upiRef);
    }
    autoConfirmed = [...auto, ...autoConfirmed];
    results = matched.where((r) => r.verdict != Verdict.autoPaid).toList();
    lastScan = now;
  }

  /// "Yes, paid" on one result.
  Future<void> confirmPaid(ReconcileResult r) => _run(() async {
        await _markPaid(r.payment.entryId, r.evidence?.upiRef);
      });

  /// "It failed": removes the payment and its split shares. Only on the user's tap.
  Future<void> markFailed(ReconcileResult r) => _run(() async {
        final e = _entry(r.payment.entryId);
        if (e != null) await app.removeEntries(app.paymentOf(e));
      });

  Future<void> _markPaid(int entryId, String? bankRef) async {
    final e = _entry(entryId);
    if (e == null || !e.pending) return;
    await app.markPaid(app.paymentOf(e), bankRef: bankRef);
  }

  Entry? _entry(int id) => app.pendingPayments.where((e) => e.id == id).firstOrNull;

  Future<void> _run(Future<void> Function() job) async {
    if (busy) return;
    busy = true;
    error = null;
    notifyListeners();
    try {
      await job();
    } on GmailNotConnected {
      error = 'Gmail access has expired. Connect again.';
    } catch (e) {
      error = _friendly(e);
      debugPrint('Reconcile: $e');
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  static String _friendly(Object e) {
    final s = '$e';
    if (s.contains('canceled') || s.contains('cancelled')) return 'Sign-in was cancelled.';
    if (s.contains('SocketException') || s.contains('Failed host lookup')) return 'No internet. Try again when online.';
    if (s.contains('clientConfigurationError')) return 'Google sign-in is not set up correctly for this build.';
    return 'Could not check Gmail. Try again.';
  }
}
