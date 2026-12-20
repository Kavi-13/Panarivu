/// One payment found in an email: the bank's or UPI app's own record of a debit.
/// Pure model: no I/O. Built by [PaymentEmailParser] from a fetched message.
enum EvidenceStatus { success, failed }

class PaymentEvidence {
  final String messageId;
  final DateTime at; // when the mail was received (Gmail internalDate), local time
  final int amountPaise;
  final EvidenceStatus status;
  final String? payee; // as written in the mail, e.g. "SANTHI MILKS"
  final String? vpa; // UPI ID, lower case
  final String? upiRef; // 12-digit UPI reference (RRN) when present
  final String sender;

  const PaymentEvidence({
    required this.messageId,
    required this.at,
    required this.amountPaise,
    required this.status,
    required this.sender,
    this.payee,
    this.vpa,
    this.upiRef,
  });
}

/// A message as fetched: enough to parse, nothing kept after.
class RawEmail {
  final String id;
  final String from;
  final String subject;
  final String body; // plain text (HTML already stripped)
  final DateTime receivedAt;
  const RawEmail({required this.id, required this.from, required this.subject, required this.body, required this.receivedAt});
}

/// Reads debit alerts from Indian banks and UPI apps. Deliberately strict: a mail
/// becomes evidence only when it names a rupee amount AND says money left the
/// account (or that a payment failed). Credits, OTPs, offers and statements are skipped.
class PaymentEmailParser {
  const PaymentEmailParser();

  // ₹ 1,234.50 · Rs.50 · Rs 50.00 · INR 1,00,000
  static final _amount = RegExp(r'(?:₹|\bRs\.?|\bINR)\s*([0-9]{1,3}(?:,[0-9]{2,3})*(?:\.[0-9]{1,2})?|[0-9]+(?:\.[0-9]{1,2})?)',
      caseSensitive: false);
  static final _debit = RegExp(
      r'\b(debited|deducted|spent|withdrawn|paid|sent|payment of|transferred to|money sent|payment successful|transaction successful)\b',
      caseSensitive: false);
  static final _failed = RegExp(
      r'\b(failed|declined|unsuccessful|could not be processed|not successful|has been reversed|reversed|refunded|cancelled)\b',
      caseSensitive: false);
  static final _creditOnly = RegExp(r'\b(credited|received|deposited|added to your)\b', caseSensitive: false);
  static final _noise = RegExp(
      r'\b(otp|one time password|statement|e-statement|offer|cashback offer|emi available|pre-approved|kyc|password)\b',
      caseSensitive: false);
  // UPI ref / RRN / UTR: the 12-digit NPCI reference.
  static final _ref = RegExp(
      r'(?:upi\s*(?:transaction\s*)?(?:ref(?:erence)?|txn|transaction)\.?\s*(?:no\.?|number|id)?|rrn|utr(?:\s*no\.?)?|reference\s*(?:no\.?|number))\s*[:\-#]?\s*(?:is\s*)?([0-9]{12})',
      caseSensitive: false);
  // A UPI handle has no dot after the @ (x@okaxis); an e-mail address does (x@bank.net).
  static final _vpa = RegExp(r'\b([a-z0-9.\-_]{2,256}@[a-z][a-z0-9]{2,64})(?![a-z0-9.\-_@]*\.[a-z])', caseSensitive: false);
  // "to VPA x@y SANTHI MILKS on", "Paid ₹50 to SANTHI MILKS", "towards SANTHI MILKS"
  static final _payeeAfterVpa =
      RegExp(r'@[a-z][a-z0-9]{2,64}\s+([A-Za-z][A-Za-z0-9 &.\x27-]{1,60}?)\s+(?:on|dated|at|\.|ref|upi)\b', caseSensitive: false);
  static final _payeeTo = RegExp(r'\b(?:to|towards)\s+([A-Za-z][A-Za-z0-9 &.\x27-]{1,60}?)\s*(?:\(|on\b|via\b|using\b|from\b|ref\b|upi\b|\.|,|$)',
      caseSensitive: false);

  PaymentEvidence? parse(RawEmail m) {
    final text = '${m.subject}\n${m.body}'.replaceAll(RegExp(r'\s+'), ' ');
    final amount = _firstAmount(text);
    if (amount == null || amount <= 0) return null;

    final failed = _failed.hasMatch(text);
    final debit = _debit.hasMatch(text);
    if (!failed && !debit) return null; // e.g. "₹500 credited to your account"
    // An OTP or statement mail mentions amounts but is not a payment.
    if (_noise.hasMatch(m.subject) && !_ref.hasMatch(text)) return null;
    // "debited ... credited to beneficiary" is a debit; a subject that only says
    // "credited" is money coming in, even if the body says "sent by".
    if (_creditOnly.hasMatch(m.subject) && !_debit.hasMatch(m.subject) && !failed) return null;

    final vpa = _vpa.firstMatch(text)?.group(1)?.toLowerCase();
    return PaymentEvidence(
      messageId: m.id,
      at: m.receivedAt,
      amountPaise: amount,
      status: failed ? EvidenceStatus.failed : EvidenceStatus.success,
      sender: m.from,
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
    final raw = (hasVpa ? _payeeAfterVpa.firstMatch(text)?.group(1) : null) ?? _payeeTo.firstMatch(text)?.group(1);
    if (raw == null) return null;
    final p = raw.trim();
    // "to your account", "to VPA", "to A/c XX1234" are not payee names.
    if (RegExp(r'^(your|vpa|a/c|ac|account|beneficiary|the|you|xx)', caseSensitive: false).hasMatch(p)) return null;
    return p;
  }

}
