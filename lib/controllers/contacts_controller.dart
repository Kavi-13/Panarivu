import 'package:flutter/foundation.dart';

import '../data/contacts_source.dart';
import '../models/entry.dart';

enum ContactsStatus { unknown, loading, ready, denied }

/// Phone contacts for the person field's search: loaded once, in the background,
/// only after permission was given; searched in memory; never stored.
class ContactsController extends ChangeNotifier {
  final ContactsSource source;
  ContactsController(this.source);

  ContactsStatus status = ContactsStatus.unknown;
  List<PhoneContact> _all = const [];

  /// Loads contacts if permission was already given; never asks.
  Future<void> ensureLoaded() async {
    if (status == ContactsStatus.ready || status == ContactsStatus.loading) return;
    if (await source.granted()) {
      await _load();
    } else if (status == ContactsStatus.unknown) {
      status = ContactsStatus.denied;
      notifyListeners();
    }
  }

  /// "Allow contacts": asks once, then loads.
  Future<void> allow() async {
    if (await source.request()) {
      await _load();
    } else {
      status = ContactsStatus.denied;
      notifyListeners();
    }
  }

  Future<void> _load() async {
    status = ContactsStatus.loading;
    notifyListeners();
    try {
      _all = await source.all();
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
    final hits = <(int, PhoneContact)>[];
    final seen = <String>{};
    for (final c in _all) {
      final k = key(c.phone);
      if (known.contains(k) || names.contains(c.name.toLowerCase()) || !seen.add(k)) continue;
      final name = c.name.toLowerCase();
      final int rank;
      if (name.startsWith(q)) {
        rank = 0;
      } else if (name.split(RegExp(r'\s+')).any((w) => w.startsWith(q))) {
        rank = 1;
      } else if (name.contains(q)) {
        rank = 2;
      } else if (byNumber && k.contains(digits)) {
        rank = 3;
      } else {
        continue;
      }
      hits.add((rank, c));
    }
    hits.sort((a, b) => a.$1 != b.$1 ? a.$1.compareTo(b.$1) : a.$2.name.toLowerCase().compareTo(b.$2.name.toLowerCase()));
    return [for (final h in hits.take(limit)) h.$2];
  }
}
