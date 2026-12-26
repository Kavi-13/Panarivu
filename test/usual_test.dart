// Spec Part 4c C1–C3: usual, like-for-like, what moved, periods.
import 'package:budget_tracker/models/usual.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fixtures.dart';

void main() {
  group('Usual.compare (C1)', () {
    test('fewer than 3 months: not enough', () {
      final c = Usual.compare(rs(500), [rs(400), rs(450)]);
      expect(c.versus, Versus.notEnough);
    });

    test('a small move is "usual"; the ₹500 floor and 10% floor apply', () {
      final c = Usual.compare(rs(19900), [rs(19000), rs(19400), rs(19800), rs(19400), rs(19500), rs(19300)]);
      expect(c.usual, rs(19400));
      expect(c.versus, Versus.usual, reason: '₹500 above, inside 10% (₹1,940)');
    });

    test('a real rise is flagged with the difference', () {
      final c = Usual.compare(rs(22198), [rs(19000), rs(19400), rs(19800), rs(19400), rs(19500), rs(19300)]);
      expect(c.versus, Versus.above);
      expect(c.delta, rs(2798));
      expect(c.label, '↑ ₹2,798 above usual');
    });

    test('a jumpy history needs a bigger move (1.5 × MAD swing)', () {
      final jumpy = [rs(10000), rs(20000), rs(15000), rs(25000), rs(12000), rs(18000)];
      // median 16,500; |dev| = 6500,3500,1500,8500,4500,1500 → MAD 4,000 → swing 5,930 → bar 8,895
      expect(Usual.compare(rs(24000), jumpy).versus, Versus.usual);
      expect(Usual.compare(rs(26000), jumpy).versus, Versus.above);
      expect(Usual.compare(rs(7000), jumpy).label, '↓ ₹9,500 below usual');
    });

    test('only the last 6 months count', () {
      final c = Usual.compare(rs(100), [rs(9999), rs(9999), rs(100), rs(100), rs(100), rs(100), rs(100), rs(100)]);
      expect(c.usual, rs(100));
    });
  });

  group('Usual.cutDay (like for like)', () {
    test('current month at day 26 cuts each past month to its first 26 days, short months whole', () {
      expect(Usual.cutDay(DateTime(2026, 11), 26), 26);
      expect(Usual.cutDay(DateTime(2026, 2), 30), 28);
    });
  });

  group('Usual.whatMoved (C2)', () {
    test('names the biggest category rises with their share of the total rise', () {
      final moved = Usual.whatMoved(
        rise: rs(2800),
        now: {'Food': rs(8200), 'Outing': rs(1650), 'Rent': rs(7000), 'Transport': rs(2150)},
        usual: {'Food': rs(6300), 'Outing': rs(900), 'Rent': rs(7000), 'Transport': rs(2100)},
      );
      expect([for (final m in moved) m.name], ['Food', 'Outing']);
      expect(moved.first.increase, rs(1900));
      expect(moved.first.share, closeTo(1900 / 2700, 0.001), reason: 'share of all rises: 1900 + 750 + 50');
    });

    test('rises under 15% of the total are left out', () {
      final moved = Usual.whatMoved(rise: rs(2000), now: {'A': rs(2900), 'B': rs(1200)}, usual: {'A': rs(1000), 'B': rs(1100)});
      expect([for (final m in moved) m.name], ['A']);
    });
  });

  test('shares never pass 100% when other categories fall', () {
    final moved = Usual.whatMoved(
      rise: rs(8500),
      now: {'Outing': rs(13050), 'Food': rs(5100), 'Family': rs(2000)},
      usual: {'Outing': rs(3600), 'Food': rs(1900), 'Family': rs(4200)},
    );
    expect(moved.first.share, closeTo(9450 / 12650, 0.001));
    expect(moved.fold(0.0, (a, m) => a + m.share), lessThanOrEqualTo(1.0));
  });

  group('Usual.comparePeriod (C3)', () {
    test('flags over max(10% of the earlier period, ₹500 per month)', () {
      expect(Usual.comparePeriod(rs(63900), rs(59800), 3).versus, Versus.usual, reason: '₹4,100 < 10% (₹5,980)');
      expect(Usual.comparePeriod(rs(66000), rs(59800), 3).versus, Versus.above);
      expect(Usual.comparePeriod(rs(66000), 0, 3).versus, Versus.above, reason: 'none before: a real rise');
      expect(Usual.comparePeriod(rs(500), rs(-3000), 3).versus, Versus.above, reason: 'negative cash left before');
      expect(Usual.comparePeriod(rs(66000), rs(59800), 3).label, '↑ ₹6,200 vs the 3 months before');
      expect(Usual.comparePeriod(rs(60000), rs(59800), 3).label, 'About the same');
    });
  });

  group('Usual.trendLabel (C3)', () {
    test('rising N months in a row when the last 3+ complete months each rose', () {
      expect(Usual.risingRun([100, 90, 95, 100, 120]), 3);
      expect(Usual.risingRun([100, 100, 100]), 0);
      expect(Usual.risingRun([100, 120]), 0, reason: 'needs at least 3 rising');
      expect(Usual.risingRun([0, 0, 100, 200, 300]), 0, reason: 'a new category starting from 0 is not "rising"');
      expect(Usual.risingRun([0, 50, 100, 200, 300]), 3);
    });
  });
}
