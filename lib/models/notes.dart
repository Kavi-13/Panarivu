import 'entry.dart';
import 'settlement.dart';

/// Notes to offer for a new entry: the ones used most with the same category
/// (or the same person, for people entries), most used first, then most recent.
/// Case-insensitive: "breakfast" and "Breakfast" count as one, newest spelling kept.
List<String> noteSuggestions(Iterable<Entry> entries, {String? category, int? personId, int limit = 5}) {
  if (category == null && personId == null) return const [];
  final count = <String, int>{}, latest = <String, int>{}, shown = <String, String>{};
  for (final e in entries) {
    final note = e.note.trim();
    if (note.isEmpty) continue;
    if (category != null ? e.category != category : e.personId != personId) continue;
    // Settling up writes "UPI · …" and "Given earlier" notes: not things you'd type
    // for a new loan, so they don't crowd out the person's real notes.
    if (e.kind == EntryKind.repayment || e.kind == EntryKind.paidBack) continue;
    if (note == Settlement.autoLentNote || note == Settlement.autoBorrowedNote) continue;
    final key = note.toLowerCase();
    count[key] = (count[key] ?? 0) + 1;
    if (e.day >= (latest[key] ?? -1)) {
      latest[key] = e.day;
      shown[key] = note;
    }
  }
  final keys = count.keys.toList()
    ..sort((a, b) {
      final c = count[b]!.compareTo(count[a]!);
      return c != 0 ? c : latest[b]!.compareTo(latest[a]!);
    });
  return [for (final k in keys.take(limit)) shown[k]!];
}
