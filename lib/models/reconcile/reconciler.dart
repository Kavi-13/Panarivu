import 'payment_email.dart';

/// A payment still waiting for "did it go through?".
class PendingPayment {
  final int entryId;
  final int totalPaise; // what left the account: expense plus its split shares
  final DateTime? paidAt; // exact time the UPI app was opened, when known
  final DateTime day;
  final String? payee;
  final String? vpa; // from the scanned QR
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

/// An entry already in Panarivu (not pending). A mail that matches one is not "unknown".
class KnownEntry {
  final int entryId;
  final Direction direction;
  final int totalPaise;
  final DateTime day;

  /// Last day it covers: a bulk split (salary spread over the month) runs to its last day.
  final DateTime until;
  final String? upiRef;
  KnownEntry({required this.entryId, required this.direction, required this.totalPaise, required this.day, DateTime? until, this.upiRef})
      : until = until ?? day;
}

enum Verdict {
  /// Amount + time + (payee, UPI ID or ref), with no doubt about which mail: knocked off.
  autoPaid,

  /// Amount and time agree but nothing names the payee, or it is ambiguous: one tap.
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

class ReconcileOutcome {
  /// One result per pending payment, in the order given.
  final List<ReconcileResult> pending;

  /// Successful debits/credits with no entry in Panarivu: the user tags a category.
  final List<PaymentEvidence> unknown;

  /// Mails a saved entry explains, with that entry's id. The caller marks them used (and
  /// stamps the entry with the mail's ref) so one entry never explains a second mail.
  final List<(int entryId, PaymentEvidence ev)> absorbed;
  const ReconcileOutcome(this.pending, this.unknown, [this.absorbed = const []]);
}

/// Matches pending payments to bank mails (docs/design/reconcile-notes.md).
///
/// * Mails already used in an earlier scan must be removed by the caller (`mail_links`),
///   so a mail that confirmed the first ₹50 can never confirm the second.
/// * Same amount in paise, always; mail received −2 to +30 minutes from the payment
///   (same day when the payment time is unknown).
/// * Auto knock-off needs amount + time + (UPI ID, payee or ref). Payments and mails that
///   could be swapped (two ₹50 to the same shop) form a group: when the group has as many
///   mails as payments they are paired in time order; otherwise nothing is guessed.
/// * Each mail serves at most one payment or entry. A failure is only ever suggested.
class Reconciler {
  static const before = Duration(minutes: 2);
  static const after = Duration(minutes: 30);

  const Reconciler();

  ReconcileOutcome match(List<PendingPayment> pending, List<PaymentEvidence> evidence, {List<KnownEntry> known = const []}) {
    final debits = evidence.where((e) => e.isDebit).toList();
    final fits = {for (final p in pending) p.entryId: debits.where((ev) => _fits(p, ev)).toList()};
    final used = <String>{};
    final out = <int, ReconcileResult>{};

    // Pass 1: strong matches (payee / UPI ID / ref agree), by group.
    final strong = {
      for (final p in pending)
        p.entryId: fits[p.entryId]!.where((ev) => ev.status == EvidenceStatus.success && _identifies(p, ev)).toList(),
    };
    for (final group in _groups(pending, strong)) {
      final mails = {for (final p in group) ...strong[p.entryId]!}.toList()..sort((a, b) => a.at.compareTo(b.at));
      if (mails.isEmpty || mails.length != group.length) continue;
      group.sort((a, b) => (a.paidAt ?? a.day).compareTo(b.paidAt ?? b.day));
      final pairs = [for (var i = 0; i < group.length; i++) (group[i], mails[i])];
      // Every pair must still fit, and a day-only payment needs the ref to be sure.
      final sure = pairs.every((x) => strong[x.$1.entryId]!.contains(x.$2) && (x.$1.paidAt != null || _refMatch(x.$1, x.$2)));
      if (!sure) continue;
      for (final (p, ev) in pairs) {
        out[p.entryId] = ReconcileResult(p, Verdict.autoPaid, ev);
        used.add(ev.messageId);
      }
    }

    // Pass 2: suggestions. All remaining (payment, mail) pairs are ranked together and
    // handed out best-first, so in "₹50 at 9:00, ₹50 at 9:20, one mail at 9:21" the
    // mail goes to the 9:20 payment, not to whichever payment comes first in the list.
    final pairs = [
      for (final p in pending)
        if (!out.containsKey(p.entryId))
          for (final ev in fits[p.entryId]!)
            if (!used.contains(ev.messageId)) (p: p, ev: ev, score: _score(p, ev)),
    ]..sort((a, b) => b.score.compareTo(a.score));
    for (final x in pairs) {
      if (out.containsKey(x.p.entryId) || used.contains(x.ev.messageId)) continue;
      used.add(x.ev.messageId);
      out[x.p.entryId] =
          ReconcileResult(x.p, x.ev.status == EvidenceStatus.failed ? Verdict.looksFailed : Verdict.confirmPaid, x.ev);
    }
    // Pass 2b: a late mail (after the +30 min window) on the payment's day or the next,
    // same amount, nothing else found: only ever a one-tap suggestion. Without this the
    // mail would become an Unknown entry while the payment stays pending (counted twice).
    final late = [
      for (final p in pending)
        if (!out.containsKey(p.entryId))
          for (final ev in debits)
            if (!used.contains(ev.messageId) && ev.status == EvidenceStatus.success && _lateFits(p, ev))
              (p: p, ev: ev, score: _score(p, ev)),
    ]..sort((a, b) => b.score.compareTo(a.score));
    for (final x in late) {
      if (out.containsKey(x.p.entryId) || used.contains(x.ev.messageId)) continue;
      used.add(x.ev.messageId);
      out[x.p.entryId] = ReconcileResult(x.p, Verdict.confirmPaid, x.ev);
    }
    for (final p in pending) {
      out.putIfAbsent(p.entryId, () => ReconcileResult(p, Verdict.noEvidence));
    }

    // Pass 3: mails nobody claimed and no saved entry explains → unknown.
    final unknown = <PaymentEvidence>[];
    final absorbed = <int>{};
    final pairsKnown = <(int, PaymentEvidence)>[];
    final rest = evidence.where((ev) => !used.contains(ev.messageId) && ev.status == EvidenceStatus.success).toList()
      ..sort((a, b) => a.at.compareTo(b.at));
    for (final ev in rest) {
      final k = known.where((k) => !absorbed.contains(k.entryId) && _explains(k, ev)).toList()
        ..sort((a, b) => (b.upiRef != null && b.upiRef == ev.upiRef ? 1 : 0).compareTo(a.upiRef != null && a.upiRef == ev.upiRef ? 1 : 0));
      if (k.isNotEmpty) {
        absorbed.add(k.first.entryId);
        pairsKnown.add((k.first.entryId, ev));
      } else {
        unknown.add(ev);
      }
    }
    return ReconcileOutcome([for (final p in pending) out[p.entryId]!], unknown.reversed.toList(), pairsKnown);
  }

  /// Payments linked through shared strong mails (connected components).
  List<List<PendingPayment>> _groups(List<PendingPayment> pending, Map<int, List<PaymentEvidence>> strong) {
    final seen = <int>{};
    final groups = <List<PendingPayment>>[];
    for (final p in pending) {
      if (seen.contains(p.entryId) || strong[p.entryId]!.isEmpty) continue;
      final group = <PendingPayment>[];
      final queue = [p];
      seen.add(p.entryId);
      while (queue.isNotEmpty) {
        final x = queue.removeLast();
        group.add(x);
        final mails = strong[x.entryId]!.map((e) => e.messageId).toSet();
        for (final q in pending) {
          if (!seen.contains(q.entryId) && strong[q.entryId]!.any((e) => mails.contains(e.messageId))) {
            seen.add(q.entryId);
            queue.add(q);
          }
        }
      }
      groups.add(group);
    }
    return groups;
  }

  bool _fits(PendingPayment p, PaymentEvidence ev) {
    if (ev.amountPaise != p.totalPaise) return false;
    if (p.upiRef != null && ev.upiRef != null) return p.upiRef == ev.upiRef;
    final t = p.paidAt;
    if (t == null) return _sameDay(ev.at, p.day);
    return !ev.at.isBefore(t.subtract(before)) && !ev.at.isAfter(t.add(after));
  }

  /// Same amount, the mail on the payment's day or the next, not before the payment.
  bool _lateFits(PendingPayment p, PaymentEvidence ev) {
    if (ev.amountPaise != p.totalPaise) return false;
    if (p.upiRef != null && ev.upiRef != null) return p.upiRef == ev.upiRef;
    final t = p.paidAt ?? p.day;
    if (ev.at.isBefore(t.subtract(before))) return false;
    final d = DateTime(ev.at.year, ev.at.month, ev.at.day);
    return !d.isAfter(DateTime(p.day.year, p.day.month, p.day.day + 1));
  }

  static bool _refMatch(PendingPayment p, PaymentEvidence ev) => p.upiRef != null && p.upiRef == ev.upiRef;

  bool _identifies(PendingPayment p, PaymentEvidence ev) =>
      _refMatch(p, ev) || vpaMatches(p.vpa, ev.vpa) || nameSimilar(p.payee, ev.payee);

  int _score(PendingPayment p, PaymentEvidence ev) {
    var s = _identifies(p, ev) ? 100000 : 0;
    if (ev.status == EvidenceStatus.success) s += 10000; // a retry that went through beats the failed try
    if (p.paidAt != null) s -= ev.at.difference(p.paidAt!).inSeconds.abs().clamp(0, 9999); // closer is better
    return s;
  }

  /// A saved entry explains a mail: same ref, or same direction + amount with the mail
  /// on the entry's day (a bulk split: any of its days), or the day before for a mail
  /// that arrived after midnight.
  static bool _explains(KnownEntry k, PaymentEvidence ev) {
    // Both carry a bank ref: they are the same transaction only if the refs agree.
    if (k.upiRef != null && ev.upiRef != null) return k.upiRef == ev.upiRef;
    if (k.direction != ev.direction || k.totalPaise != ev.amountPaise) return false;
    final d = DateTime(ev.at.year, ev.at.month, ev.at.day);
    // One entry: mail on its day or the next (a late mail after midnight).
    // A bulk split: mail from the day before it starts to the day after it ends.
    final from = k.until == k.day ? k.day : DateTime(k.day.year, k.day.month, k.day.day - 1);
    final to = DateTime(k.until.year, k.until.month, k.until.day + 1);
    return !d.isBefore(from) && !d.isAfter(to);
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
