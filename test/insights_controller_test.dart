// Spec Part 4c through AppController: the one emergency number, untagged spend, usual
// comparisons and goal pace, on a realistic history.
import 'package:budget_tracker/controllers/app_controller.dart';
import 'package:budget_tracker/controllers/view_models.dart';
import 'package:budget_tracker/core/format.dart';
import 'package:budget_tracker/data/memory_repository.dart';
import 'package:budget_tracker/models/categories.dart';
import 'package:budget_tracker/models/entry.dart';
import 'package:budget_tracker/models/insights.dart';
import 'package:budget_tracker/models/usual.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fixtures.dart';

final clock = DateTime(2026, 12, 26);

Entry spend(num rupees, DateTime day, String cat) =>
    Entry(kind: EntryKind.expense, amountPaise: rs(rupees), day: dayKey(day), category: cat);

/// Sep–Nov complete months plus December to the 26th: salary on the 1st, Food every day,
/// Rent on the 5th. December's Food runs higher.
List<Entry> history({int decFood = 450}) => [
      for (final m in [9, 10, 11, 12]) ...[
        inc(30000, DateTime(2026, m, 1)),
        spend(7000, DateTime(2026, m, 5), 'Rent'),
        for (var d = 1; d <= (m == 12 ? 26 : daysInMonth(DateTime(2026, m))); d++)
          spend(m == 12 ? decFood : 300, DateTime(2026, m, d), 'Food & groceries'),
      ],
      inv(18500, DateTime(2026, 11, 10), 'Emergency fund'),
    ];

Future<AppController> appWith(List<Entry> entries) async {
  final repo = MemoryRepository();
  await repo.addCategory('Food & groceries', Need.need);
  await repo.addCategory('Rent', Need.need);
  await repo.addCategory(Categories.unknown, Need.want);
  await repo.addCategory('Emergency fund', Need.want, type: MasterType.investment);
  await repo.saveEntries(entries);
  final app = AppController(repo, clock: () => clock);
  await app.load();
  return app;
}

void main() {
  test('Invest card uses the Mindset runway: liquid money vs six months of needs', () async {
    final app = await appWith(history());
    final c = app.emergency;
    expect(c.ready, isTrue);
    expect(c.buffer, rs(18500));
    expect(c.needMonthly, (app.mindset.runway.needMonthly / 100).round() * 100, reason: 'whole rupees on screen');
    expect(c.target, c.needMonthly * 6);
    expect(c.months, closeTo(18500 * 100 / app.mindset.runway.needMonthly, 0.01));
    expect(c.needMonthly % 100, 0);
  });

  test('the emergency numbers show whole rupees even when the usual needs have paise', () async {
    final app = await appWith([...history(), spend(100.37, DateTime(2026, 10, 9), 'Rent'), spend(55.11, DateTime(2026, 11, 9), 'Rent')]);
    final c = app.emergency;
    expect(app.mindset.runway.needMonthly % 100, isNot(0), reason: 'the fixture must really have paise');
    expect(c.needMonthly % 100, 0);
    expect(c.target % 100, 0);
  });

  test('untagged spend reaches the month summary', () async {
    final app = await appWith([...history(), spend(1240, DateTime(2026, 12, 20), Categories.unknown)]);
    expect(app.summary.untaggedSpent, rs(1240));
  });

  group('vs usual (C1, C2)', () {
    test('December to the 26th vs the first 26 days of Sep–Nov: Food and spending flagged', () async {
      final app = await appWith(history());
      final c = app.compare!;
      expect(c.cutDay, 26);
      expect(c.spent.usual, rs(7000 + 26 * 300));
      expect(c.spent.versus, Versus.above);
      expect(c.spent.delta, rs(26 * 150));
      expect(c.income.versus, Versus.usual);
      expect(c.byCategory['Food & groceries']!.label, '↑ ₹3,900 above usual');
      expect(c.byCategory['Rent']!.versus, Versus.usual);
      expect([for (final m in c.moved) m.name], ['Food & groceries']);
      expect(c.moved.single.share, closeTo(1.0, 1e-9));
    });

    test('nothing flagged when this month looks like the others', () async {
      final app = await appWith(history(decFood: 300));
      expect(app.compare!.spent.versus, Versus.usual);
      expect(app.compare!.moved, isEmpty);
    });

    test('a 3-month period is compared with the 3 months before, last month cut alike', () async {
      final app = await appWith(history());
      final p = app.comparePeriod(3);
      expect(p.months, 3);
      expect(p.spent.versus, Versus.notEnough, reason: 'Jul and Aug have no entries: no fair comparison');
      final cats = p.categories;
      expect(cats.first.name, 'Food & groceries');
      expect(cats.first.amount, rs(31 * 300 + 30 * 300 + 26 * 450), reason: 'Oct + Nov + Dec to the 26th');
      expect(cats.first.bars.length, 6);
    });
  });

  group('finding titles and rows (C2, C4)', () {
    test('This month: cash title, What moved, category rows with chips', () async {
      final app = await appWith(history());
      expect(app.incomeSplitTitle, 'Of ₹30,000, ₹11,300 is still cash');
      expect([for (final p in app.incomeSplit.parts) p.label], ['Spent', 'Invested', 'Cash left']);
      expect(app.whatMovedTitle, 'Spending is ₹3,900 above your usual for 26 days');
      final rows = app.monthCategories;
      expect(rows.first.name, 'Food & groceries');
      expect(rows.first.vs!.label, '↑ ₹3,900 above usual');
      expect(app.categoryTitle(rows, months: 1), 'Food & groceries took 63% of spending');
    });

    test('Trends period rows carry 6 mini bars and a trend line', () async {
      final app = await appWith(history());
      final rows = app.periodCategories(3);
      expect(rows.first.bars!.length, 6);
      expect(rows.first.trend, isNull, reason: 'a trend line only for a real rise');
      expect(app.categoryTitle(rows, months: 3), 'Food & groceries was 59% of spending over 3 months');
    });

    test('no What moved title when spending is usual', () async {
      final app = await appWith(history(decFood: 300));
      expect(app.whatMovedTitle, isNull);
    });
  });

  group('review fixes', () {
    test('Trends tiles show the same cut numbers their chips compare', () async {
      final app = await appWith(history());
      final t = app.trendTiles(1);
      expect(t.spent.value, app.compare!.spent.value);
      expect(t.spentCaption, startsWith('First 26 days'));
      final p3 = app.trendTiles(3);
      expect(p3.spent.value, app.comparePeriod(3).spent.value);
      expect(p3.investedCaption, endsWith('/month'));
      expect(p3.investedCaption, isNot(contains('.')), reason: 'whole rupees a month');
    });

    test('usual looks past empty months for up to 6 months with entries', () async {
      final app = await appWith([
        for (final m in [5, 6, 7, 8]) ...[
          spend(7000, DateTime(2026, m, 1), 'Rent'),
          for (var d = 1; d <= 26; d++) spend(300, DateTime(2026, m, d), 'Food & groceries'),
        ],
        for (var d = 1; d <= 26; d++) spend(300, DateTime(2026, 12, d), 'Food & groceries'),
      ]);
      expect(app.compare!.spent.versus, isNot(Versus.notEnough), reason: 'Sep–Nov empty, May–Aug count');
    });

    test('the split card tone follows the cash % it shows', () async {
      final app = await appWith(history());
      final r = app.summary.cashLeftRatio!;
      expect(app.cashLeftTone, r < 0.05 ? InsightLevel.risk : (r < 0.10 ? InsightLevel.watch : null));
    });
  });
}
