import 'package:flutter/foundation.dart';

import '../data/contacts_source.dart';
import '../models/entry.dart';

enum ContactsStatus { unknown, loading, ready, denied }

/// Phone contacts for the person field's search: loaded once, in the background,
/// only after permission was given; searched in memory; never stored.
class ContactsController extends ChangeNotifier {
  final ContactsSource source;
  ContactsController(this.source) : _now = DateTime.now;

  ContactsStatus status = ContactsStatus.unknown;

  /// The user was asked and said no: Android won't show the prompt again, so
  /// the view offers the app's settings page instead.
  bool refused = false;

  /// Contacts change while the app stays open; older than this, reload quietly.
  static const staleAfter = Duration(minutes: 5);

  final DateTime Function() _now;
  DateTime? _loadedAt;
  bool _requesting = false;
  List<_Indexed> _all = const [];

  ContactsController.withClock(this.source, this._now);

  /// Loads contacts if permission was already given; never asks. Also picks up
  /// a permission given in settings, and refreshes a stale list in the background.
  Future<void> ensureLoaded() async {
    if (status == ContactsStatus.loading) return;
    if (status == ContactsStatus.ready) {
      final at = _loadedAt;
      if (at != null && _now().difference(at) > staleAfter) await _load(quiet: true);
      return;
    }
    if (await source.granted()) {
      refused = false;
      await _load();
    } else if (status == ContactsStatus.unknown) {
      status = ContactsStatus.denied;
      notifyListeners();
    }
  }

  /// "Allow contacts": asks, then loads. After a refusal, opens the app's settings
  /// (the system won't ask again); [ensureLoaded] notices when the user comes back.
  Future<void> allow() async {
    if (_requesting) return;
    _requesting = true;
    try {
      if (refused) {
        await source.openSettings();
        return;
      }
      if (await source.request()) {
        refused = false;
        await _load();
      } else {
        refused = true;
        status = ContactsStatus.denied;
        notifyListeners();
      }
    } finally {
      _requesting = false;
    }
  }

  Future<void> _load({bool quiet = false}) async {
    if (!quiet) {
      status = ContactsStatus.loading;
      notifyListeners();
    }
    try {
      _all = [for (final c in await source.all()) _Indexed(c)];
      _loadedAt = _now();
      status = ContactsStatus.ready;
    } catch (_) {
      _all = const [];
      status = ContactsStatus.denied;
    }
    notifyListeners();
  }

  /// Last 10 digits: "+91 98400 12345", "098400-12345" and "9840012345" are one number.
  static String key(String phone) {
    final d = phone.replaceAll(RegExp(r'\D'), '');
    return d.length > 10 ? d.substring(d.length - 10) : d;
  }

  /// Contacts matching [query] by name (any word starting with it ranks first) or by
  /// 3+ digits of the number, leaving out anyone already in [people] (same number,
  /// or same name). Empty query: none. At most [limit].
  List<PhoneContact> search(String query, List<Person> people, {int limit = 20}) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty || status != ContactsStatus.ready) return const [];
    final digits = q.replaceAll(RegExp(r'\D'), '');
    final byNumber = digits.length >= 3 && digits.length == q.replaceAll(RegExp(r'[\s+\-()]'), '').length;
    final known = {for (final p in people) if (p.phone != null && key(p.phone!).isNotEmpty) key(p.phone!)};
    final names = {for (final p in people) p.name.trim().toLowerCase()};
    final hits = <(int, _Indexed)>[];
    final seen = <String>{};
    for (final c in _all) {
      if (known.contains(c.key) || names.contains(c.lower) || !seen.add(c.key)) continue;
      final int rank;
      if (c.lower.startsWith(q)) {
        rank = 0;
      } else if (c.words.any((w) => w.startsWith(q))) {
        rank = 1;
      } else if (c.lower.contains(q)) {
        rank = 2;
      } else if (byNumber && c.key.contains(digits)) {
        rank = 3;
      } else {
        continue;
      }
      hits.add((rank, c));
    }
    hits.sort((a, b) => a.$1 != b.$1 ? a.$1.compareTo(b.$1) : a.$2.lower.compareTo(b.$2.lower));
    return [for (final h in hits.take(limit)) h.$2.contact];
  }
}

/// A contact with its search keys worked out once, at load, not on every keystroke.
class _Indexed {
  final PhoneContact contact;
  final String lower, key;
  final List<String> words;
  _Indexed(this.contact)
      : lower = contact.name.toLowerCase(),
        key = ContactsController.key(contact.phone),
        words = contact.name.toLowerCase().split(RegExp(r'\s+'));
}
