import 'dart:convert';

import 'package:google_sign_in/google_sign_in.dart';
import 'package:google_sign_in_platform_interface/google_sign_in_platform_interface.dart'
    show AuthorizationRequestDetails, ClientAuthorizationTokensForScopesParameters, GoogleSignInPlatform;
import 'package:http/http.dart' as http;

import '../models/reconcile/payment_email.dart';

/// Where payment mails come from. [GmailSource] for the app; tests use a fake.
abstract class PaymentEmailSource {
  /// False when this build has no Google client ID (feature hidden).
  bool get available;

  /// The signed-in address, or null.
  String? get account;

  /// Restores an earlier connection silently, never showing UI: when Google still
  /// holds the Gmail grant, [account] (the address saved at connect) is connected.
  Future<void> restore({String? account});

  /// Asks the user to pick an account and allow read-only Gmail access.
  Future<void> connect();

  /// Forgets the account and revokes access.
  Future<void> disconnect();

  /// Ids of mails from one of [senders] received in [from, to], newest first, at most
  /// [max]. One cheap call per 100 ids.
  Future<List<String>> listIds(DateTime from, DateTime to, List<String> senders, {int max = 300});

  /// One full message.
  Future<RawEmail> get(String id);
}

class GmailNotConnected implements Exception {
  const GmailNotConnected();
  @override
  String toString() => 'Gmail is not connected';
}

/// Reads Gmail on the phone through the Gmail REST API with the `gmail.readonly`
/// scope. Mail is parsed in memory and never stored or sent anywhere else; the
/// token stays with Google Play services.
///
/// Needs a Google Cloud project with the Gmail API on, an Android OAuth client for
/// this package + signing SHA-1, and a Web client whose ID is passed at build time:
/// `--dart-define=GMAIL_WEB_CLIENT_ID=xxxx.apps.googleusercontent.com`.
class GmailSource implements PaymentEmailSource {
  static const scope = 'https://www.googleapis.com/auth/gmail.readonly';
  static const _clientId = String.fromEnvironment('GMAIL_WEB_CLIENT_ID');
  static const _api = 'https://gmail.googleapis.com/gmail/v1/users/me';

  /// Gmail search: mail from any of [senders] received in [from, to]. Epoch seconds keep
  /// the window exact (plain dates mean midnight Pacific; Gmail API filtering guide).
  static String query(DateTime from, DateTime to, List<String> senders) =>
      '{${[for (final s in senders) 'from:$s'].join(' ')}} '
      'after:${from.millisecondsSinceEpoch ~/ 1000} before:${to.millisecondsSinceEpoch ~/ 1000 + 1}';

  /// [authHeaders] replaces Google sign-in in tests.
  GmailSource({http.Client? client, Future<Map<String, String>> Function()? authHeaders})
      : _http = client ?? http.Client(),
        _testHeaders = authHeaders;

  final http.Client _http;
  final Future<Map<String, String>> Function()? _testHeaders;
  final _signIn = GoogleSignIn.instance;
  GoogleSignInAccount? _user; // only right after connect(); null after a reopen
  String? _account;
  bool _initialised = false;

  @override
  bool get available => _clientId.isNotEmpty;

  @override
  String? get account => _account;

  Future<void> _init() async {
    if (_initialised) return;
    await _signIn.initialize(serverClientId: _clientId);
    _initialised = true;
  }

  /// The Gmail grant is checked on its own: reading mail needs authorization, not a
  /// sign-in. (attemptLightweightAuthentication() shows Google's account sheet on Android
  /// when it can't sign in silently, which looked like a login loop on every reopen.)
  /// Every silent request names the saved address, so the token is that account's (not
  /// whichever account Android picks) and disconnect() can revoke it. No saved address
  /// (disconnected, or connected before 1.13): not connected; Connect asks once.
  @override
  Future<void> restore({String? account}) async {
    _account = null;
    if (!available || account == null) return;
    await _init();
    if (await _silentToken(account) != null) _account = account;
  }

  /// A Gmail token for [email] without any UI, or null when Google wants the user again.
  Future<String?> _silentToken(String email) async {
    final t = await GoogleSignInPlatform.instance.clientAuthorizationTokensForScopes(ClientAuthorizationTokensForScopesParameters(
      request: AuthorizationRequestDetails(scopes: const [scope], userId: null, email: email, promptIfUnauthorized: false),
    ));
    return t?.accessToken;
  }

  @override
  Future<void> connect() async {
    if (!available) throw StateError('Gmail is not set up in this build');
    await _init();
    final user = await _signIn.authenticate(scopeHint: const [scope]);
    await user.authorizationClient.authorizeScopes(const [scope]);
    _user = user;
    _account = user.email;
  }

  @override
  Future<void> disconnect() async {
    if (!available) return;
    await _init();
    await _signIn.disconnect(); // revokes the grant, not just signs out
    _user = null;
    _account = null;
  }

  Future<Map<String, String>> _headers() async {
    final t = _testHeaders;
    if (t != null) return t();
    final a = _account;
    if (a == null) throw const GmailNotConnected();
    // Right after connect the user's own client may prompt. After a reopen only a silent
    // token for the saved address: a lost grant shows "Reconnect", never a surprise sheet.
    final user = _user;
    final Map<String, String>? h;
    if (user != null) {
      h = await user.authorizationClient.authorizationHeaders(const [scope], promptIfNecessary: true);
    } else {
      final token = await _silentToken(a);
      h = token == null ? null : {'Authorization': 'Bearer $token'};
    }
    if (h == null) {
      _account = null;
      throw const GmailNotConnected();
    }
    return h;
  }

  Future<Map<String, dynamic>> _get(String path, Map<String, String> headers, [Map<String, String>? params]) async {
    final res = await _http.get(Uri.parse('$_api/$path').replace(queryParameters: params), headers: headers);
    if (res.statusCode == 401) {
      await _signIn.authorizationClient.clearAuthorizationToken(accessToken: headers['Authorization']!.substring(7));
      throw const GmailNotConnected();
    }
    if (res.statusCode != 200) throw http.ClientException('Gmail ${res.statusCode}: ${res.reasonPhrase}');
    return jsonDecode(res.body) as Map<String, dynamic>;
  }

  @override
  Future<List<String>> listIds(DateTime from, DateTime to, List<String> senders, {int max = 300}) async {
    final h = await _headers();
    final ids = <String>[];
    String? page;
    do {
      final res = await _get('messages', h, {
        'q': query(from, to, senders),
        'maxResults': '${(max - ids.length).clamp(1, 100)}',
        'pageToken': ?page,
      });
      ids.addAll([for (final m in (res['messages'] as List? ?? const [])) (m as Map)['id'] as String].take(max - ids.length));
      page = res['nextPageToken'] as String?;
    } while (page != null && ids.length < max);
    return ids;
  }

  @override
  Future<RawEmail> get(String id) async => decodeMessage(await _get('messages/$id', await _headers(), {'format': 'full'}));

  /// Gmail API message JSON → [RawEmail]. Prefers text/plain; falls back to HTML
  /// with tags stripped. Public for tests.
  static RawEmail decodeMessage(Map<String, dynamic> m) {
    final payload = (m['payload'] as Map?)?.cast<String, dynamic>() ?? const {};
    String header(String name) {
      for (final x in (payload['headers'] as List? ?? const [])) {
        final hdr = (x as Map).cast<String, dynamic>();
        if ((hdr['name'] as String).toLowerCase() == name) return hdr['value'] as String? ?? '';
      }
      return '';
    }

    final plain = <String>[], html = <String>[];
    void walk(Map<String, dynamic> part) {
      final mime = part['mimeType'] as String? ?? '';
      final data = (part['body'] as Map?)?['data'] as String?;
      if (data != null && data.isNotEmpty) {
        final text = utf8.decode(base64Url.decode(base64Url.normalize(data)), allowMalformed: true);
        if (mime == 'text/plain') plain.add(text);
        if (mime == 'text/html') html.add(text);
      }
      for (final p in (part['parts'] as List? ?? const [])) {
        walk((p as Map).cast<String, dynamic>());
      }
    }

    walk(payload);
    final body = plain.isNotEmpty ? plain.join('\n') : stripHtml(html.join('\n'));
    final ms = int.tryParse('${m['internalDate'] ?? ''}') ?? 0;
    return RawEmail(
      id: m['id'] as String? ?? '',
      from: header('from'),
      subject: header('subject'),
      body: body.isNotEmpty ? body : (m['snippet'] as String? ?? ''),
      receivedAt: DateTime.fromMillisecondsSinceEpoch(ms),
    );
  }

  static String stripHtml(String s) => s
      .replaceAll(RegExp(r'<(script|style)[^>]*>.*?</\1>', caseSensitive: false, dotAll: true), ' ')
      .replaceAll(RegExp(r'<br\s*/?>|</p>|</div>|</tr>', caseSensitive: false), '\n')
      .replaceAll(RegExp(r'<[^>]+>'), ' ')
      .replaceAll('&#39;', "'")
      .replaceAll('&quot;', '"')
      .replaceAll('&nbsp;', ' ')
      .replaceAll('&amp;', '&')
      .replaceAll('&#8377;', '₹')
      .replaceAll('&#x20B9;', '₹')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
}
