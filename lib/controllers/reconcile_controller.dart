import 'package:flutter/foundation.dart' show ChangeNotifier, debugPrint;

import '../core/format.dart' show dayKey, fromDayKey;
import '../data/gmail_source.dart';
import '../models/entry.dart';
import '../models/reconcile/mail_link.dart';
import '../models/reconcile/payment_email.dart';
import '../models/reconcile/reconciler.dart';
import 'app_controller.dart';

/// What the user picked for an unknown mail.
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

/// The Reconcile screen (docs/design/reconcile-notes.md): bank mails in Gmail confirm
/// pending UPI payments, and mails with no entry in Panarivu are listed to be tagged.
///
/// Storage: only used-mail ids + the mail's date (3-month rule) and learned senders.
/// No mail text is ever stored; the Unknown list is rebuilt from Gmail on every check.
class ReconcileController extends ChangeNotifier {
  ReconcileController(this.app, this.source, {this.parser = const PaymentEmailParser(), this.reconciler = const Reconciler()}) {
    app.addListener(notifyListeners); // pending payments change elsewhere (Home, expense sheet)
  }

  final AppController app;
  final PaymentEmailSource source;
  final PaymentEmailParser parser;
  final Reconciler reconciler;

  /// A pending payment is matched against mail up to this old.
  static const maxLookBack = Duration(days: 30);

  /// Unknown mails are looked for in this recent window (rebuilt every check).
  static const unknownLookBack = Duration(days: 7);

  /// Coming back to the app checks again, but not more often than this.
  static const resumeGap = Duration(minutes: 2);

  bool busy = false;
  String? error;
  DateTime? lastScan;
  List<String> _learned = const [];
  Map<int, ReconcileResult> _results = const {};
  List<PaymentEvidence> unknown = const [];

  /// Payments confirmed automatically in this session (shown as "done").
  List<ReconcileResult> autoConfirmed = const [];

  /// Parsed mails of this session, by id, so a re-check doesn't download them again.
  /// Memory only: never written to storage.
  final _cache = <String, PaymentEvidence?>{};

  bool get available => source.available;
  bool get connected => source.account != null;
  String? get account => source.account;

  /// Built-in senders plus the ones learned from this user's mail.
  List<String> get senders => {...AlertSenders.builtIn, ..._learned}.toList();

  /// Every payment still pending, newest first, with the last check's finding for it
  /// (or "no evidence" for one saved since). Confirmed or removed ones drop out.
  List<ReconcileResult> get toConfirm =>
      [for (final p in pendingNow()) _results[p.entryId] ?? ReconcileResult(p, Verdict.noEvidence)];

  @override
  void dispose() {
    app.removeListener(notifyListeners);
    super.dispose();
  }

  Future<void> init() async {
    try {
      _learned = await app.repo.mailSenders();
      await source.restore();
    } catch (e) {
      debugPrint('Reconcile init failed: ${e.runtimeType}');
    }
    notifyListeners();
  }

  Future<bool> connect() => _run(() async {
        await source.connect();
        await _scan();
      });

  Future<bool> disconnect() => _run(() async {
        await source.disconnect();
        autoConfirmed = const [];
        _results = const {};
        unknown = const [];
        _cache.clear();
      });

  Future<bool> scan() => _run(_scan);

  /// Back in the app (e.g. after paying in the UPI app): check again when connected
  /// and something is pending. Not more often than [resumeGap].
  Future<void> onResume() async {
    if (app.pendingPayments.isNotEmpty) await checkIfStale();
  }

  /// Opening the Reconcile screen: check unless a check just ran.
  Future<void> checkIfStale() async {
    final last = lastScan;
    if (!connected || busy || (last != null && app.clock().difference(last) < resumeGap)) return;
    await scan();
  }

  List<PendingPayment> pendingNow() => [
        for (final e in app.pendingPayments)
          PendingPayment(
            entryId: e.id!,
            totalPaise: app.originalTotalOf(e),
            day: fromDayKey(e.day),
            paidAt: e.paidAt,
            payee: e.payee,
            vpa: e.vpa,
            upiRef: e.bankRef,
          ),
      ];

  Future<void> _scan() async {
    final now = app.clock();
    final floor = await _applyRetention(now);
    final pending = pendingNow();
    var earliest = now.subtract(maxLookBack);
    if (earliest.isBefore(floor)) earliest = floor; // never search before the floor

    // Narrow windows: each pending payment's own −2/+30 minutes (a day-only one: its
    // day), plus the recent days for Unknown. Merged, clipped to [earliest, now]. One wide
    // window would hit Gmail's result cap and silently drop older mails.
    final windows = searchWindows(pending, now, earliest);
    final known = senders.toSet();
    final ids = <String>{};
    for (final (from, to) in windows) {
      ids.addAll(await source.listIds(from, to, senders));
    }
    final used = await app.repo.usedMailIds(ids);
    final evidence = <PaymentEvidence>[];
    for (final id in ids.where((id) => !used.contains(id))) {
      final ev = _cache.containsKey(id) ? _cache[id] : (_cache[id] = parser.parse(await source.get(id)));
      if (ev != null && isTrustedEvidence(ev, known)) evidence.add(ev);
    }

    final outcome = reconciler.match(pending, evidence, known: await _knownEntries(windows.first.$1, now));
    final auto = outcome.pending.where((r) => r.verdict == Verdict.autoPaid).toList();
    for (final r in auto) {
      await _markPaid(r.payment.entryId, r.evidence!);
    }
    autoConfirmed = [...auto, ...autoConfirmed];
    _results = {for (final r in outcome.pending) if (r.verdict != Verdict.autoPaid) r.payment.entryId: r};
    final recent = now.subtract(unknownLookBack);
    unknown = outcome.unknown.where((ev) => !ev.at.isBefore(recent)).toList();
    lastScan = now;
  }

  /// Gmail search windows for one check, oldest first, merged where they overlap.
  static List<(DateTime, DateTime)> searchWindows(List<PendingPayment> pending, DateTime now, DateTime earliest) {
    DateTime clip(DateTime t) => t.isBefore(earliest) ? earliest : (t.isAfter(now) ? now : t);
    final raw = <(DateTime, DateTime)>[
      (now.subtract(unknownLookBack), now),
      for (final p in pending)
        p.paidAt != null
            ? (p.paidAt!.subtract(Reconciler.before), p.paidAt!.add(Reconciler.after))
            : (p.day, DateTime(p.day.year, p.day.month, p.day.day + 1)),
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
    return merged.isEmpty ? [(clip(now.subtract(unknownLookBack)), now)] : merged;
  }

  /// The 3-month rule: delete ids of mails before the floor and move the floor up.
  /// Returns the floor; Gmail is never searched before it.
  Future<DateTime> _applyRetention(DateTime now) async {
    final due = MailRetention.floorFor(now);
    final stored = DateTime.fromMillisecondsSinceEpoch(await app.repo.getInt(MailRetention.floorKey));
    if (!stored.isBefore(due)) return stored; // e.g. moved to "now" by a restore
    await app.repo.deleteUsedMailsBefore(due);
    await app.repo.setInt(MailRetention.floorKey, due.millisecondsSinceEpoch);
    return due;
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

  /// "It was paid" on one result.
  Future<bool> confirmPaid(ReconcileResult r) => _run(() async {
        final e = _pending(r.payment.entryId);
        final ev = r.evidence;
        if (e == null) return;
        if (ev == null) {
          await app.markPaid(app.paymentOf(e));
        } else {
          await _markPaid(e.id!, ev);
        }
      });

  /// "It failed": removes the payment and its split shares. Only on the user's tap.
  Future<bool> markFailed(ReconcileResult r) => _run(() async {
        final e = _pending(r.payment.entryId);
        if (e != null) await app.removeEntries(app.paymentOf(e));
        // Only a mail that says "failed" is used up. A success mail stays free: it is a
        // real debit, so it shows on the Unknown tab next time.
        final ev = r.evidence;
        if (ev != null && ev.status == EvidenceStatus.failed) await _use(ev);
      });

  /// Saves an unknown mail as a new entry, tagged by the user.
  Future<bool> tag(PaymentEvidence ev, UnknownTag t) => _run(() async {
        Entry entry(EntryKind kind, {String? category, int? personId}) => Entry(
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
        switch (t) {
          case AsExpense(:final category):
            if (!ev.isDebit) throw ArgumentError('Money came in; tag it as income or repayment');
            await app.saveEntries([entry(EntryKind.expense, category: category)], const []);
          case AsIncome(:final source):
            if (ev.isDebit) throw ArgumentError('Money went out; tag it as an expense');
            await app.saveEntries([entry(EntryKind.income, category: source)], const []);
          case AsRepayment(:final personId, :final name):
            if (ev.isDebit) throw ArgumentError('Money went out; tag it as an expense');
            final isNew = personId == null;
            await app.saveEntries([entry(EntryKind.repayment, personId: personId ?? -1)], isNew ? [Person(name: name.trim())] : const []);
        }
        await _use(ev);
        unknown = unknown.where((x) => x.messageId != ev.messageId).toList();
      });

  /// "Ignore": not a payment to track (self transfer, already logged another way…).
  Future<bool> ignore(PaymentEvidence ev) => _run(() async {
        await app.repo.addUsedMails([UsedMail(ev.messageId, ev.at)]);
        unknown = unknown.where((x) => x.messageId != ev.messageId).toList();
      });

  Future<void> _markPaid(int entryId, PaymentEvidence ev) async {
    final e = _pending(entryId);
    if (e == null) return;
    await _use(ev);
    await app.markPaid(app.paymentOf(e), bankRef: ev.upiRef);
  }

  /// Marks the mail used (never again) and learns its sender for next time.
  Future<void> _use(PaymentEvidence ev) async {
    await app.repo.addUsedMails([UsedMail(ev.messageId, ev.at)]);
    if (ev.sender.contains('@') && !senders.contains(ev.sender)) {
      await app.repo.setMailSender(ev.sender, true);
      _learned = [..._learned, ev.sender];
    }
  }

  Entry? _pending(int id) => app.pendingPayments.where((e) => e.id == id).firstOrNull;

  /// Runs one action. False when it did not run or failed ([error] says why), so the
  /// view never shows "Saved" for a tap that landed while a check was running.
  Future<bool> _run(Future<void> Function() job) async {
    if (busy) {
      error = 'Still checking Gmail. Try again in a moment.';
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
    return 'Could not check Gmail. Try again.';
  }
}
