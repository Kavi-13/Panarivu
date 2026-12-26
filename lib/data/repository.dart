import '../models/backup.dart';
import '../models/categories.dart';

export '../models/categories.dart' show DuplicateCategoryError;
import '../models/entry.dart';
import '../models/goals.dart';
import '../models/reconcile/mail_link.dart';

/// Version of the stored data layout. SQLite migrates up to it; backups record it
/// and a backup from a newer version is refused.
const dataSchemaVersion = 8;

/// Storage contract. Views never see this; controllers do.
/// A future Google Sheets sync is another implementation or a decorator of this.
abstract class BudgetRepository {
  Future<List<Entry>> entriesBetween(int fromDay, int toDay);
  Future<List<Entry>> entriesOfKinds(Set<EntryKind> kinds);

  /// Saves [entries] in one transaction. An entry whose personId is negative refers
  /// to `newPeople[-personId - 1]`, which is created first.
  /// Also deletes every entry of [replaceBatches] in the same transaction (bulk re-split).
  Future<void> saveEntries(List<Entry> entries, {List<Person> newPeople = const [], List<int> replaceBatches = const []});
  Future<void> deleteEntry(int id);

  /// In one transaction: creates [newPeople] (negative personId placeholders as in
  /// [saveEntries]), replaces each entry of [update] (matched by id), inserts [insert]
  /// and deletes [delete]; records [usedMails] as used. Used to split, re-split or un-split
  /// a saved expense, and by bank mail sync so an entry and its mail id land together.
  Future<void> updateEntries(
      {List<Entry> update = const [],
      List<Entry> insert = const [],
      List<int> delete = const [],
      List<Person> newPeople = const [],
      List<UsedMail> usedMails = const []});

  /// Deletes every entry of one bulk split. Returns how many were removed.
  Future<int> deleteBatch(int batchId);

  Future<List<Person>> people();

  /// Creates a person (name required, phone optional) and returns it with its id.
  Future<Person> addPerson(Person person);

  /// Changes a person's name / phone. Throws [StateError] for an unknown id.
  Future<void> updatePerson(Person person);

  // ---- master data: expense categories, income sources, investment types ----
  /// All master records of every type, archived included, ordered by name.
  Future<List<BudgetCategory>> categories();

  /// Creates a master record. Names are unique per [type], ignoring case:
  /// throws [DuplicateCategoryError] on a clash.
  /// [unit] matters for investment types only (gold and silver are counted in grams).
  Future<BudgetCategory> addCategory(String name, Need kind,
      {MasterType type = MasterType.expense, Liquidity? liquidity, MeasureUnit unit = MeasureUnit.rupees});

  /// Renames / re-tags a category (Need/Want, archived, isObligation, unit). A rename also
  /// updates past entries, budgets and goal targets in one transaction. Throws [DuplicateCategoryError] on a name clash.
  Future<void> updateCategory(BudgetCategory category);

  // ---- savings goals ----
  /// Every goal with its targets, nearest target date first.
  Future<List<Goal>> goals();

  /// Creates a goal (no id) or replaces one, targets included, in one transaction.
  /// Returns it with its id. Throws [StateError] for an unknown id.
  Future<Goal> saveGoal(Goal goal);

  /// Deletes a goal; its investments stay, no longer linked to it.
  Future<void> deleteGoal(int id);

  // ---- budgets are per month (monthKey = yyyymm) ----
  Future<Map<String, int>> budgets(int monthKey);

  /// Limits of every month in [fromMonth]..[toMonth] (monthKeys, inclusive):
  /// monthKey → category → paise. Months without limits are left out.
  Future<Map<int, Map<String, int>>> budgetsBetween(int fromMonth, int toMonth);
  Future<void> setBudget(int monthKey, String category, int limitPaise); // <= 0 removes it

  /// Latest month before [monthKey] that has any budget, or null.
  Future<int?> latestBudgetMonthBefore(int monthKey);

  /// Copies all limits of [fromMonth] into [toMonth], skipping categories that
  /// already have a limit there. Returns how many were copied.
  Future<int> copyBudgets(int fromMonth, int toMonth);

  Future<Set<int>> noSpendDays(int fromDay, int toDay);
  Future<void> setNoSpend(int day, bool value);

  Future<int> getInt(String key, {int fallback = 0});
  Future<void> setInt(String key, int value);

  // ---- Reconcile (Gmail) ----
  /// Which of [messageIds] were already used.
  Future<Set<String>> usedMailIds(Iterable<String> messageIds);

  /// Records mails as used. A mail already recorded keeps its first date.
  Future<void> addUsedMails(List<UsedMail> mails);

  /// Deletes ids of mails received before [floor] (the 3-month rule).
  Future<void> deleteUsedMailsBefore(DateTime floor);

  /// A user-configured list for bank mail sync ([MailList]), lower case, sorted.
  Future<List<String>> mailList(MailList list);

  /// Replaces the whole list.
  Future<void> setMailList(MailList list, List<String> values);

  // ---- backup ----
  /// Every row of every table (ids kept), stamped with the storage schema version.
  Future<BackupSnapshot> exportAll();

  /// Replaces ALL data with [snapshot] in one transaction, keeping its ids so
  /// person/category links hold. On any failure nothing changes.
  Future<void> importAll(BackupSnapshot snapshot);
}

class SettingKeys {
  SettingKeys._();
  static const investGoal = 'invest_goal_paise';

  /// Appearance: ThemePref.index (0 system, 1 light, 2 dark). Default light (brand look).
  static const themePref = 'theme_pref';

  /// Daily reminder (see models/reminder_plan.dart). Booleans stored as 0/1.
  static const reminderEnabled = 'reminder_enabled';
  static const reminderMinute = 'reminder_minute'; // minute of day, default 21:00
  static const reminderDays = 'reminder_days'; // weekday bitmask, bit0 = Monday
  static const reminderMissed = 'reminder_missed';
  static const reminderBatteryTipShown = 'reminder_battery_tip';

  /// Day of the month the salary arrives (1–31, default 1). Used by pay-yourself-first (A9).
  static const payday = 'payday';
  static const paydayDefault = 1;

  /// Last level shown for a banded mindset metric (InsightLevel.index + 1; 0 = none),
  /// so the feed does not flicker around a band edge (hysteresis, spec Part 4).
  static String mindsetLevel(String metricId) => 'mindset_level_$metricId';

  /// Backup: when the last backup file was written (ms since epoch; 0 = never),
  /// and until when the Home "back up your data" nudge is hidden (ms since epoch).
  static const lastBackupAt = 'backup_last_at';
  static const backupNudgeUntil = 'backup_nudge_until';

  /// Spec M2: derive a spending limit from income when there are no budgets (0/1, default 1).
  static const autoLimit = 'auto_limit_enabled';

  /// Spec M6: spending alerts (0/1, default 1), the highest threshold handled per month,
  /// and the day keys of the last push and the last "ahead of pace" push.
  static const spendAlerts = 'spend_alerts_enabled';
  static String alertLevel(int monthKey) => 'spend_alert_level_$monthKey';
  static String alertLimit(int monthKey) => 'spend_alert_limit_$monthKey';
  static const alertLastPush = 'spend_alert_last_push';
  static const alertLastPace = 'spend_alert_last_pace';
  static const alertPermissionAsked = 'spend_alert_permission_asked';

  /// Alert state belongs to this phone (what it already showed), like [deviceLocal].
  static const _alertPrefix = 'spend_alert_';

  /// Settings that belong to this phone, not to the data: a restore keeps the
  /// phone's current values (reminders need this phone's notification permission).
  static const deviceLocal = {
    lastBackupAt,
    backupNudgeUntil,
    reminderEnabled,
    reminderMinute,
    reminderDays,
    reminderMissed,
    reminderBatteryTipShown,
    spendAlerts,
    alertLastPush,
    alertLastPace,
    alertPermissionAsked,
  };

  /// True for settings a backup leaves out and a restore keeps from this phone.
  static bool isDeviceLocal(String key) => deviceLocal.contains(key) || key.startsWith(_alertPrefix);
}
