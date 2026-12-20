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
      debugPrint('Reconcile init failed: $e');
    }
    notifyListeners();
  }

  Future<void> connect() => _run(() async {
        await source.connect();
        await _scan();
      });

  Future<void> disconnect() => _run(() async {
        await source.disconnect();
        autoConfirmed = const [];
        _results = const {};
        unknown = const [];
        _cache.clear();
      });

  Future<void> scan() => _run(_scan);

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

    var from = now.subtract(unknownLookBack);
    for (final p in pending) {
      final t = (p.paidAt ?? p.day).subtract(Reconciler.before);
      if (t.isBefore(from)) from = t;
    }
    final limit = now.subtract(maxLookBack);
    if (from.isBefore(limit)) from = limit;
    if (from.isBefore(floor)) from = floor; // never search before the floor

    final known = senders.toSet();
    final ids = await source.listIds(from, now, senders);
    final used = await app.repo.usedMailIds(ids);
    final evidence = <PaymentEvidence>[];
    for (final id in ids.where((id) => !used.contains(id))) {
      final ev = _cache.containsKey(id) ? _cache[id] : (_cache[id] = parser.parse(await source.get(id)));
      if (ev != null && isTrustedEvidence(ev, known)) evidence.add(ev);
    }

    final outcome = reconciler.match(pending, evidence, known: await _knownEntries(from, now));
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
  /// payment is one debit (expense + shares); a bulk batch is one transaction.
  Future<List<KnownEntry>> _knownEntries(DateTime from, DateTime to) async {
    final entries = await app.repo.entriesBetween(dayKey(from) - 1, dayKey(to));
    final out = <KnownEntry>[];
    final groups = <String, List<Entry>>{};
    for (final e in entries.where((e) => !e.pending)) {
      final key = e.splitGroup != null ? 's${e.splitGroup}' : e.batchId != null ? 'b${e.batchId}' : 'e${e.id}';
      groups.putIfAbsent(key, () => []).add(e);
    }
    for (final g in groups.values) {
      final main = g.firstWhere((e) => e.kind == EntryKind.expense, orElse: () => g.first);
      final dir = _directionOf(main.kind);
      out.add(KnownEntry(
        entryId: main.id!,
        direction: dir,
        totalPaise: g.where((e) => _directionOf(e.kind) == dir).fold(0, (a, e) => a + e.amountPaise),
        day: fromDayKey(g.map((e) => e.day).reduce((a, b) => a < b ? a : b)),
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
  Future<void> confirmPaid(ReconcileResult r) => _run(() async {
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
  Future<void> markFailed(ReconcileResult r) => _run(() async {
        final e = _pending(r.payment.entryId);
        if (e != null) await app.removeEntries(app.paymentOf(e));
        final ev = r.evidence;
        if (ev != null) await _use(ev);
      });

  /// Saves an unknown mail as a new entry, tagged by the user.
  Future<void> tag(PaymentEvidence ev, UnknownTag t) => _run(() async {
        Entry entry(EntryKind kind, {String? category, int? personId}) => Entry(
              kind: kind,
              amountPaise: ev.amountPaise,
              day: dayKey(ev.at),
              category: category,
              personId: personId,
              note: 'From ${_bankName(ev.sender)} mail',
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
  Future<void> ignore(PaymentEvidence ev) => _run(() async {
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

  /// "alerts@hdfcbank.bank.in" → "hdfcbank".
  static String _bankName(String sender) {
    final domain = sender.split('@').last;
    return domain.split('.').first;
  }

  Future<void> _run(Future<void> Function() job) async {
    if (busy) return;
    busy = true;
    error = null;
    notifyListeners();
    try {
      await job();
    } on GmailNotConnected {
      error = 'Gmail access has expired. Connect again.';
    } on ArgumentError catch (e) {
      error = '${e.message}';
    } catch (e) {
      error = _friendly(e);
      debugPrint('Reconcile: $e');
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  static String _friendly(Object e) {
    final s = '$e';
    if (s.contains('canceled') || s.contains('cancelled')) return 'Sign-in was cancelled.';
    if (s.contains('SocketException') || s.contains('Failed host lookup')) return 'No internet. Try again when online.';
    if (s.contains('clientConfigurationError')) return 'Google sign-in is not set up correctly for this build.';
    return 'Could not check Gmail. Try again.';
  }
}
