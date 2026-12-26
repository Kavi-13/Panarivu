import 'package:budget_tracker/controllers/app_controller.dart';
import 'package:budget_tracker/controllers/backup_controller.dart';
import 'package:budget_tracker/controllers/spend_alert_controller.dart';
import 'package:budget_tracker/controllers/view_models.dart';
import 'package:budget_tracker/core/format.dart';
import 'package:budget_tracker/data/backup_files.dart';
import 'package:budget_tracker/data/excel_export.dart';
import 'package:budget_tracker/data/memory_repository.dart';
import 'package:budget_tracker/data/reminder_scheduler.dart';
import 'package:budget_tracker/data/repository.dart';
import 'package:budget_tracker/models/entry.dart';
import 'package:budget_tracker/models/insights.dart';
import 'package:budget_tracker/models/month_money.dart';
import 'package:budget_tracker/models/month_summary.dart';
import 'package:excel/excel.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fixtures.dart';

DateTime dec(int d) => DateTime(2026, 12, d);

/// The real month that prompted spec Part 4b: income ₹29,850, invested ₹7,500,
/// spent ₹22,198.57 by 19 December, no budgets.
List<Entry> realDecember() => [
      inc(29850, dec(1)),
      inv(7500, dec(2)),
      for (var d = 1; d <= 18; d++) exp(1200, dec(d)),
      exp(598.57, dec(19)),
    ];

MonthSummary summaryOf(List<Entry> entries, {DateTime? today, int autoLimit = 0, int expected = 0, Map<String, int> budgets = const {}}) =>
    MonthSummary(
      month: dec(1),
      today: today ?? dec(19),
      entries: entries,
      budgets: budgets,
      noSpendDays: const {},
      autoLimit: autoLimit,
      expectedIncome: expected,
    );

void main() {
  group('MonthMoney (spec M1, M2)', () {
    test('expected income: this month, unless under half the usual (salary not in yet)', () {
      expect(MonthMoney.expectedIncome(rs(29850), const []), rs(29850));
      expect(MonthMoney.expectedIncome(0, [rs(30000), 0, rs(28000), rs(31000)]), rs(30000));
      expect(MonthMoney.expectedIncome(0, [rs(28000), rs(30000)]), rs(29000));
      expect(MonthMoney.expectedIncome(0, const []), 0);
      // A lower month never plans on last month's higher income (the bug the December render showed).
      expect(MonthMoney.expectedIncome(rs(29850), [rs(43350), rs(43350), rs(43350)]), rs(29850));
      // A ₹50 cashback before salary is partial: plan on the usual (review finding).
      expect(MonthMoney.expectedIncome(rs(50), [rs(30000), rs(30000), rs(30000)]), rs(30000));
    });

    test('auto limit: income − max(investing, 20%) − 10% buffer', () {
      expect(MonthMoney.autoLimit(expectedIncome: rs(29850), investGoal: 0, investedThisMonth: rs(7500)), rs(19365));
      expect(MonthMoney.autoLimit(expectedIncome: rs(30000), investGoal: 0, investedThisMonth: 0), rs(21000), reason: '70% with no investing');
      expect(MonthMoney.autoLimit(expectedIncome: rs(30000), investGoal: rs(9000), investedThisMonth: rs(2000)), rs(18000));
      expect(MonthMoney.autoLimit(expectedIncome: 0, investGoal: 0, investedThisMonth: 0), 0);
      expect(MonthMoney.autoLimit(expectedIncome: rs(10000), investGoal: rs(20000), investedThisMonth: 0), 0, reason: 'never negative');
    });
  });

  group('MonthSummary month money (spec M3, M4)', () {
    test('cash left keeps investing separate; budgets beat the auto limit', () {
      final s = summaryOf(realDecember(), autoLimit: rs(19365));
      expect(s.left, rs(151.43));
      expect(s.limitTotal, rs(19365));
      expect(s.limitIsAuto, isTrue);
      expect(s.safePerDay, 0);
      final b = summaryOf(realDecember(), autoLimit: rs(19365), budgets: {'Food & groceries': rs(8300)});
      expect(b.limitTotal, rs(8300));
      expect(b.limitIsAuto, isFalse);
    });

    test('pace and projection count bulk splits once', () {
      final s = summaryOf([
        Entry(kind: EntryKind.expense, amountPaise: rs(9300), day: dayKey(dec(1)), category: 'Rent', batchId: 1),
        exp(1000, dec(5)),
      ], today: dec(10), autoLimit: rs(15500));
      expect(s.bulkSpent, rs(9300));
      expect(s.projectedSpent, rs(9300) + rs(3100), reason: 'rounded to whole rupees');
      expect(s.pace, closeTo(10300 / (15500 * 10 / 31), 1e-9));
    });

    test('pace ignores bulk splits booked on future days', () {
      // Rent ₹9,300 split ₹300/day over 31 days, ₹500 manual, day 6, limit ₹21,000.
      final s = summaryOf([
        for (var d = 1; d <= 31; d++)
          Entry(kind: EntryKind.expense, amountPaise: rs(300), day: dayKey(dec(d)), category: 'Rent', batchId: 1),
        exp(500, dec(3)),
      ], today: dec(6), autoLimit: rs(21000));
      expect(s.spentToDate, rs(1800 + 500));
      expect(s.pace, closeTo(2300 / (21000 * 6 / 31), 1e-9));
      expect(s.pace! < 1, isTrue);
      expect(SpendAlerts.check(month: s, firedLevel: 0, lastPushDay: 0, lastPaceDay: 0), isNull);
    });

    test('pctFine shows one decimal under 10%', () {
      expect(pctFine(151.43 / 29850), '0.5%');
      expect(pctFine(0.074), '7.4%');
      expect(pctFine(0.26), '26%');
      expect(pctFine(0.05), '5%');
    });
  });

  group('SpendAlerts (spec M6)', () {
    MonthSummary at(num spentRs, {int day = 15, int limit = 20000}) =>
        summaryOf([exp(spentRs, dec(1))], today: dec(day), autoLimit: rs(limit));

    test('crossing several thresholds fires only the highest, once', () {
      final a = SpendAlerts.check(month: at(19000), firedLevel: 0, lastPushDay: 0, lastPaceDay: 0)!;
      expect((a.level, a.push), (90, true));
      expect(a.title, contains('90%'));
      expect(SpendAlerts.check(month: at(19000), firedLevel: 90, lastPushDay: 0, lastPaceDay: 0), isNull);
    });

    test('50% is silent when spending is on pace, pushed when ahead', () {
      final onPace = SpendAlerts.check(month: at(10500, day: 25), firedLevel: 0, lastPushDay: 0, lastPaceDay: 0)!;
      expect((onPace.level, onPace.push), (50, false));
      final ahead = SpendAlerts.check(month: at(10500, day: 10), firedLevel: 0, lastPushDay: 0, lastPaceDay: 0)!;
      expect((ahead.level, ahead.push), (50, true));
    });

    test('at most one push a day; the threshold waits for tomorrow', () {
      final today = dayKey(dec(15));
      expect(SpendAlerts.check(month: at(15500), firedLevel: 50, lastPushDay: today, lastPaceDay: 0), isNull);
    });

    test('pace alert once in 7 days, only below the limit', () {
      // Day 8: 25% of the month gone, 40% of the limit spent.
      final m = at(8000, day: 8);
      final a = SpendAlerts.check(month: m, firedLevel: 0, lastPushDay: 0, lastPaceDay: 0);
      expect(a, isNotNull);
      expect(a!.level, isNull, reason: 'below 50%: the pace alert, not a threshold');
      expect(a.isPace, isTrue);
      expect(SpendAlerts.check(month: m, firedLevel: 0, lastPushDay: dayKey(dec(4)), lastPaceDay: dayKey(dec(4))), isNull);
      expect(SpendAlerts.check(month: m, firedLevel: 0, lastPushDay: dayKey(dec(1)), lastPaceDay: dayKey(dec(1))), isNotNull);
    });

    test('a higher limit re-opens thresholds spend is now below', () {
      expect(SpendAlerts.adjustFired(fired: 100, storedLimit: rs(35), limit: rs(21035), spent: rs(3000)), 0);
      expect(SpendAlerts.adjustFired(fired: 100, storedLimit: rs(35), limit: rs(21035), spent: rs(16000)), 75);
      expect(SpendAlerts.adjustFired(fired: 50, storedLimit: rs(20000), limit: rs(15000), spent: rs(12000)), 50,
          reason: 'a lower limit keeps the level; the next check fires the higher threshold');
      expect(SpendAlerts.adjustFired(fired: 90, storedLimit: 0, limit: rs(20000), spent: rs(1000)), 90);
    });

    test('100% says the limit is reached; past months never alert', () {
      final a = SpendAlerts.check(month: at(21000), firedLevel: 90, lastPushDay: 0, lastPaceDay: 0)!;
      expect(a.level, 100);
      expect(a.title, contains('reached'));
      final past = summaryOf([exp(21000, dec(1))], today: DateTime(2027, 1, 5), autoLimit: rs(20000));
      expect(SpendAlerts.check(month: past, firedLevel: 0, lastPushDay: 0, lastPaceDay: 0), isNull);
    });
  });

  group('App: the real December', () {
    late MemoryRepository repo;
    late AppController app;
    setUp(() async {
      repo = MemoryRepository();
      app = AppController(repo, clock: () => DateTime(2026, 12, 19, 18));
      await repo.saveEntries(realDecember());
      await app.load();
    });

    test('auto limit, cash left and the feed lead with cash left', () {
      expect(app.summary.limitTotal, rs(19365));
      expect(app.summary.left, rs(151.43));
      expect(app.leftLevel, InsightLevel.risk);
      expect(app.leftPerDay, rs(151.43) ~/ 12);
      expect(app.insights.length, lessThanOrEqualTo(5));
      expect(app.insights.first.id, InsightIds.cashLeft);
      expect(app.insights.first.level, InsightLevel.risk);
      expect(app.insights.first.title, contains('₹151.43 cash left for 12 days'));
      expect(app.insights.map((i) => i.id), contains(InsightIds.spendPace));
      expect(app.insights.map((i) => i.id), isNot(contains(InsightIds.spendShare)), reason: 'cash risk already says it');
    });

    test('income split: spent 74%, invested 25%, left 0.5%', () {
      final s = app.incomeSplit;
      expect(s.base, rs(29850));
      expect(s.overBy, 0);
      expect([for (final p in s.parts) p.label], ['Spent', 'Invested', 'Cash left']);
      expect(pctFine(s.parts.last.share), '0.5%');
    });

    test('auto limit can be turned off in settings', () async {
      await app.setAutoLimit(false);
      expect(app.summary.limitTotal, 0);
      expect(app.hasBudget, isFalse);
      expect(await repo.getInt(SettingKeys.autoLimit, fallback: 1), 0);
      final again = AppController(repo, clock: () => DateTime(2026, 12, 19, 18));
      await again.load();
      expect(again.autoLimitOn, isFalse);
    });

    test('spend alerts: one push for 100%, recorded, not repeated', () async {
      final fake = FakeReminderScheduler();
      final alerts = SpendAlertController(app, fake);
      await alerts.init();
      expect(fake.alerts.length, 1);
      expect(fake.alerts.single.title, contains('reached your auto limit'));
      expect(await repo.getInt(SettingKeys.alertLevel(202612)), 100);
      await repo.saveEntries([exp(50, dec(19))]);
      await app.load();
      await alerts.check();
      expect(fake.alerts.length, 1, reason: 'one push a day, and 100% already fired');
      alerts.dispose();
    });

    test('spend alerts off, or notifications blocked: nothing shown, nothing lost', () async {
      final blocked = FakeReminderScheduler(permission: false);
      final alerts = SpendAlertController(app, blocked);
      await alerts.init();
      expect(blocked.alerts, isEmpty);
      expect(alerts.permissionGranted, isFalse);
      expect(await repo.getInt(SettingKeys.alertLevel(202612)), 0, reason: 'stays pending until allowed');
      await alerts.setEnabled(false);
      expect(await repo.getInt(SettingKeys.spendAlerts, fallback: 1), 0);
      alerts.dispose();
    });

    test('asks for notification permission once, when the first alert is due', () async {
      final blocked = FakeReminderScheduler(permission: false);
      final alerts = SpendAlertController(app, blocked);
      await alerts.init();
      expect(blocked.permissionRequests, 1);
      await alerts.check();
      expect(blocked.permissionRequests, 1, reason: 'never nags');
      blocked.permission = true;
      await alerts.onResume();
      expect(blocked.alerts.length, 1, reason: 'allowed in settings: the pending alert shows on resume');
      alerts.dispose();
    });

    test('alert state stays on the phone: not in backups', () async {
      final fake = FakeReminderScheduler();
      final alerts = SpendAlertController(app, fake);
      await alerts.init();
      final backup = BackupController(app, FakeBackupFiles(), clock: () => DateTime(2026, 12, 19, 18));
      final json = await backup.backupJson();
      expect(json, isNot(contains('spend_alert_')));
      alerts.dispose();
    });

    test('past months get no auto limit', () async {
      await app.changeMonth(-1);
      expect(app.summary.autoLimit, 0);
    });

    test('Excel export: summary, entries and categories sheets', () async {
      final files = FakeBackupFiles();
      final backup = BackupController(app, files, clock: () => DateTime(2026, 12, 19, 18));
      expect(await backup.exportExcel(allData: false), isTrue);
      final bytes = files.savedBytes['panarivu-2026-12.xlsx']!;
      final xl = Excel.decodeBytes(bytes);
      expect(xl.tables.keys, containsAll([ExcelExport.summarySheet, ExcelExport.entriesSheet, ExcelExport.categorySheet]));
      final summary = xl.tables[ExcelExport.summarySheet]!.rows;
      expect(summary[0].map((c) => c?.value.toString()).first, 'Month');
      final row = summary[1].map((c) => c?.value).toList();
      expect(row[0].toString(), 'December 2026');
      num numOf(Object? v) => switch (v) { IntCellValue(:final value) => value, DoubleCellValue(:final value) => value, _ => double.nan };
      expect(numOf(row[1]), 29850);
      expect(numOf(row[3]), 7500);
      expect(numOf(row[4]), closeTo(151.43, 0.001));
      expect(xl.tables[ExcelExport.entriesSheet]!.maxRows, realDecember().length + 1);
      expect(await backup.exportExcel(allData: true, target: BackupTarget.share), isTrue);
      expect(files.sharedBytes.keys.single, 'panarivu-all-2026-12-19.xlsx');
    });
  });

  test('review scenario: cashback before salary, then salary; alerts track the real limit', () async {
    final repo = MemoryRepository();
    var now = DateTime(2026, 12, 2, 10);
    // three earlier months of ₹30,000 salary
    await repo.saveEntries([for (final m in [9, 10, 11]) inc(30000, DateTime(2026, m, 1))]);
    await repo.saveEntries([exp(3000, dec(1)), inc(50, dec(2), 'Cashback')]);
    final app = AppController(repo, clock: () => now);
    await app.load();
    expect(app.summary.limitTotal, rs(21000), reason: '₹50 is partial: plan on the usual ₹30,000');
    final fake = FakeReminderScheduler();
    final alerts = SpendAlertController(app, fake);
    await alerts.init();
    expect(fake.alerts, isEmpty, reason: '₹3,000 of ₹21,000 on day 2 is not an alert');
    now = DateTime(2026, 12, 15, 10);
    await repo.saveEntries([inc(30000, dec(7)), exp(19000, dec(14))]);
    await app.load();
    await alerts.check();
    expect(fake.alerts.single.title, contains('reached'), reason: '₹22,000 of ₹21,035 fires 100%');
    alerts.dispose();
  });
}
