/// A bank mail that was already used (confirmed a payment, became an entry, or was
/// ignored). Only the Gmail message id and the mail's own date are kept, never its text.
/// A used mail is never used again, so one alert confirms at most one payment.
class UsedMail {
  final String messageId;
  final DateTime mailAt; // the mail's received time (Gmail internalDate), not when we looked
  const UsedMail(this.messageId, this.mailAt);
}

/// The 3-month rule (docs/design/reconcile-notes.md): keep used-mail ids of the current
/// month and the 3 months before it. When a month drops out its ids are deleted and the
/// scan floor moves to the start of the oldest kept month, so Gmail is never searched
/// before the floor and a deleted id can never be met again.
class MailRetention {
  static const keepMonths = 3;

  /// Settings key holding the floor (ms since epoch).
  static const floorKey = 'reconcile.floor';

  /// Start of the oldest kept month for [now]: 20 Dec 2026 → 1 Sep 2026.
  static DateTime floorFor(DateTime now) => DateTime(now.year, now.month - keepMonths);
}

/// User-configured lists for bank mail sync (Settings → Bank mail sync).
enum MailList {
  /// Alert sender addresses to read, e.g. alerts@hdfcbank.bank.in.
  senders,

  /// The user's own names and UPI IDs: mails to/from these are self transfers, skipped.
  self,

  /// The connected Gmail address (one value), so a reopen restores it without the
  /// Google sign-in sheet. Belongs to this phone; not in backups.
  account,
}

/// Settings keys for bank mail sync (the int `settings` table; dates as ms since epoch).
class MailSettings {
  static const enabled = 'reconcile.enabled';
  static const syncFrom = 'reconcile.syncFrom';
  static const lastSync = 'reconcile.lastSync';

  /// Earliest date the Unknown search has fully covered (so later syncs only look at
  /// new mail, unless the user moves "Sync from" earlier).
  static const coveredFrom = 'reconcile.coveredFrom';

  /// Belong to this phone's sync, not to the user's data: never exported in a backup,
  /// ignored on restore (where the floor is set to now instead).
  static const deviceState = {MailRetention.floorKey, lastSync, coveredFrom};
}
