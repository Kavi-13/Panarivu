import 'package:flutter/foundation.dart';

import '../core/format.dart';
import '../models/categories.dart';
import '../models/goals.dart';
import 'app_controller.dart';

/// One target row while editing: an investment type and the amount typed for it.
class TargetDraft {
  String? category;
  String amountText;
  TargetDraft({this.category, this.amountText = ''});
  bool get isBlank => category == null && amountText.trim().isEmpty;
}

/// State of the New / Edit goal screen. The view shows it and calls its methods.
class GoalEditController extends ChangeNotifier {
  final AppController app;
  final Goal? existing;

  String name;
  DateTime start, target;
  bool onHome;
  final List<TargetDraft> targets;

  /// Why the last save was refused (shown under the form); null when fine.
  String? error;
  bool saving = false;

  GoalEditController(this.app, {this.existing})
      : name = existing?.name ?? '',
        start = existing == null ? app.today : fromDayKey(existing.startDay),
        target = existing == null
            ? DateTime(app.today.year + 1, app.today.month, app.today.day)
            : fromDayKey(existing.targetDay),
        onHome = existing?.onHome ?? true,
        targets = existing == null
            ? [TargetDraft()]
            : [
                for (final t in existing.targets)
                  TargetDraft(category: t.category, amountText: app.unitOf(t.category).inputText(t.amount)),
              ];

  bool get isNew => existing == null;

  /// Investment types to pick from (active ones).
  List<String> get categoryNames => app.activeMasterNames(MasterType.investment);

  MeasureUnit unitOf(TargetDraft t) => t.category == null ? MeasureUnit.rupees : app.unitOf(t.category!);

  void setName(String v) => name = v;

  void setStart(DateTime d) {
    start = dateOnly(d);
    notifyListeners();
  }

  void setTarget(DateTime d) {
    target = dateOnly(d);
    notifyListeners();
  }

  void setOnHome(bool v) {
    onHome = v;
    notifyListeners();
  }

  void addTarget() {
    targets.add(TargetDraft());
    notifyListeners();
  }

  void removeTarget(int i) {
    targets.removeAt(i);
    if (targets.isEmpty) targets.add(TargetDraft());
    notifyListeners();
  }

  void setCategory(int i, String category) {
    targets[i].category = category;
    notifyListeners();
  }

  void setAmount(int i, String text) => targets[i].amountText = text;

  /// The goal as typed, or null with [error] set.
  Goal? _build() {
    final rows = [for (final t in targets) if (!t.isBlank) t];
    if (rows.any((t) => t.category == null)) {
      error = 'Pick an investment type for each target';
      return null;
    }
    final g = Goal(
      id: existing?.id,
      name: name,
      startDay: dayKey(start),
      targetDay: dayKey(target),
      onHome: onHome,
      targets: [for (final t in rows) GoalTarget(category: t.category!, amount: unitOf(t).parse(t.amountText) ?? 0)],
    );
    error = Goals.check(g.copyWith(name: name.trim()));
    return error == null ? g : null;
  }

  /// Saves; false (with [error]) when something needs fixing.
  Future<bool> save() async {
    final g = _build();
    if (g == null) {
      notifyListeners();
      return false;
    }
    saving = true;
    notifyListeners();
    try {
      error = await app.saveGoal(g);
    } finally {
      saving = false;
    }
    notifyListeners();
    return error == null;
  }

  Future<void> delete() async {
    final id = existing?.id;
    if (id != null) await app.deleteGoal(id);
  }
}
