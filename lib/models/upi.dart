/// UPI payment QRs: reading a scanned QR and the text of the QR image shared to the
/// UPI app. Pure Dart, no I/O.
///
/// UPI apps block `upi://pay` links opened by another app ("UPI risk policy"), so
/// Pay & log shares a QR image instead. A share returns no result: the user always
/// confirms whether the payment went through.
library;

final _vpa = RegExp(r'^[A-Za-z0-9.\-_]{2,256}@[A-Za-z][A-Za-z0-9.\-]{1,64}$');

/// A person or shop that can be paid by UPI ID (VPA).
class UpiPayee {
  final String vpa;
  final String name;

  /// Merchant category code from a shop QR; `null` or `0000` means a person.
  final String? merchantCode;

  /// Amount fixed by the QR (dynamic QR at a till), in paise; `null` when the payer types it.
  final int? fixedAmountPaise;

  /// Every parameter of the scanned QR (lower-case keys).
  final Map<String, String> qrParams;

  /// The scanned text as is, sent back unchanged (re-encoding can break a signed shop QR).
  final String? rawQr;

  const UpiPayee({required this.vpa, required this.name, this.merchantCode, this.fixedAmountPaise, this.qrParams = const {}, this.rawQr});

  bool get isMerchant => merchantCode != null && merchantCode != '0000';
  bool get isSigned => qrParams.containsKey('sign');

  static bool validVpa(String s) => _vpa.hasMatch(s.trim());

  /// Payee typed by hand (UPI ID + optional name).
  factory UpiPayee.manual(String vpa, [String name = '']) {
    final v = vpa.trim();
    return UpiPayee(vpa: v, name: name.trim().isEmpty ? v.split('@').first : name.trim());
  }

  /// Reads a scanned QR. Returns null when it is not a usable UPI payment QR.
  static UpiPayee? fromQr(String raw) {
    final text = raw.trim();
    if (!text.toLowerCase().startsWith('upi://pay')) return null;
    final Uri uri;
    try {
      uri = Uri.parse(text);
    } on FormatException {
      return null;
    }
    // Keys are case-insensitive in practice (PA=, Pa=); keep the first of each.
    final params = <String, String>{};
    try {
      for (final e in uri.queryParametersAll.entries) {
        params.putIfAbsent(e.key.toLowerCase(), () => e.value.isEmpty ? '' : e.value.first);
      }
    } on FormatException {
      return null;
    }
    final vpa = params['pa']?.trim() ?? '';
    if (!validVpa(vpa)) return null;
    final name = (params['pn'] ?? '').trim();
    return UpiPayee(
      vpa: vpa,
      name: name.isEmpty ? vpa.split('@').first : name,
      merchantCode: params['mc'],
      fixedAmountPaise: parseUpiAmount(params['am']),
      qrParams: params,
      rawQr: text,
    );
  }
}

/// "150", "150.5", "150.50" → paise. Null for blank or invalid (or ≤ 0).
int? parseUpiAmount(String? s) {
  if (s == null) return null;
  final m = RegExp(r'^\s*(\d{1,9})(?:\.(\d{1,2}))?\s*$').firstMatch(s);
  if (m == null) return null;
  final paise = int.parse(m[1]!) * 100 + int.parse((m[2] ?? '0').padRight(2, '0'));
  return paise > 0 ? paise : null;
}

String _rupees(int paise) => '${paise ~/ 100}.${(paise % 100).toString().padLeft(2, '0')}';

/// The text put into the QR image that is shared to the UPI app (Pay & log).
///
/// A scanned QR is kept exactly as scanned. Only a missing amount is added, and
/// only when the QR is not signed: a shop's signed QR is never changed (adding a
/// field could break its signature), so the amount is typed in the UPI app instead.
/// A payee typed by hand becomes a plain `upi://pay` with the amount.
String qrTextForImage(UpiPayee payee, {required int amountPaise}) {
  final raw = payee.rawQr;
  if (raw == null) {
    return 'upi://pay?${_query({'pa': payee.vpa, 'pn': payee.name, 'am': _rupees(amountPaise), 'cu': 'INR'})}';
  }
  if (payee.isSigned || payee.fixedAmountPaise != null) return raw;
  // a blank, zero or broken "am=" in the QR is replaced, never sent twice
  final base = raw
      .replaceAllMapped(RegExp(r'([?&])am=[^&]*(&|$)', caseSensitive: false), (m) => m[1]!)
      .replaceAll(RegExp(r'[?&]$'), '');
  return '$base${base.contains('?') ? '&' : '?'}am=${_rupees(amountPaise)}';
}

/// True when the UPI app will ask for the amount itself (signed QR without one).
bool amountTypedInUpiApp(UpiPayee payee) => payee.rawQr != null && payee.isSigned && payee.fixedAmountPaise == null;

String _enc(String v) => Uri.encodeComponent(v).replaceAll('%40', '@');
String _query(Map<String, String> m) => m.entries.map((e) => '${e.key}=${_enc(e.value)}').join('&');
