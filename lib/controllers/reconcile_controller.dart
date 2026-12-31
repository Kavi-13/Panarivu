import 'package:flutter/foundation.dart' show ChangeNotifier, debugPrint;

import '../core/format.dart' show dateOnly, dayKey, fromDayKey;
import '../data/gmail_source.dart';
import '../models/categories.dart';
import '../models/entry.dart';
import '../models/ledger.dart';
import '../models/reconcile/mail_link.dart';
import '../models/reconcile/payment_email.dart';
import '../models/reconcile/reconciler.dart';
import '../models/split.dart';
import 'app_controller.dart';

/// What the user picked for an unknown mail or an "Unknown" entry.
sealed class UnknownTag {
  const UnknownTag();
}

/// Money out → an expense in this category.
class AsExpense extends UnknownTag {
  final String category;
  const AsExpense(this.category);
}

/// Money in → income from this source.
class AsIncome extends UnknownTag {
  final String source;
  const AsIncome(this.source);
}

/// Money in → someone paid you back. [personId] null means a new person called [name].
class AsRepayment extends UnknownTag {
  final int? personId;
  final String name;
  const AsRepayment({required this.personId, required this.name});
}

/// A money-in mail (saved as Unknown, or still "New") that looks like [who] paying you back.
class PaidBack {
  final PersonBalance who;
  final Entry? entry; // an Unknown income entry
  final PaymentEvidence? mail; // a "New" mail of the last hour
  const PaidBack(this.who, {this.entry, this.mail});
  int get amountPaise => entry?.amountPaise ?? mail!.amountPaise;
  String? get payee => entry?.payee ?? mail!.payee;
  String get key => entry != null ? 'e${entry!.id}' : 'm${mail!.messageId}';
}

/// Bank mail sync (docs/design/reconcile-notes.md). Bank alert mails in Gmail confirm
/// pending UPI payments; a mail no entry explains is saved as an "Unknown" expense or
/// income (after a 1-hour grace) for the user to re-tag. Self transfers are skipped.
///
/// Storage: used-mail ids + the mail's date (3-month rule), the user's sender and
/// self lists, and a few settings. Mail text is never stored; an Unknown entry keeps
/// only what an entry holds (amount, date, payee, UPI ID, bank ref).
class ReconcileController extends ChangeNotifier {
  ReconcileController(this.app, this.source, {this.parser = const PaymentEmailParser(), this.reconciler = const Reconciler()}) {
    app.addListener(_onAppChanged);
  }

  final AppController app;
  final PaymentEmailSource source;
  final PaymentEmailParser parser;
  final Reconciler reconciler;

  /// Coming back to the app checks again, but not more often than this.
  static const resumeGap = Duration(minutes: 2);

  /// Long windows are searched in pieces this size, so Gmail's result cap never drops mail.
  static const chunk = Duration(days: 7);

  /// Re-read this much before the last sync: mail that was still "New" then is saved now.
  static const overlap = Duration(days: 1);

  /// Gmail ids asked for per window. A window that fills it is split in half and read
  /// again, so a busy week never silently drops its oldest mails.
  static const listCap = 300;

  // ---- settings (Settings → Bank mail sync) ----
  bool enabled = false;
  List<String> senders = const [];
  List<String> self = const [];
  DateTime? syncFrom;
  DateTime? lastSync;
  DateTime? _coveredFrom;

  // ---- state ----
  bool busy = false;
  String? error;
  Map<int, ReconcileResult> _results = const {};

  /// Unknown mails younger than [MailSync.grace]: shown as "New", not saved yet.
  List<PaymentEvidence> newMails = const [];

  /// Entries still tagged "Unknown" (saved from bank mail), newest first.
  List<Entry> unknownEntries = const [];

  /// Payments confirmed automatically in this session (shown as "done").
  List<ReconcileResult> autoConfirmed = const [];

  /// What the last sync did, for the status line.
  ({int confirmed, int saved, int selfSkipped})? lastResult;

  /// Parsed mails of this session, by id. Memory only, never stored.
  final _cache = <String, PaymentEvidence?>{};

  /// Entries from the 3-month floor to today, read from the repository (not the month
  /// on screen, so a pending payment of another month is never missed).
  List<Entry> _recent = const [];
  Future<void>? _loading;
  bool _again = false;

  /// The stored scan floor (a backup restore moves it to the restore time).
  DateTime? _floor;

  bool get available => source.available;
  bool get connected => source.account != null;
  String? get account => source.account;

  /// Sync on, connected and something to read.
  bool get canSync => enabled && connected && senders.isNotEmpty;

  /// Sync is on but Gmail isn't connected (a lost grant, or connected before 1.13 when
  /// the address wasn't saved): Home and the menu ask for Connect.
  bool get needsReconnect => enabled && available && !connected;

  String? _savedAccount; // the address saved at connect (MailList.account)

  /// A failed silent restore (no network at open) is tried again before a sync.
  Future<void> _restoreQuietly() async {
    final a = _savedAccount;
    if (!enabled || connected || a == null) return;
    try {
      await source.restore(account: a);
    } catch (e) {
      debugPrint('Gmail restore failed: ${e.runtimeType}');
    }
    if (connected) notifyListeners();
  }

  /// "Sync from" can't be before this: the 3-month rule, or a later floor set by a restore.
  DateTime get earliestSyncFrom {
    final rule = MailRetention.floorFor(app.clock());
    final f = _floor;
    return f != null && f.isAfter(rule) ? dateOnly(f) : rule;
  }

  DateTime get today => dateOnly(app.clock());

  /// The date mail is actually read from: "Sync from" kept inside [earliestSyncFrom]..today.
  DateTime get syncFromShown {
    final d = syncFrom ?? today.subtract(const Duration(days: 7));
    if (d.isBefore(earliestSyncFrom)) return earliestSyncFrom;
    return d.isAfter(today) ? today : d;
  }

  /// Every payment still pending, newest first, with the last sync's finding for it.
  List<ReconcileResult> get toConfirm =>
      [for (final p in pendingNow()) _results[p.entryId] ?? ReconcileResult(p, Verdict.noEvidence)];

  int get unknownCount => newMails.length + unknownEntries.length;

  /// "Not this" taps of this session: shown in Unknown only.
  final _notPaidBack = <String>{};

  /// Money-in mails that look like someone who owes you paying you back, newest first.
  List<PaidBack> get paidBack {
    final owing = app.owingYou;
    if (owing.isEmpty) return const [];
    // What each person still owes after the suggestions already made: two ₹500 mails
    // never offer ₹1,000 against a ₹500 balance.
    final left = {for (final b in owing) b.person.id: b.owesYou};
    final out = <PaidBack>[];
    void offer(String key, String? payee, int amount, PaidBack Function(PersonBalance) make) {
      if (_notPaidBack.contains(key)) return;
      final now = [for (final b in owing) PersonBalance(b.person, left[b.person.id]!, b.youOwe, b.openSinceDay)];
      final who = MailSync.paidBackBy(payee, amount, now);
      if (who == null) return;
      left[who.person.id] = who.owesYou - amount;
      out.add(make(who)); // with what is left after earlier cards, so "After this" adds up
    }

    for (final ev in newMails.where((m) => !m.isDebit)) {
      offer('m${ev.messageId}', ev.payee, ev.amountPaise, (b) => PaidBack(b, mail: ev));
    }
    for (final e in unknownEntries.where((e) => e.kind == EntryKind.income)) {
      offer('e${e.id}', e.payee, e.amountPaise, (b) => PaidBack(b, entry: e));
    }
    return out;
  }

  /// "Yes, record repayment": the mail or Unknown entry becomes [PaidBack.who]'s repayment.
  Future<bool> confirmPaidBack(PaidBack p) {
    final tag = AsRepayment(personId: p.who.person.id, name: p.who.person.name);
    return p.entry != null ? retag(p.entry!, tag) : tagNew(p.mail!, tag);
  }

  /// "Not this": stays in Unknown, to tag by hand.
  void notPaidBack(PaidBack p) {
    _notPaidBack.add(p.key);
    notifyListeners();
  }

  @override
  void dispose() {
    app.removeListener(_onAppChanged);
    super.dispose();
  }

  void _onAppChanged() {
    notifyListeners();
    _refresh(); // a payment or Unknown entry may have changed elsewhere (Home, expense sheet)
  }

  Future<void> init() async {
    try {
      final r = app.repo;
      enabled = await r.getInt(MailSettings.enabled) == 1;
      senders = await r.mailList(MailList.senders);
      self = await r.mailList(MailList.self);
      syncFrom = _date(await r.getInt(MailSettings.syncFrom));
      lastSync = _date(await r.getInt(MailSettings.lastSync));
      _coveredFrom = _date(await r.getInt(MailSettings.coveredFrom));
      _floor = _date(await r.getInt(MailRetention.floorKey));
      await _refresh();
      _savedAccount = (await r.mailList(MailList.account)).firstOrNull;
      if (enabled) await source.restore(account: _savedAccount);
    } catch (e) {
      debugPrint('Reconcile init failed: ${e.runtimeType}');
    }
    notifyListeners();
    await onResume(); // opening the app: check bank mail when a payment is waiting
  }

  static DateTime? _date(int ms) => ms == 0 ? null : DateTime.fromMillisecondsSinceEpoch(ms);

  // ---- settings actions ----

  /// Turning sync on the first time fills HDFC's sender and "Sync from" = 7 days ago.
  Future<bool> setEnabled(bool on) => _run(() async {
        final r = app.repo;
        if (on) {
          if (senders.isEmpty) {
            await r.setMailList(MailList.senders, MailSync.defaultSenders);
            senders = MailSync.defaultSenders;
          }
          if (syncFrom == null) await _saveSyncFrom(dateOnly(app.clock()).subtract(const Duration(days: 7)));
          if (!connected) await source.restore(account: _savedAccount);
        }
        await r.setInt(MailSettings.enabled, on ? 1 : 0);
        enabled = on;
      });

  /// Saves the comma-separated sender list. Returns false (and sets [error]) when a part
  /// is not an e-mail address or nothing is left.
  Future<bool> saveSenders(String csv) async {
    final p = MailSync.parseSenders(csv);
    if (p.invalid.isNotEmpty || p.valid.isEmpty) {
      error = p.invalid.isNotEmpty ? 'Not a mail ID: ${p.invalid.join(', ')}' : 'Add at least one sender mail ID.';
      notifyListeners();
      return false;
    }
    return _run(() async {
      final added = p.valid.any((x) => !senders.contains(x));
      await app.repo.setMailList(MailList.senders, p.valid);
      senders = p.valid;
      if (added) await _forgetCoverage(); // a new sender's mail since "Sync from" is read too
    });
  }

  /// Saves the user's own names / UPI IDs (self transfers are skipped).
  Future<bool> saveSelf(String csv) => _run(() async {
        final list = MailSync.parseSelf(csv);
        await app.repo.setMailList(MailList.self, list);
        self = list;
      });

  /// Mail before this date is never read. Clamped to [earliestSyncFrom]..today.
  Future<bool> setSyncFrom(DateTime d) => _run(() => _saveSyncFrom(d));

  Future<void> _saveSyncFrom(DateTime d) async {
    final today = dateOnly(app.clock());
    var day = dateOnly(d);
    if (day.isBefore(earliestSyncFrom)) day = earliestSyncFrom;
    if (day.isAfter(today)) day = today;
    await app.repo.setInt(MailSettings.syncFrom, day.millisecondsSinceEpoch);
    syncFrom = day;
  }

  Future<bool> connect() => _run(() async {
        await source.connect();
        final a = _savedAccount = source.account;
        await app.repo.setMailList(MailList.account, [?a]);
        if (enabled) await _scan();
      });

  Future<bool> disconnect() => _run(() async {
        await source.disconnect();
        _savedAccount = null;
        await app.repo.setMailList(MailList.account, const []);
        await _forgetCoverage(); // the next account is read from "Sync from", not from the last sync
        autoConfirmed = const [];
        _results = const {};
        newMails = const [];
        _cache.clear();
      });

  /// The next sync reads the whole Unknown window again, from "Sync from".
  Future<void> _forgetCoverage() async {
    _coveredFrom = null;
    await app.repo.setInt(MailSettings.coveredFrom, 0);
  }

  // ---- syncing ----

  Future<bool> scan() => _run(_scan);

  /// Back in the app (e.g. after paying in the UPI app): sync when something is pending.
  Future<void> onResume() async {
    await _restoreQuietly();
    if (!canSync) return;
    await _refresh();
    if (_pendingEntries.isNotEmpty) await checkIfStale();
  }

  /// Opening Reconcile: sync unless one just ran.
  Future<void> checkIfStale() async {
    if (busy) return;
    await _restoreQuietly();
    final last = lastSync;
    if (!canSync || busy || (last != null && app.clock().difference(last).abs() < resumeGap)) return;
    await scan();
  }

  /// Pending payments (expenses; their split shares follow), newest first.
  List<Entry> get _pendingEntries =>
      _recent.where((e) => e.pending && e.kind == EntryKind.expense).toList()..sort((a, b) => b.day.compareTo(a.day));

  /// A payment: the expense plus its "owes you" shares.
  List<Entry> _paymentOf(Entry e) => [
        e,
        if (e.splitGroup != null)
          ..._recent.where((x) => x.splitGroup == e.splitGroup && x.id != e.id && x.kind == EntryKind.lent),
      ];

  List<PendingPayment> pendingNow() => [
        for (final e in _pendingEntries)
          PendingPayment(
            entryId: e.id!,
            totalPaise: Split.originalTotal(e, _paymentOf(e).skip(1)),
            day: fromDayKey(e.day),
            paidAt: e.paidAt,
            payee: e.payee,
            vpa: e.vpa,
            upiRef: e.bankRef,
          ),
      ];

  Future<void> _scan() async {
    if (!enabled) throw ArgumentError('Bank mail sync is off. Turn it on in Settings → Bank mail sync.');
    if (senders.isEmpty) throw ArgumentError('Add a sender mail ID in Settings → Bank mail sync.');
    final now = app.clock();
    await _refresh();
    final floor = await _applyRetention(now);
    var start = syncFrom ?? dateOnly(now).subtract(const Duration(days: 7));
    if (start.isBefore(floor)) start = floor; // never read before the floor or "Sync from"

    // Unknown: only new mail since the last sync, unless "Sync from" moved earlier.
    final covered = _coveredFrom;
    var unknownFrom = start;
    final last = lastSync;
    if (covered != null && !covered.isAfter(start) && last != null) {
      final since = last.subtract(overlap);
      if (since.isAfter(unknownFrom)) unknownFrom = since;
    }
    final pending = pendingNow();
    final windows = searchWindows(pending, now, start, unknownFrom);

    final known = senders.toSet();
    final ids = <String>{};
    for (final (from, to) in windows) {
      ids.addAll(await _listAll(from, to));
    }
    final used = await app.repo.usedMailIds(ids);
    final evidence = <PaymentEvidence>[];
    final skip = <UsedMail>[];
    for (final id in ids.where((id) => !used.contains(id))) {
      final raw = _cache.containsKey(id) ? null : await source.get(id);
      final ev = _cache.containsKey(id) ? _cache[id] : (_cache[id] = parser.parse(raw!));
      if (ev != null && known.contains(ev.sender)) {
        evidence.add(ev);
      } else if (raw != null) {
        skip.add(UsedMail(id, raw.receivedAt)); // not a transaction: never download it again
      }
    }
    if (skip.isNotEmpty) await app.repo.addUsedMails(skip);

    final outcome = reconciler.match(pending, evidence, known: await _knownEntries(windows.first.$1, now));
    await _absorb(outcome.absorbed);
    final auto = outcome.pending.where((r) => r.verdict == Verdict.autoPaid).toList();
    for (final r in auto) {
      await _markPaid(r.payment.entryId, r.evidence!);
    }
    autoConfirmed = [...auto, ...autoConfirmed];
    _results = {for (final r in outcome.pending) if (r.verdict != Verdict.autoPaid) r.payment.entryId: r};
    // A "failed" mail no pending payment points at has nothing left to do: never re-read it.
    final shown = {for (final r in outcome.pending) ?r.evidence?.messageId};
    await app.repo.addUsedMails([
      for (final ev in evidence)
        if (ev.status == EvidenceStatus.failed && !shown.contains(ev.messageId)) UsedMail(ev.messageId, ev.at),
    ]);

    // Unknown mails: self transfers skipped; older than the grace → "Unknown" entries.
    final fresh = <PaymentEvidence>[], toSave = <PaymentEvidence>[], selfMails = <PaymentEvidence>[];
    for (final ev in outcome.unknown) {
      if (MailSync.isSelfTransfer(ev, self)) {
        selfMails.add(ev);
      } else if (now.difference(ev.at) >= MailSync.grace) {
        toSave.add(ev);
      } else {
        fresh.add(ev);
      }
    }
    await app.repo.addUsedMails([for (final ev in selfMails) UsedMail(ev.messageId, ev.at)]);
    await _saveAsUnknown(toSave);
    if (auto.isNotEmpty || toSave.isNotEmpty || outcome.absorbed.isNotEmpty) await app.load();
    newMails = fresh;

    lastResult = (confirmed: auto.length, saved: toSave.length, selfSkipped: selfMails.length);
    lastSync = now;
    final coveredNow = covered == null || unknownFrom.isBefore(covered) ? unknownFrom : covered;
    _coveredFrom = coveredNow;
    await app.repo.setInt(MailSettings.lastSync, now.millisecondsSinceEpoch);
    await app.repo.setInt(MailSettings.coveredFrom, coveredNow.millisecondsSinceEpoch);
    await _refresh();
  }

  /// Every id in [from, to]: a window that hits [listCap] is split and read again.
  Future<List<String>> _listAll(DateTime from, DateTime to) async {
    final ids = await source.listIds(from, to, senders, max: listCap);
    final span = to.difference(from);
    if (ids.length < listCap || span <= const Duration(hours: 1)) return ids;
    final mid = from.add(span ~/ 2);
    return [...await _listAll(from, mid), ...await _listAll(mid, to)];
  }

  /// A saved entry explained these mails: mark them used and give a ref-less entry the
  /// mail's bank ref, in one transaction, so the entry can never explain another mail.
  Future<void> _absorb(List<(int, PaymentEvidence)> absorbed) async {
    if (absorbed.isEmpty) return;
    final byId = {for (final e in await app.repo.entriesBetween(dayKey(absorbed.map((x) => x.$2.at).reduce((a, b) => a.isBefore(b) ? a : b)) - 2, dayKey(app.clock()) + 1)) e.id: e};
    await app.repo.updateEntries(
      update: [
        for (final (id, ev) in absorbed)
          if (byId[id] case final e? when e.upiRef == null && ev.upiRef != null) e.copyWith(upiRef: ev.upiRef),
      ],
      usedMails: [for (final (_, ev) in absorbed) UsedMail(ev.messageId, ev.at)],
    );
  }

  /// Gmail search windows for one sync, oldest first, merged where they overlap and cut
  /// into [chunk]-sized pieces: each pending payment (2 minutes before it to the end of the
  /// next day: late mails) and the Unknown window [unknownFrom, now]; nothing before [start].
  static List<(DateTime, DateTime)> searchWindows(List<PendingPayment> pending, DateTime now, DateTime start, DateTime unknownFrom) {
    DateTime clip(DateTime t) => t.isBefore(start) ? start : (t.isAfter(now) ? now : t);
    final raw = <(DateTime, DateTime)>[
      (unknownFrom, now),
      for (final p in pending)
        // From the payment (or its day) to the end of the next day: a late mail is
        // still found and suggested, never saved as Unknown while the payment is pending.
        (p.paidAt?.subtract(Reconciler.before) ?? p.day, DateTime(p.day.year, p.day.month, p.day.day + 2)),
    ];
    final clipped = [for (final (a, b) in raw) (clip(a), clip(b))].where((w) => w.$1.isBefore(w.$2)).toList()
      ..sort((x, y) => x.$1.compareTo(y.$1));
    final merged = <(DateTime, DateTime)>[];
    for (final w in clipped) {
      if (merged.isNotEmpty && !w.$1.isAfter(merged.last.$2)) {
        final last = merged.removeLast();
        merged.add((last.$1, w.$2.isAfter(last.$2) ? w.$2 : last.$2));
      } else {
        merged.add(w);
      }
    }
    if (merged.isEmpty) merged.add((clip(unknownFrom), now));
    return [
      for (final (a, b) in merged)
        for (var t = a; t.isBefore(b); t = t.add(chunk)) (t, t.add(chunk).isAfter(b) ? b : t.add(chunk)),
    ];
  }

  /// The 3-month rule: delete ids of mails before the floor and move the floor up.
  Future<DateTime> _applyRetention(DateTime now) async {
    final due = MailRetention.floorFor(now);
    final stored = DateTime.fromMillisecondsSinceEpoch(await app.repo.getInt(MailRetention.floorKey));
    if (!stored.isBefore(due)) return _floor = stored; // e.g. moved to "now" by a restore
    await app.repo.deleteUsedMailsBefore(due);
    await app.repo.setInt(MailRetention.floorKey, due.millisecondsSinceEpoch);
    return _floor = due;
  }

  /// Saved (not pending) entries that a mail in [from, to] could describe. A split
  /// payment is one debit (expense + shares). A bulk split (always inside one month) is
  /// one transaction covering its days, so whole months are loaded to get its full total.
  Future<List<KnownEntry>> _knownEntries(DateTime from, DateTime to) async {
    final monthStart = DateTime(from.year, from.month - (from.day == 1 ? 1 : 0), 1);
    final monthEnd = DateTime(to.year, to.month + 1, 0);
    final entries = await app.repo.entriesBetween(dayKey(monthStart), dayKey(monthEnd));
    final lo = dayKey(from) - 1, hi = dayKey(to);
    final groups = <String, List<Entry>>{};
    for (final e in entries.where((e) => !e.pending)) {
      final key = e.splitGroup != null ? 's${e.splitGroup}' : e.batchId != null ? 'b${e.batchId}' : 'e${e.id}';
      groups.putIfAbsent(key, () => []).add(e);
    }
    final out = <KnownEntry>[];
    for (final g in groups.values) {
      if (!g.any((e) => e.day >= lo && e.day <= hi)) continue; // nothing in the window
      final main = g.firstWhere((e) => e.kind == EntryKind.expense, orElse: () => g.first);
      final dir = _directionOf(main.kind);
      final days = g.map((e) => e.day);
      out.add(KnownEntry(
        entryId: main.id!,
        direction: dir,
        totalPaise: g.where((e) => _directionOf(e.kind) == dir).fold(0, (a, e) => a + e.amountPaise),
        day: fromDayKey(days.reduce((a, b) => a < b ? a : b)),
        until: fromDayKey(days.reduce((a, b) => a > b ? a : b)),
        upiRef: main.bankRef,
      ));
    }
    return out;
  }

  static Direction _directionOf(EntryKind k) => switch (k) {
        EntryKind.income || EntryKind.repayment || EntryKind.borrowed => Direction.inward,
        EntryKind.expense || EntryKind.investment || EntryKind.lent || EntryKind.paidBack => Direction.out,
      };

  /// Unknown mails past the grace → "Unknown" expense / income entries, in one save.
  Future<void> _saveAsUnknown(List<PaymentEvidence> mails) async {
    if (mails.isEmpty) return;
    if (mails.any((m) => m.isDebit)) await app.ensureMaster(MasterType.expense, Categories.unknown);
    if (mails.any((m) => !m.isDebit)) await app.ensureMaster(MasterType.income, Categories.unknown);
    await _saveWithMails([
      for (final m in mails) _entryFrom(m, m.isDebit ? EntryKind.expense : EntryKind.income, category: Categories.unknown),
    ], mails);
  }

  /// Saves entries and marks their mails used in one transaction: a crash in between can
  /// neither save a mail twice nor lose it. A spending day is no longer a "no spend" day.
  Future<void> _saveWithMails(List<Entry> entries, List<PaymentEvidence> mails,
      {List<Person> newPeople = const [], List<int> delete = const []}) async {
    await app.repo.updateEntries(
        insert: entries, newPeople: newPeople, delete: delete, usedMails: [for (final m in mails) UsedMail(m.messageId, m.at)]);
    for (final day in {for (final e in entries) if (e.kind == EntryKind.expense) e.day}) {
      await app.repo.setNoSpend(day, false);
    }
  }

  static Entry _entryFrom(PaymentEvidence ev, EntryKind kind, {String? category, int? personId}) => Entry(
        kind: kind,
        amountPaise: ev.amountPaise,
        day: dayKey(ev.at),
        category: category,
        personId: personId,
        note: 'From ${ev.senderLabel} mail',
        upiRef: ev.upiRef,
        payee: ev.payee,
        vpa: ev.vpa != null && !ev.vpa!.contains('*') ? ev.vpa : null, // a masked ID is no use later
      );

  /// Reloads [_recent] (pending payments, Unknown entries) from the repository. A call
  /// while one runs makes it run once more, and waits for that, so nothing goes stale.
  Future<void> _refresh() {
    final running = _loading;
    if (running != null) {
      _again = true;
      return running;
    }
    return _loading = _load().whenComplete(() => _loading = null);
  }

  Future<void> _load() async {
    do {
      _again = false;
      final now = app.clock();
      _recent = await app.repo.entriesBetween(dayKey(MailRetention.floorFor(now)), dayKey(now) + 1);
    } while (_again);
    unknownEntries = _recent
        .where((e) => e.category == Categories.unknown && (e.kind == EntryKind.expense || e.kind == EntryKind.income))
        .toList()
      ..sort((a, b) => b.day != a.day ? b.day.compareTo(a.day) : (b.id ?? 0).compareTo(a.id ?? 0));
    notifyListeners();
  }

  // ---- To confirm ----

  /// "It was paid" on one result.
  Future<bool> confirmPaid(ReconcileResult r) => _run(() async {
        final e = _pending(r.payment.entryId);
        final ev = r.evidence;
        if (e == null) return;
        if (ev == null) {
          await app.markPaid(_paymentOf(e));
        } else {
          await _markPaid(e.id!, ev);
          await app.load();
        }
        await _refresh();
      });

  /// "It failed": removes the payment and its split shares. Only on the user's tap.
  Future<bool> markFailed(ReconcileResult r) => _run(() async {
        final e = _pending(r.payment.entryId);
        final ev = r.evidence;
        final ids = [if (e != null) for (final x in _paymentOf(e)) x.id!];
        if (ev != null && ev.status == EvidenceStatus.success) {
          // The bank says money left: a real debit, just not this payment. Saved now as
          // Unknown (the next sync may not read that day again), with the delete.
          await app.ensureMaster(MasterType.expense, Categories.unknown);
          await _saveWithMails([_entryFrom(ev, EntryKind.expense, category: Categories.unknown)], [ev], delete: ids);
        } else {
          await app.repo.updateEntries(delete: ids, usedMails: [if (ev != null) UsedMail(ev.messageId, ev.at)]);
        }
        await app.load();
        await _refresh();
      });

  // ---- Unknown ----

  /// Tags a "New" mail (inside the grace) straight away.
  Future<bool> tagNew(PaymentEvidence ev, UnknownTag t) => _run(() async {
        _checkDirection(ev.isDebit, t);
        final (entry, people) = _tagged(_entryFrom(ev, ev.isDebit ? EntryKind.expense : EntryKind.income), t);
        await _saveWithMails([entry], [ev], newPeople: people);
        await app.load();
        newMails = newMails.where((x) => x.messageId != ev.messageId).toList();
      });

  /// "Ignore" on a "New" mail: never shown or saved.
  Future<bool> ignoreNew(PaymentEvidence ev) => _run(() async {
        await _use(ev);
        newMails = newMails.where((x) => x.messageId != ev.messageId).toList();
      });

  /// Re-tags an "Unknown" entry: a category / income source, or a repayment from a person.
  Future<bool> retag(Entry e, UnknownTag t) => _run(() async {
        _checkDirection(e.kind == EntryKind.expense, t);
        final (entry, people) = _tagged(e, t);
        if (entry.kind == e.kind) {
          await app.repo.updateEntries(update: [entry]);
        } else {
          // income → repayment: one transaction replaces the entry (and adds the person).
          await app.repo.updateEntries(delete: [e.id!], insert: [entry], newPeople: people);
        }
        await app.load();
        await _refresh();
      });

  /// "Delete" on an "Unknown" entry (self transfer, logged twice…). Its mail stays used.
  Future<bool> deleteUnknown(Entry e) => _run(() async {
        await app.removeEntries([e]);
        await _refresh();
      });

  static void _checkDirection(bool isDebit, UnknownTag t) {
    if (isDebit && t is! AsExpense) throw ArgumentError('Money went out; tag it as an expense');
    if (!isDebit && t is AsExpense) throw ArgumentError('Money came in; tag it as income or repayment');
  }

  /// [e] with the user's tag applied; plus a new person for a repayment from someone new.
  static (Entry, List<Person>) _tagged(Entry e, UnknownTag t) {
    Entry as(EntryKind kind, {String? category, int? personId}) => Entry(
          id: kind == e.kind ? e.id : null,
          kind: kind,
          amountPaise: e.amountPaise,
          day: e.day,
          category: category,
          personId: personId,
          note: e.note,
          upiRef: e.upiRef,
          payee: e.payee,
          vpa: e.vpa,
        );
    return switch (t) {
      AsExpense(:final category) => (as(EntryKind.expense, category: category), const []),
      AsIncome(:final source) => (as(EntryKind.income, category: source), const []),
      AsRepayment(:final personId, :final name) =>
        (as(EntryKind.repayment, personId: personId ?? -1), personId == null ? [Person(name: name.trim())] : const []),
    };
  }

  Future<void> _markPaid(int entryId, PaymentEvidence ev) async {
    final e = _pending(entryId);
    if (e == null) return;
    // Paid + mail used in one transaction (a crash can't use the mail up and leave the
    // payment pending).
    await app.repo.updateEntries(
      update: [for (final x in _paymentOf(e)) x.copyWith(pending: false, upiRef: ev.upiRef)],
      usedMails: [UsedMail(ev.messageId, ev.at)],
    );
  }

  Future<void> _use(PaymentEvidence ev) => app.repo.addUsedMails([UsedMail(ev.messageId, ev.at)]);

  Entry? _pending(int id) => _pendingEntries.where((e) => e.id == id).firstOrNull;

  /// Runs one action. False when it did not run or failed ([error] says why), so the
  /// view never shows "Saved" for a tap that landed while a sync was running.
  Future<bool> _run(Future<void> Function() job) async {
    if (busy) {
      error = 'Still syncing. Try again in a moment.';
      notifyListeners();
      return false;
    }
    busy = true;
    error = null;
    notifyListeners();
    try {
      await job();
      return true;
    } on GmailNotConnected {
      error = 'Gmail access has expired. Connect again.';
    } on ArgumentError catch (e) {
      error = '${e.message}';
    } catch (e) {
      error = _friendly(e);
      debugPrint('Reconcile failed: ${e.runtimeType}'); // never the message: it can quote mail text
    } finally {
      busy = false;
      notifyListeners();
    }
    return false;
  }

  static String _friendly(Object e) {
    final s = '$e';
    if (s.contains('canceled') || s.contains('cancelled')) return 'Sign-in was cancelled.';
    if (s.contains('SocketException') || s.contains('Failed host lookup')) return 'No internet. Try again when online.';
    if (s.contains('clientConfigurationError')) return 'Google sign-in is not set up correctly for this build.';
    return 'Could not sync Gmail. Try again.';
  }
}
