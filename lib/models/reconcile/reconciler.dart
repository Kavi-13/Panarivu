import 'payment_email.dart';

/// A payment still waiting for "did it go through?".
class PendingPayment {
  final int entryId;
  final int totalPaise; // what left the account: expense plus its split shares
  final DateTime? paidAt; // exact time the UPI app was opened, when known
  final DateTime day;
  final String? payee;
  final String? vpa;
  final String? upiRef; // bank ref, when the UPI app returned one

  const PendingPayment({
    required this.entryId,
    required this.totalPaise,
    required this.day,
    this.paidAt,
    this.payee,
    this.vpa,
    this.upiRef,
  });
}

enum Verdict {
  /// Amount + time + (payee or UPI ref): knocked off automatically.
  autoPaid,

  /// Evidence agrees on amount and time only, or is ambiguous: one tap to confirm.
  confirmPaid,

  /// A mail says this payment failed. Never applied automatically.
  looksFailed,

  /// Nothing found: the user decides.
  noEvidence,
}

class ReconcileResult {
  final PendingPayment payment;
  final Verdict verdict;
  final PaymentEvidence? evidence;
  const ReconcileResult(this.payment, this.verdict, [this.evidence]);
}

/// Matches pending payments to payment mails (docs/design/reconcile-notes.md):
/// * same amount in paise, always;
/// * time within −2 to +30 minutes of the payment (same day when the time is unknown);
/// * auto knock-off only with amount + time + (payee or UPI ref), and only when exactly
///   one payment and one mail fit, so two ₹50 payments ten minutes apart are never guessed;
/// * a failure is only ever suggested.
/// Each mail is used for at most one payment.
class Reconciler {
  static const before = Duration(minutes: 2);
  static const after = Duration(minutes: 30);

  const Reconciler();

  List<ReconcileResult> match(List<PendingPayment> pending, List<PaymentEvidence> evidence) {
    final candidates = {
      for (final p in pending) p.entryId: [for (final ev in evidence) if (_fits(p, ev)) ev],
    };
    final used = <String>{};
    final out = <int, ReconcileResult>{};

    // Pass 1: strong, unambiguous matches. A mail counts as strong for a payment when
    // payee or ref agree; it is unambiguous when no other pending payment also fits it.
    for (final p in pending) {
      final strong = candidates[p.entryId]!.where((ev) => ev.status == EvidenceStatus.success && _identifies(p, ev)).toList();
      if (strong.length != 1) continue;
      final ev = strong.single;
      final rivals = pending.where((q) => q.entryId != p.entryId && candidates[q.entryId]!.contains(ev) && _identifies(q, ev));
      final refMatch = p.upiRef != null && p.upiRef == ev.upiRef;
      if (rivals.isNotEmpty || p.paidAt == null && !refMatch) continue; // day-only time is too loose without a ref
      out[p.entryId] = ReconcileResult(p, Verdict.autoPaid, ev);
      used.add(ev.messageId);
    }

    // Pass 2: everything else gets a suggestion from the best unused mail.
    for (final p in pending) {
      if (out.containsKey(p.entryId)) continue;
      final left = candidates[p.entryId]!.where((ev) => !used.contains(ev.messageId)).toList()
        ..sort((a, b) => _score(p, b).compareTo(_score(p, a)));
      final ev = left.firstOrNull;
      if (ev == null) {
        out[p.entryId] = ReconcileResult(p, Verdict.noEvidence);
        continue;
      }
      used.add(ev.messageId);
      out[p.entryId] = ReconcileResult(p, ev.status == EvidenceStatus.failed ? Verdict.looksFailed : Verdict.confirmPaid, ev);
    }
    return [for (final p in pending) out[p.entryId]!];
  }

  bool _fits(PendingPayment p, PaymentEvidence ev) {
    if (ev.amountPaise != p.totalPaise) return false;
    if (p.upiRef != null && ev.upiRef != null) return p.upiRef == ev.upiRef;
    final t = p.paidAt;
    if (t == null) return _sameDay(ev.at, p.day);
    return !ev.at.isBefore(t.subtract(before)) && !ev.at.isAfter(t.add(after));
  }

  bool _identifies(PendingPayment p, PaymentEvidence ev) =>
      (p.upiRef != null && p.upiRef == ev.upiRef) ||
      (p.vpa != null && ev.vpa != null && p.vpa!.toLowerCase() == ev.vpa) ||
      nameSimilar(p.payee, ev.payee);

  int _score(PendingPayment p, PaymentEvidence ev) {
    var s = _identifies(p, ev) ? 1000 : 0;
    if (p.paidAt != null) s -= ev.at.difference(p.paidAt!).inMinutes.abs(); // closer is better
    return s;
  }

  static bool _sameDay(DateTime a, DateTime b) => a.year == b.year && a.month == b.month && a.day == b.day;

  /// "SANTHI MILKS" ~ "Santhi Milk Agency": at least half of the shorter name's words
  /// (3+ letters, prefix match either way) appear in the other.
  static bool nameSimilar(String? a, String? b) {
    if (a == null || b == null) return false;
    List<String> words(String s) =>
        s.toLowerCase().replaceAll(RegExp(r'[^a-z0-9 ]'), ' ').split(' ').where((w) => w.length >= 3).toList();
    final x = words(a), y = words(b);
    if (x.isEmpty || y.isEmpty) return false;
    final (short, long) = x.length <= y.length ? (x, y) : (y, x);
    final hits = short.where((w) => long.any((v) => v.startsWith(w) || w.startsWith(v))).length;
    return hits * 2 >= short.length;
  }
}
