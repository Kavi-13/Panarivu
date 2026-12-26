import 'package:budget_tracker/controllers/app_controller.dart';
import 'package:budget_tracker/controllers/link_options.dart';
import 'package:budget_tracker/data/memory_repository.dart';
import 'package:budget_tracker/models/categories.dart';
import 'package:budget_tracker/models/entry.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fixtures.dart';

DateTime clock() => DateTime(2026, 11, 24);
DateTime oct(int d) => DateTime(2026, 10, d);

void main() {
  late MemoryRepository repo;
  late AppController app;

  List<String> titles(LinkTarget t, [String q = '']) => [for (final o in app.linkOptions(t, query: q)) o.title];
  Map<String, String> subtitles(LinkTarget t) => {for (final o in app.linkOptions(t)) o.title: o.subtitle};

  setUp(() async {
    repo = MemoryRepository();
    // people 1..4: Ravi Kumar, Asha, Meena, Zed
    await repo.saveEntries([
      e(EntryKind.lent, 3500, oct(17), person: -1), // Ravi owes 3,500
      e(EntryKind.borrowed, 200, n(5), person: -2), // you owe Asha 200
      e(EntryKind.lent, 100, n(1), person: -3),
      e(EntryKind.repayment, 100, n(2), person: -3), // Meena settled, 2 uses
    ], newPeople: const [
      Person(name: 'Ravi Kumar'),
      Person(name: 'Asha'),
      Person(name: 'Meena'),
      Person(name: 'Zed'), // no entries
    ]);
    await repo.saveEntries([
      // expense uses: Books 5, Outing 3, Food 2, EMI 1, Shopping (archived) 9
      for (final d in [1, 2, 3]) exp(100, n(d), 'Books'),
      for (final d in [1, 2]) exp(100, oct(d), 'Books'),
      exp(1000, n(4), 'Outing'), exp(500, n(5), 'Outing'), exp(200, n(6), 'Outing'),
      exp(3000, n(7), 'Food & groceries'), exp(2100, n(8), 'Food & groceries'),
      exp(15000, oct(5), 'Home loan EMI'),
      for (var d = 1; d <= 9; d++) exp(10, oct(d), 'Shopping'),
      // income entries named Rent must not count as uses of the Rent expense category
      for (var d = 1; d <= 6; d++) inc(10, n(d), 'Rent'),
      inc(28350, n(1), 'Salary'), inc(28350, oct(1), 'Salary'),
      inc(5000, oct(3), 'AU'),
      inv(1000, oct(2), 'Mutual fund SIP'), inv(500, n(2), 'Mutual fund SIP'),
      inv(700, n(3), 'Stocks'),
      // older than the 14 loaded months: counts in "put in" (all-time) but not as a use
      inv(999, DateTime(2025, 1, 1), 'PPF'),
    ]);
    app = AppController(repo, clock: clock);
    await app.load();
    await app.addCategory('Books', Need.want);
    await app.addCategory('Outing', Need.want);
    await app.addCategory('Food & groceries', Need.need);
    final emi = await app.addCategory('Home loan EMI', Need.need);
    await app.setCategoryObligation(emi, true);
    await app.addCategory('Online shopping', Need.want);
    await app.addCategory('Rent', Need.need);
    await app.addCategory('apple', Need.want);
    final shop = await app.addCategory('Shopping', Need.want);
    await app.updateCategory(shop.copyWith(archived: true));
    await app.setBudget('Food & groceries', rs(6000));
    await app.setBudget('Rent', rs(10000));
    await app.setBudget('Home loan EMI', rs(15000));

    await app.addCategory('Salary', Need.want, type: MasterType.income);
    await app.addCategory('AU', Need.want, type: MasterType.income);
    final fam = await app.addCategory('family', Need.want, type: MasterType.income);
    await app.updateCategory(fam.copyWith(archived: true));

    await app.addCategory('Mutual fund SIP', Need.want, type: MasterType.investment);
    await app.addCategory('Stocks', Need.want, type: MasterType.investment, liquidity: Liquidity.liquid);
    await app.addCategory('Emergency fund', Need.want, type: MasterType.investment);
    await app.addCategory('PPF', Need.want, type: MasterType.investment);
    await repo.addCategory('FD / RD', Need.want, type: MasterType.investment); // stored without liquidity
    await app.load();
  });

  group('LinkTarget', () {
    test('master type, label and of()', () {
      expect(LinkTarget.values.map((t) => t.masterType),
          [MasterType.expense, MasterType.income, MasterType.investment, null]);
      expect(LinkTarget.values.map((t) => t.label), ['Category', 'Income source', 'Investment type', 'Person']);
      for (final mt in MasterType.values) {
        expect(LinkTargetX.of(mt).masterType, mt);
      }
    });
  });

  group('linkOptions ordering', () {
    test('empty query: every active record, most used first, then by name (any case)', () {
      expect(titles(LinkTarget.expenseCategory),
          ['Books', 'Outing', 'Food & groceries', 'Home loan EMI', 'apple', 'Online shopping', 'Rent']);
      final uses = {for (final o in app.linkOptions(LinkTarget.expenseCategory)) o.title: o.uses};
      expect(uses, {
        'Books': 5,
        'Outing': 3,
        'Food & groceries': 2,
        'Home loan EMI': 1,
        'apple': 0,
        'Online shopping': 0,
        'Rent': 0, // income entries named Rent are not expense uses
      });
    });

    test('a query matches anywhere; names starting with it come first, each part by uses then name', () {
      expect(titles(LinkTarget.expenseCategory, 'o'),
          ['Outing', 'Online shopping', 'Books', 'Food & groceries', 'Home loan EMI']);
    });

    test('query is trimmed and case-insensitive; no match gives an empty list', () {
      expect(titles(LinkTarget.expenseCategory, '  OU '), ['Outing']);
      expect(titles(LinkTarget.expenseCategory, 'GROC'), ['Food & groceries']);
      expect(titles(LinkTarget.expenseCategory, 'zzz'), isEmpty);
      expect(titles(LinkTarget.expenseCategory, '   '), hasLength(7), reason: 'blank query lists all');
    });

    test('archived records are never offered, even when they match and were used most', () {
      expect(titles(LinkTarget.expenseCategory), isNot(contains('Shopping')));
      expect(titles(LinkTarget.expenseCategory, 'shop'), ['Online shopping']);
      expect(titles(LinkTarget.incomeSource), ['Salary', 'AU'], reason: 'archived family left out');
      expect(titles(LinkTarget.incomeSource, 'fam'), isEmpty);
    });

    test('each target lists only its own type', () {
      expect(titles(LinkTarget.investmentType),
          ['Mutual fund SIP', 'Stocks', 'Emergency fund', 'FD / RD', 'PPF'],
          reason: 'PPF\'s only entry is older than the loaded months: 0 uses');
      expect(titles(LinkTarget.incomeSource, 'rent'), isEmpty, reason: 'Rent is an expense category');
    });

    test('options carry the record id', () {
      final food = app.linkOptions(LinkTarget.expenseCategory, query: 'food').single;
      expect(food.id, app.categoryNamed('Food & groceries')!.id);
      final salary = app.linkOptions(LinkTarget.incomeSource, query: 'sal').single;
      expect(salary.id, app.masterNamed(MasterType.income, 'Salary')!.id);
    });

    test('people: most used first, then by name; query prefix-first', () {
      expect(titles(LinkTarget.person), ['Meena', 'Asha', 'Ravi Kumar', 'Zed']);
      expect(titles(LinkTarget.person, 'a'), ['Asha', 'Meena', 'Ravi Kumar']);
      expect(titles(LinkTarget.person, 'KUM'), ['Ravi Kumar']);
      final ravi = app.linkOptions(LinkTarget.person, query: 'ravi').single;
      expect(ravi.id, app.people.firstWhere((p) => p.name == 'Ravi Kumar').id);
      expect(ravi.uses, 1);
    });
  });

  group('linkOptions subtitles', () {
    test('expense: Need/Want, EMI tag, spent of budget / this month / no spend yet', () {
      expect(subtitles(LinkTarget.expenseCategory), {
        'Books': 'Want · ₹300 this month',
        'Outing': 'Want · ₹1,700 this month',
        'Food & groceries': 'Need · ₹5,100 of ₹6,000',
        'Home loan EMI': 'Need · EMI/loan · ₹0 of ₹15,000',
        'apple': 'Want · no spend yet',
        'Online shopping': 'Want · no spend yet',
        'Rent': 'Need · ₹0 of ₹10,000',
      });
    });

    test('expense subtitles follow the viewed month', () async {
      await app.changeMonth(-1);
      final s = subtitles(LinkTarget.expenseCategory);
      expect(s['Home loan EMI'], 'Need · EMI/loan · ₹15,000 this month', reason: 'October had no budget');
      expect(s['Books'], 'Want · ₹200 this month');
      expect(s['Food & groceries'], 'Need · no spend yet');
    });

    test('income: amount received this month, else "Nothing this month"', () {
      expect(subtitles(LinkTarget.incomeSource), {
        'Salary': '₹28,350 this month',
        'AU': 'Nothing this month',
      });
    });

    test('investment: liquidity from the record (default when unset) + all-time amount put in', () {
      expect(subtitles(LinkTarget.investmentType), {
        'Mutual fund SIP': 'Growth · ₹1,500 put in',
        'Stocks': 'Liquid · ₹700 put in', // record says liquid; the default would be growth
        'Emergency fund': 'Liquid',
        'FD / RD': 'Liquid', // no liquidity stored: Categories.liquidityOf
        'PPF': 'Locked · ₹999 put in',
      });
    });

    test('investment subtitle follows a liquidity change', () async {
      final sip = app.masterNamed(MasterType.investment, 'Mutual fund SIP')!;
      await app.updateCategory(sip.copyWith(liquidity: Liquidity.locked));
      expect(subtitles(LinkTarget.investmentType)['Mutual fund SIP'], 'Locked · ₹1,500 put in');
    });

    test('people: owes you / you owe / settled', () {
      expect(subtitles(LinkTarget.person), {
        'Ravi Kumar': 'Owes you ₹3,500',
        'Asha': 'You owe ₹200',
        'Meena': 'Settled',
        'Zed': 'Settled',
      });
    });
  });

  group('linkExists', () {
    test('exact name, trimmed and case-insensitive, among active records of that type', () {
      expect(app.linkExists(LinkTarget.expenseCategory, '  outing '), isTrue);
      expect(app.linkExists(LinkTarget.expenseCategory, 'FOOD & GROCERIES'), isTrue);
      expect(app.linkExists(LinkTarget.expenseCategory, 'Out'), isFalse, reason: 'partial is not a match');
      expect(app.linkExists(LinkTarget.expenseCategory, 'Salary'), isFalse, reason: 'other type');
      expect(app.linkExists(LinkTarget.incomeSource, 'salary'), isTrue);
      expect(app.linkExists(LinkTarget.investmentType, 'fd / rd'), isTrue);
      expect(app.linkExists(LinkTarget.investmentType, 'Outing'), isFalse);
    });

    test('archived records do not count (the create row stays visible)', () {
      expect(app.linkExists(LinkTarget.expenseCategory, 'Shopping'), isFalse);
      expect(app.linkExists(LinkTarget.incomeSource, 'Family'), isFalse);
    });

    test('blank name counts as existing (nothing to create)', () {
      expect(app.linkExists(LinkTarget.expenseCategory, ''), isTrue);
      expect(app.linkExists(LinkTarget.person, '   '), isTrue);
    });

    test('people by name, case-insensitive', () {
      expect(app.linkExists(LinkTarget.person, 'asha'), isTrue);
      expect(app.linkExists(LinkTarget.person, ' RAVI KUMAR '), isTrue);
      expect(app.linkExists(LinkTarget.person, 'Ravi'), isFalse);
    });
  });

  group('linkSuggestions', () {
    test('suggested names not yet created in that type, archived included, any case', () {
      expect(app.linkSuggestions(LinkTarget.expenseCategory),
          ['Family', 'Transport', 'Recharge & bills', 'Health', 'Subscriptions'],
          reason: 'Food, Rent, Outing and archived Shopping exist');
      expect(app.linkSuggestions(LinkTarget.incomeSource), ['Business', 'Gift', 'Other'],
          reason: 'Salary, AU and archived "family" exist');
      expect(app.linkSuggestions(LinkTarget.investmentType),
          ['Gold', 'Silver', 'Digital gold', 'Cash', 'Chit fund', 'NPS', 'Other']);
      expect(app.linkSuggestions(LinkTarget.person), isEmpty);
    });

    test('a name used in one type is still suggested for another', () {
      expect(app.linkSuggestions(LinkTarget.expenseCategory), contains('Family'));
      expect(app.linkSuggestions(LinkTarget.incomeSource), isNot(contains('Family')));
    });

    test('with no records every suggestion is offered', () async {
      final empty = AppController(MemoryRepository(), clock: clock);
      await empty.load();
      expect(empty.linkSuggestions(LinkTarget.expenseCategory), [for (final (n, _) in Categories.suggestions) n]);
      expect(empty.linkSuggestions(LinkTarget.incomeSource), Categories.income);
      expect(empty.linkSuggestions(LinkTarget.investmentType), Categories.investment);
      expect(empty.linkOptions(LinkTarget.expenseCategory), isEmpty);
    });

    test('creating a suggestion removes it from the list', () async {
      await app.addCategory('Gift', Need.want, type: MasterType.income);
      expect(app.linkSuggestions(LinkTarget.incomeSource), ['Business', 'Other']);
      expect(app.linkSuggestions(LinkTarget.investmentType), contains('Other'), reason: 'per type');
    });
  });
}
