import 'package:flutter/foundation.dart';

import '../models/insights.dart';

/// Bottom tabs, in order. Dashboard lives inside Insights (Overview / Mindset tabs).
enum AppTab { home, insights, budgets, invest, people }

/// Which bottom tab is open. Separate from data so tab switches don't reload anything.
class NavController extends ChangeNotifier {
  AppTab tab = AppTab.home;

  void go(AppTab t) {
    if (t == tab) return;
    tab = t;
    notifyListeners();
  }

  /// Insight buttons map to tabs here, so views don't decide navigation rules.
  void handle(InsightAction a) {
    switch (a) {
      case InsightAction.budgets:
        go(AppTab.budgets);
      case InsightAction.invest:
        go(AppTab.invest);
      case InsightAction.home:
        go(AppTab.home);
      case InsightAction.people:
        go(AppTab.people);
      case InsightAction.none:
        break;
    }
  }
}
