import '../ledger.dart';
/// One transaction found in an email: the bank's own record of money leaving or
/// arriving. Pure model: no I/O. Built by [PaymentEmailParser] from a fetched message.
enum EvidenceStatus { success, failed }

enum Direction { out, inward }

class PaymentEvidence {
  final String messageId;
  final DateTime at; // when the mail was received (Gmail internalDate), local time
  final int amountPaise;
  final Direction direction;
  final EvidenceStatus status;
  final String? payee; // other party as written in the mail, e.g. "Euronet Services India Pvt Ltd"
  final String? vpa; // other party's UPI ID, lower case; may be masked: "*********rge2@okpayaxis"
  final String? upiRef; // bank's UPI reference, digits kept as text (leading zeros matter)
  final String sender; // sender address, lower case: "alerts@hdfcbank.bank.in"

  const PaymentEvidence({
    required this.messageId,
    required this.at,
    required this.amountPaise,
    required this.sender,
    this.direction = Direction.out,
    this.status = EvidenceStatus.success,
    this.payee,
    this.vpa,
    this.upiRef,
  });

  bool get isDebit => direction == Direction.out;

  /// "alerts@hdfcbank.bank.in" → "hdfcbank".
  String get senderLabel => sender.split('@').last.split('.').first;
}

/// A message as fetched: enough to parse, nothing kept after.
class RawEmail {
  final String id;
  final String from; // full header: "HDFC Bank InstaAlerts <alerts@hdfcbank.bank.in>"
  final String subject;
  final String body; // plain text (HTML already stripped)
  final DateTime receivedAt;
  const RawEmail({required this.id, required this.from, required this.subject, required this.body, required this.receivedAt});

  /// Just the address, lower case.
  String get senderAddress {
    final m = RegExp(r'<([^>]+)>').firstMatch(from);
    return (m?.group(1) ?? from).trim().toLowerCase();
  }
}

/// Bank mail sync settings helpers (pure).
class MailSync {
  /// Senders filled in the first time sync is turned on. HDFC is the only bank whose
  /// alert format is verified with real mails (docs/design/reconcile-notes.md).
  static const defaultSenders = ['alerts@hdfcbank.bank.in'];

  /// Unknown mails younger than this stay "New" (not saved), so a payment the user is
  /// about to log by hand isn't counted twice.
  static const grace = Duration(hours: 1);

  static final _email = RegExp(r'^[a-z0-9._%+\-]+@[a-z0-9\-]+(\.[a-z0-9\-]+)+$');

  /// "a@x.in, B@Y.IN ,,bad" → valid (lower case, unique, in order) and invalid parts.
  static ({List<String> valid, List<String> invalid}) parseSenders(String csv) {
    final valid = <String>[], invalid = <String>[];
    for (final part in csv.split(',').map((p) => p.trim().toLowerCase()).where((p) => p.isNotEmpty)) {
      if (!_email.hasMatch(part)) {
        invalid.add(part);
      } else if (!valid.contains(part)) {
        valid.add(part);
      }
    }
    return (valid: valid, invalid: invalid);
  }

  /// "Kaviraj P.R, kavi7344@ptyes" → trimmed, lower case, unique names / UPI IDs.
  static List<String> parseSelf(String csv) =>
      {for (final p in csv.split(',')) p.trim().toLowerCase()}.where((p) => p.length >= 3).toList();

  /// A mail to or from one of the user's own names / UPI IDs is a self transfer.
  /// Strict, because a skipped mail is never read again:
  /// * a UPI ID matches exactly, or a masked one ("******7344@ptyes") shows at least
  ///   [selfVisible] characters that end the ID, on the same handle;
  /// * a name matches the WHOLE payee name, ignoring case, spaces, dots and word order
  ///   ("Kaviraj P.R" ~ "KAVIRAJ P R" ~ "P.R KAVIRAJ"), never "KAVIRAJ S" or "Kaviraj Stores".
  static bool isSelfTransfer(PaymentEvidence ev, List<String> self) {
    List<String> words(String s) => (s.toLowerCase().split(RegExp(r'[^a-z0-9]+')).where((w) => w.isNotEmpty).toList()..sort());
    String joined(String s) => s.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
    for (final t in self) {
      if (t.contains('@')) {
        if (_selfVpa(t, ev.vpa)) return true;
        continue;
      }
      final payee = ev.payee;
      if (payee == null || joined(t).length < 3) continue;
      if (joined(t) == joined(payee) || words(t).join(' ') == words(payee).join(' ')) return true;
    }
    return false;
  }

  /// Paid you back: the one person who owes you at least [amountPaise] and whose saved
  /// name fits [payee] (the name the bank wrote). Every word of the saved name must be a
  /// whole word of [payee], in any order and case; a one-letter word ("Suresh M") may
  /// stand for a written-out one ("SURESH MANI"). Extra words on the bank side are fine.
  /// Two people fit, or none: null (a suggestion is never a guess).
  static const _businessWords = {
    'traders', 'trading', 'enterprises', 'enterprise', 'stores', 'store', 'shop', 'mart', 'agency', 'agencies',
    'services', 'service', 'ltd', 'limited', 'pvt', 'private', 'llp', 'inc', 'co', 'company', 'corporation',
    'industries', 'solutions', 'technologies', 'tech', 'bank', 'insurance', 'finance', 'hotel', 'restaurant',
    'bhavan', 'hospital', 'pharmacy', 'medicals', 'motors', 'textiles', 'jewellers', 'foods', 'supermarket',
    'refund', 'salary', 'payroll', 'cashback', 'interest', 'dividend',
  };

  static PersonBalance? paidBackBy(String? payee, int amountPaise, List<PersonBalance> owing) {
    if (payee == null) return null;
    List<String> words(String s) => s.toLowerCase().split(RegExp(r'[^a-z0-9]+')).where((w) => w.isNotEmpty).toList();
    final written = words(payee);
    // A shop or company (a refund, a salary) is never a friend paying you back.
    if (written.any(_businessWords.contains)) return null;
    bool fits(String name) {
      final mine = words(name);
      // "Ravi" alone could be anyone: only a short personal name ("RAVI", "RAVI KUMAR").
      if (mine.length == 1 && written.length > 2) return false;
      if (mine.join().length < 3) return false;
      if (!mine.any((w) => w.length >= 3 && written.contains(w))) return false; // initials alone never fit
      final left = [...written];
      for (final w in mine) {
        final i = left.indexWhere((x) => x == w || (w.length == 1 && x.startsWith(w)));
        if (i < 0) return false;
        left.removeAt(i);
      }
      return true;
    }

    final hits = [for (final b in owing) if (b.owesYou >= amountPaise && fits(b.person.name)) b];
    return hits.length == 1 ? hits.single : null;
  }

  static const selfVisible = 4;

  static bool _selfVpa(String mine, String? fromMail) {
    if (fromMail == null) return false;
    final m = fromMail.toLowerCase();
    if (!m.contains('*')) return m == mine;
    final at = m.lastIndexOf('@');
    final visible = m.substring(0, at < 0 ? m.length : at).replaceFirst(RegExp(r'^\*+'), '');
    return visible.length >= selfVisible && vpaMatches(mine, m);
  }
}

/// Reads UPI alerts from Indian banks. Deliberately strict: a mail becomes evidence
/// only when it names a rupee amount AND says money was debited, credited, or that a
/// payment failed. OTPs, offers and statements are skipped.
class PaymentEmailParser {
  const PaymentEmailParser();

  // ₹ 1,234.50 · Rs.50 · Rs 50.00 · INR 1,00,000
  static final _amount = RegExp(r'(?:₹|\bRs\.?|\bINR)\s*([0-9][0-9,]*(?:\.[0-9]{1,2})?)', caseSensitive: false);
  static final _debit = RegExp(
      r'\b(debited|deducted|spent|withdrawn|paid|payment of|transferred to|money sent|payment successful)\b',
      caseSensitive: false);
  static final _credit = RegExp(r'\b(credited|received|deposited)\b', caseSensitive: false);
  static final _failed = RegExp(
      r'\b(failed|declined|unsuccessful|could not be processed|not successful|has been reversed)\b',
      caseSensitive: false);
  // Your own account named next to the verb: these decide the direction before the
  // generic words ("A payment of Rs 5,000 has been credited to your account" is money in).
  static final _creditToYou = RegExp(
      r'credited\s+(?:to|in|into)\s+your\b|\byour\s+(?:a/c|ac|account)\b[^.]{0,60}?\bcredited\b|\bcredited\s+with\b',
      caseSensitive: false);
  static final _debitFromYou = RegExp(
      r'debited\s+from\s+your\b|\byour\s+(?:a/c|ac|account)\b[^.]{0,60}?\bdebited\b|\b(?:is|has been)\s+debited\b',
      caseSensitive: false);
  // A promise, not a transaction: "your refund will be credited in 5-7 days".
  static final _future = RegExp(r'\bwill be\s+(?:credited|debited|refunded|reversed|processed)\b', caseSensitive: false);
  static final _noise = RegExp(
      r'\b(otp|one time password|statement|e-statement|offer|emi available|pre-approved|kyc|password)\b',
      caseSensitive: false);
  // "UPI transaction reference no.: 00296114" · "UPI Reference No.: 830200000002" ·
  // "reference number is 137244521366" · "RRN 123456789012" · "UTR: …". 6–22 digits.
  static final _ref = RegExp(
      r'(?:\bref(?:erence)?(?:\s*(?:no|number|id))?|\brrn|\butr|\btxn\s*id|\btransaction\s*id)\.?\s*(?:is)?\s*[:\-#]?\s*([0-9]{6,22})\b',
      caseSensitive: false);
  // A UPI handle: optional mask (*), then local part, @, a handle with no dot
  // (e-mail addresses like alerts@hdfcbank.net have a dot after the @).
  static final _vpa = RegExp(r'(\**[a-z0-9][a-z0-9.\-_]{0,255}@[a-z][a-z0-9]{1,64})(?![a-z0-9.\-_@]*\.[a-z])',
      caseSensitive: false);
  static final _vpaKeyword = RegExp(r'\bVPA\s*:?\s*(\**[a-z0-9][a-z0-9.\-_]{0,255}@[a-z][a-z0-9]{1,64})\b', caseSensitive: false);
  // HDFC new: "towards VPA x@y (Euronet Services India Pvt Ltd) on"
  static final _payeeParen = RegExp(r'@[a-z][a-z0-9]{1,64}\s*\(([^)]{2,80})\)', caseSensitive: false);
  // HDFC credit: "Sender: EKART (VPA: ekart2.payu@axisbank)"
  static final _payeeSender = RegExp(r'\b(?:sender|remitter|from)\s*:\s*([^(\n]{2,80}?)\s*\(\s*VPA', caseSensitive: false);
  // HDFC legacy: "to VPA x@y Aflatoon Khan on 05-05-26"
  static final _payeeAfterVpa =
      RegExp(r'@[a-z][a-z0-9]{1,64}\s+([A-Za-z][A-Za-z0-9 &.\x27-]{1,60}?)\s+(?:on|dated|ref\w*)\b', caseSensitive: false);
  // UPI-app style: "Paid ₹50 to SANTHI MILKS via UPI"
  static final _payeeTo = RegExp(r'\b(?:to|towards)\s+([A-Za-z][A-Za-z0-9 &.\x27-]{1,60}?)\s*(?:\(|on\b|via\b|using\b|from\b|ref\w*\b|upi\b|\.|,|$)',
      caseSensitive: false);

  PaymentEvidence? parse(RawEmail m) {
    final text = '${m.subject}\n${m.body}'.replaceAll(RegExp(r'\s+'), ' ');
    final amount = _firstAmount(text);
    if (amount == null || amount <= 0) return null;
    // An OTP or statement mail mentions amounts but is not a transaction.
    if (_noise.hasMatch(m.subject) && !_ref.hasMatch(text)) return null;

    // Failure words count in the subject or near the amount, not in a footer like
    // "in case of failed transactions the amount is auto-reversed".
    final at = _amount.firstMatch(text)!.start;
    final near = text.substring((at - 120).clamp(0, text.length), (at + 160).clamp(0, text.length));
    final failed = _failed.hasMatch(m.subject) || _failed.hasMatch(near);
    if (!failed && _future.hasMatch(text)) return null;
    final debit = _debit.firstMatch(text);
    final credit = _credit.firstMatch(text);
    if (!failed && debit == null && credit == null) return null;
    final bool out;
    if (failed) {
      out = true; // a failed payment is a debit that didn't happen
    } else if (_creditToYou.hasMatch(text) != _debitFromYou.hasMatch(text)) {
      out = _debitFromYou.hasMatch(text);
    } else {
      // "debited from your account ... credited to beneficiary": whichever comes first.
      out = credit == null || (debit != null && debit.start < credit.start);
    }
    // ₹1–2 credits are account-verification pings (Google Play, payment gateways).
    if (!out && amount <= 200) return null;

    final vpa = (_vpaKeyword.firstMatch(text) ?? _vpa.firstMatch(text))?.group(1)?.toLowerCase();
    return PaymentEvidence(
      messageId: m.id,
      at: m.receivedAt,
      amountPaise: amount,
      direction: out ? Direction.out : Direction.inward,
      status: failed ? EvidenceStatus.failed : EvidenceStatus.success,
      sender: m.senderAddress,
      upiRef: _ref.firstMatch(text)?.group(1),
      vpa: vpa,
      payee: _payee(text, vpa != null),
    );
  }

  static int? _firstAmount(String text) {
    final x = _amount.firstMatch(text);
    if (x == null) return null;
    final s = x.group(1)!.replaceAll(',', '');
    final parts = s.split('.');
    final rupees = int.tryParse(parts[0]);
    if (rupees == null) return null;
    final frac = parts.length > 1 ? parts[1].padRight(2, '0') : '00';
    return rupees * 100 + int.parse(frac);
  }

  static String? _payee(String text, bool hasVpa) {
    final raw = _payeeSender.firstMatch(text)?.group(1) ??
        (hasVpa ? (_payeeParen.firstMatch(text) ?? _payeeAfterVpa.firstMatch(text))?.group(1) : null) ??
        _payeeTo.firstMatch(text)?.group(1);
    if (raw == null) return null;
    final p = raw.trim();
    // "to your account", "to VPA", "to A/c XX1234" are not payee names.
    if (RegExp(r'^(your|vpa|a/c|ac\b|account|beneficiary|the\b|you\b|xx)', caseSensitive: false).hasMatch(p)) return null;
    return p;
  }
}

/// UPI ID comparison that understands bank masking: "*********rge2@okpayaxis"
/// matches "euronetrecharge2@okpayaxis" (same handle, visible tail agrees). Needs at
/// least 3 visible characters so a mostly-hidden ID never matches by accident.
bool vpaMatches(String? known, String? fromMail) {
  if (known == null || fromMail == null) return false;
  final k = known.toLowerCase(), m = fromMail.toLowerCase();
  if (!m.contains('*')) return k == m;
  final (kl, kh) = _split(k);
  final (ml, mh) = _split(m);
  if (kh != mh) return false;
  final visible = ml.replaceFirst(RegExp(r'^\*+'), '');
  return visible.length >= 3 && kl.endsWith(visible) && kl.length > visible.length;
}

(String, String) _split(String v) {
  final i = v.lastIndexOf('@');
  return i < 0 ? (v, '') : (v.substring(0, i), v.substring(i + 1));
}
