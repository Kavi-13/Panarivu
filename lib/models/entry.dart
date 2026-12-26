/// Every money movement is one [Entry]. [kind] decides how it counts.
enum EntryKind {
  expense, // spent
  income, // real income
  repayment, // someone paid back what they owed you (settles receivable, not income)
  investment, // kept, not spent
  lent, // receivable: you gave money, to get back
  borrowed, // payable: you took money, to pay back
  paidBack, // you paid back what you owed (settles payable)
}

/// Oldest first; same-day entries in the order they were saved. Shared by every
/// running balance (Ledger, dues) so they agree on same-day lend/repay order.
int byDayThenId(Entry a, Entry b) => a.day != b.day ? a.day.compareTo(b.day) : (a.id ?? 0).compareTo(b.id ?? 0);

extension EntryKindX on EntryKind {
  bool get needsPerson => const {EntryKind.repayment, EntryKind.lent, EntryKind.borrowed, EntryKind.paidBack}.contains(this);
  bool get needsCategory => const {EntryKind.expense, EntryKind.income, EntryKind.investment}.contains(this);
}

class Entry {
  final int? id;
  final EntryKind kind;
  final int amountPaise;
  final int day; // days since epoch
  final String? category;
  final int? personId;
  final String note;

  /// Set on entries created together by a bulk split (e.g. monthly salary spread over
  /// every day). Lets the batch be shown, replaced or undone as one, and keeps these
  /// auto-entries from counting as "logged" days.
  final int? batchId;

  /// Pay & log: the UPI transaction reference, payee name and UPI ID (VPA).
  final String? upiRef, payee, vpa;

  /// Paid through a UPI app that gave no clear answer; waits for the user (or a bank
  /// SMS with the same [upiRef]) to confirm. Counts as spent until then (conservative).
  final bool pending;

  /// An expense and the "owes you" shares split from it share this id, so the split
  /// can be shown, changed or removed as one.
  final int? splitGroup;

  /// Investments in a gram category (gold, silver): the weight bought, in milligrams.
  final int? quantityMg;

  /// Investments only: the goal this money (or weight) is kept for.
  final int? goalId;

  const Entry({
    this.id,
    required this.kind,
    required this.amountPaise,
    required this.day,
    this.category,
    this.personId,
    this.note = '',
    this.batchId,
    this.upiRef,
    this.payee,
    this.vpa,
    this.pending = false,
    this.splitGroup,
    this.quantityMg,
    this.goalId,
  });

  bool get isBulk => batchId != null;

  /// Pay & log saves a payment with the app's own ref `BT<µs since epoch>` before the
  /// UPI app opens; this builds it, so the exact pay time is never lost (entries keep a day).
  static String appRef(DateTime at) => '$_appRefPrefix${at.microsecondsSinceEpoch}';
  static const _appRefPrefix = 'BT';

  /// When the payment was made, if it went through Pay & log (null otherwise).
  DateTime? get paidAt {
    final r = upiRef;
    if (r == null || !r.startsWith(_appRefPrefix)) return null;
    final us = int.tryParse(r.substring(_appRefPrefix.length));
    return us == null ? null : DateTime.fromMicrosecondsSinceEpoch(us);
  }

  /// The bank's UPI reference (null while only the app's own ref is known).
  String? get bankRef => upiRef == null || paidAt != null ? null : upiRef;

  bool get isSplit => splitGroup != null;

  Entry copyWith({int? id, int? personId, String? category, int? amountPaise, bool? pending, int? splitGroup,
          String? upiRef, bool clearSplit = false, int? goalId, bool clearGoal = false}) =>
      Entry(
        id: id ?? this.id,
        kind: kind,
        amountPaise: amountPaise ?? this.amountPaise,
        day: day,
        category: category ?? this.category,
        personId: personId ?? this.personId,
        note: note,
        batchId: batchId,
        upiRef: upiRef ?? this.upiRef,
        payee: payee,
        vpa: vpa,
        pending: pending ?? this.pending,
        splitGroup: clearSplit ? null : splitGroup ?? this.splitGroup,
        quantityMg: quantityMg,
        goalId: clearGoal ? null : goalId ?? this.goalId,
      );

  Map<String, Object?> toMap() => {
        'id': id,
        'kind': kind.name,
        'amount': amountPaise,
        'day': day,
        'category': category,
        'person_id': personId,
        'note': note,
        'batch_id': batchId,
        'upi_ref': upiRef,
        'payee': payee,
        'vpa': vpa,
        'pending': pending ? 1 : 0,
        'split_group': splitGroup,
        'quantity_mg': quantityMg,
        'goal_id': goalId,
      };

  factory Entry.fromMap(Map<String, Object?> m) => Entry(
        id: m['id'] as int?,
        kind: EntryKind.values.byName(m['kind'] as String),
        amountPaise: m['amount'] as int,
        day: m['day'] as int,
        category: m['category'] as String?,
        personId: m['person_id'] as int?,
        note: (m['note'] as String?) ?? '',
        batchId: m['batch_id'] as int?,
        upiRef: m['upi_ref'] as String?,
        payee: m['payee'] as String?,
        vpa: m['vpa'] as String?,
        pending: (m['pending'] as int? ?? 0) == 1,
        splitGroup: m['split_group'] as int?,
        quantityMg: m['quantity_mg'] as int?,
        goalId: m['goal_id'] as int?,
      );
}

class Person {
  final int? id;
  final String name;
  final String? phone;
  const Person({this.id, required this.name, this.phone});

  String get initials {
    final parts = name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
    if (parts.isEmpty) return '?';
    return (parts.first[0] + (parts.length > 1 ? parts.last[0] : '')).toUpperCase();
  }

  Map<String, Object?> toMap() => {'id': id, 'name': name, 'phone': phone};
  factory Person.fromMap(Map<String, Object?> m) =>
      Person(id: m['id'] as int?, name: m['name'] as String, phone: m['phone'] as String?);
}
