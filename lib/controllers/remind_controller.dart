import 'package:flutter/foundation.dart';

import '../data/whatsapp_launcher.dart';
import '../models/dues.dart';
import '../models/entry.dart';
import '../models/ledger.dart';
import 'app_controller.dart';

enum RemindStage { select, sending, done }

/// "Remind on WhatsApp": pick people who owe you, then open WhatsApp for each in
/// turn with their statement typed in. One tap per person ("Send to next").
class RemindController extends ChangeNotifier {
  final AppController app;
  final WhatsAppLauncher whatsapp;

  RemindController(this.app, this.whatsapp, {Iterable<int> preselect = const []}) {
    selected.addAll(preselect.where((id) => _number(id) != null && app.owesYouNow(id) > 0));
  }

  RemindStage stage = RemindStage.select;
  final Set<int> selected = {};
  List<int> queue = const [];
  int index = 0;
  final Set<int> opened = {};
  bool busy = false;

  /// Everyone who owes you, largest first.
  List<PersonBalance> get candidates => app.owingYou;

  String? _number(int id) => whatsappNumber(app.personById(id)?.phone);
  bool hasNumber(Person p) => p.id != null && _number(p.id!) != null;

  String messageFor(int id) => reminderText(app.dueStatementOf(id));

  /// Selected people that can be messaged (with a WhatsApp number), in list order.
  List<int> get ready => [for (final b in candidates) if (selected.contains(b.person.id) && hasNumber(b.person)) b.person.id!];
  bool get allSelected {
    final can = candidates.where((b) => hasNumber(b.person));
    return can.isNotEmpty && can.every((b) => selected.contains(b.person.id));
  }

  void toggle(int id) {
    if (_number(id) == null) return;
    selected.contains(id) ? selected.remove(id) : selected.add(id);
    notifyListeners();
  }

  void toggleAll() {
    if (allSelected) {
      selected.clear();
    } else {
      selected.addAll([for (final b in candidates) if (hasNumber(b.person)) b.person.id!]);
    }
    notifyListeners();
  }

  int? get current => stage == RemindStage.sending && index < queue.length ? queue[index] : null;
  int? get nextId {
    for (var i = index + 1; i < queue.length; i++) {
      if (app.owesYouNow(queue[i]) > 0) return queue[i];
    }
    return null;
  }
  bool get currentOpened => current != null && opened.contains(current);

  /// Starts sending to [ready] and opens WhatsApp for the first person.
  /// Returns an error message to show, or null.
  Future<String?> start() async {
    final q = ready;
    if (q.isEmpty) return 'Pick at least one person with a WhatsApp number';
    queue = q;
    index = 0;
    opened.clear();
    stage = RemindStage.sending;
    notifyListeners();
    return openCurrent();
  }

  /// Opens WhatsApp for the current person (also "Open again").
  Future<String?> openCurrent() async {
    final id = current;
    if (id == null || busy) return null;
    if (app.owesYouNow(id) <= 0) return '${app.personById(id)?.name ?? 'This person'} doesn’t owe you anything now';
    final number = _number(id);
    if (number == null) return 'No WhatsApp number for ${app.personById(id)?.name ?? 'this person'}';
    busy = true;
    notifyListeners();
    try {
      final ok = await whatsapp.open(number, messageFor(id));
      if (!ok) return 'WhatsApp is not installed on this phone';
      opened.add(id);
      return null;
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  bool _disposed = false;

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  @override
  void notifyListeners() {
    if (!_disposed) super.notifyListeners();
  }

  /// Moves to the next person who still owes you and opens WhatsApp for them;
  /// finishes after the last. (Someone may have paid while you were sending.)
  Future<String?> next() async {
    if (stage != RemindStage.sending || busy) return null;
    index++;
    while (index < queue.length && app.owesYouNow(queue[index]) <= 0) {
      index++;
    }
    if (index >= queue.length) {
      stage = RemindStage.done;
      notifyListeners();
      return null;
    }
    notifyListeners();
    return openCurrent();
  }

  /// Back to choosing people (keeps the selection).
  void restart() {
    stage = RemindStage.select;
    queue = const [];
    index = 0;
    notifyListeners();
  }
}
