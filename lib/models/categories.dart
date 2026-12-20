/// Master data (like Frappe DocTypes) that entries link to. All are user-created
/// records ([BudgetCategory]); the lists in [Categories] are only one-tap suggestions.
enum Need { need, want }

/// Which master list a record belongs to (the "DocType" a link field points at).
enum MasterType { expense, income, investment }

extension MasterTypeX on MasterType {
  /// Singular label used by link fields: "Create a new Category".
  String get label => const ['Category', 'Income source', 'Investment type'][index];
}

/// How quickly invested money can be reached in an emergency (spec §2.3).
/// liquid: safe and at hand · growth: sellable but volatile · locked: long lock-in.
enum Liquidity { liquid, growth, locked }

/// One master record: an expense category (with Need/Want), an income source or an
/// investment type (with its [liquidity]). Names are unique per [type], ignoring case.
class BudgetCategory {
  final int? id;
  final MasterType type;
  final String name;
  final Need kind; // meaningful for expense categories only
  final Liquidity? liquidity; // investment types only
  final bool archived; // hidden from pickers; history keeps it

  /// A fixed obligation (EMI, loan repayment, rent if the user chooses).
  /// Drives FOIR (A10) and is left out of impulse-day detection (A7).
  final bool isObligation;

  const BudgetCategory({
    this.id,
    this.type = MasterType.expense,
    required this.name,
    this.kind = Need.want,
    this.liquidity,
    this.archived = false,
    this.isObligation = false,
  });

  BudgetCategory copyWith({String? name, Need? kind, Liquidity? liquidity, bool? archived, bool? isObligation}) =>
      BudgetCategory(
        id: id,
        type: type,
        name: name ?? this.name,
        kind: kind ?? this.kind,
        liquidity: liquidity ?? this.liquidity,
        archived: archived ?? this.archived,
        isObligation: isObligation ?? this.isObligation,
      );

  Map<String, Object?> toMap() => {
        'id': id,
        'type': type.name,
        'name': name,
        'kind': kind.name,
        'liquidity': liquidity?.name,
        'archived': archived ? 1 : 0,
        'obligation': isObligation ? 1 : 0,
      };
  factory BudgetCategory.fromMap(Map<String, Object?> m) => BudgetCategory(
        id: m['id'] as int?,
        type: MasterType.values.byName(m['type'] as String? ?? 'expense'),
        name: m['name'] as String,
        kind: Need.values.byName(m['kind'] as String),
        liquidity: m['liquidity'] == null ? null : Liquidity.values.byName(m['liquidity'] as String),
        archived: (m['archived'] as int? ?? 0) == 1,
        isObligation: (m['obligation'] as int? ?? 0) == 1,
      );
}

class Categories {
  Categories._();

  /// Expense category and income source for bank mails nobody has tagged yet
  /// (Reconcile). Created on first use as a normal master record (Want).
  static const unknown = 'Unknown';

  /// One-tap suggestions shown when the user has few categories. Not created automatically.
  static const suggestions = <(String, Need)>[
    ('Family', Need.need),
    ('Food & groceries', Need.need),
    ('Rent', Need.need),
    ('Transport', Need.need),
    ('Recharge & bills', Need.need),
    ('Health', Need.need),
    ('Shopping', Need.want),
    ('Outing', Need.want),
    ('Subscriptions', Need.want),
  ];

  /// Suggested income sources (one tap creates the master record).
  static const income = ['Salary', 'AU', 'Business', 'Gift', 'Family', 'Other'];

  /// Suggested investment types; their default liquidity is [investmentLiquidity].
  static const investment = [
    'Mutual fund SIP',
    'Emergency fund',
    'Stocks',
    'PPF',
    'FD / RD',
    'Digital gold',
    'NPS',
    'Other',
  ];

  static const emergencyFund = 'Emergency fund';

  /// Liquidity class of each investment category (spec §2.3). The single source
  /// for the runway (A2) and barbell (A13) maths.
  static const investmentLiquidity = <String, Liquidity>{
    'Mutual fund SIP': Liquidity.growth,
    'Emergency fund': Liquidity.liquid,
    'Stocks': Liquidity.growth,
    'PPF': Liquidity.locked,
    'FD / RD': Liquidity.liquid,
    'Digital gold': Liquidity.growth,
    'NPS': Liquidity.locked,
    'Other': Liquidity.growth,
  };

  /// Default liquidity for a suggested investment type; unknown names count as growth.
  /// Real values come from each investment-type record ([BudgetCategory.liquidity]).
  static Liquidity liquidityOf(String? category) => investmentLiquidity[category] ?? Liquidity.growth;

  static const maxNameLength = 30;

  /// Trimmed, single-spaced name; null if empty or too long.
  static String? cleanName(String raw) {
    final n = raw.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (n.isEmpty || n.length > maxNameLength) return null;
    return n;
  }
}

/// Thrown when a category name is already used (names are case-insensitive).
class DuplicateCategoryError implements Exception {
  final String name;
  final MasterType type;
  const DuplicateCategoryError(this.name, [this.type = MasterType.expense]);
  @override
  String toString() {
    final label = type.label.toLowerCase();
    return '${'aeiou'.contains(label[0]) ? 'An' : 'A'} $label called "$name" already exists';
  }
}
