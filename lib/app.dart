import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'controllers/app_controller.dart';
import 'controllers/lock_controller.dart';
import 'controllers/nav_controller.dart';
import 'controllers/reconcile_controller.dart';
import 'controllers/reminder_controller.dart';
import 'controllers/spend_alert_controller.dart';
import 'core/theme.dart';
import 'views/budgets_view.dart';
import 'views/home_view.dart';
import 'views/insights_view.dart';
import 'views/invest_view.dart';
import 'views/lock_screen.dart';
import 'views/people_view.dart';
import 'views/quick_entry_view.dart';

/// Follows the phone's light/dark setting with the TechInsight AI palettes.
class BudgetApp extends StatefulWidget {
  const BudgetApp({super.key});

  @override
  State<BudgetApp> createState() => _BudgetAppState();
}

class _BudgetAppState extends State<BudgetApp> with WidgetsBindingObserver {
  Brightness get _brightness => WidgetsBinding.instance.platformDispatcher.platformBrightness;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangePlatformBrightness() => setState(() {});

  /// Back from the background: the date may have changed, so reminders replan,
  /// and the app lock decides whether to cover the app.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final lock = context.read<LockController?>();
    switch (state) {
      case AppLifecycleState.resumed:
        lock?.onResume();
        context.read<ReminderController?>()?.onResume();
        context.read<SpendAlertController?>()?.onResume();
        context.read<ReconcileController?>()?.onResume(); // back from the UPI app: check bank mail
      case AppLifecycleState.hidden || AppLifecycleState.paused:
        lock?.onBackground();
      case _:
    }
  }

  @override
  Widget build(BuildContext context) {
    final pref = context.select<AppController, ThemePref>((a) => a.themePref);
    final b = switch (pref) {
      ThemePref.light => Brightness.light,
      ThemePref.dark => Brightness.dark,
      ThemePref.system => _brightness,
    };
    return MaterialApp(
      title: 'Panarivu',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(b), // also points AppColors at this palette
      // Keyed so every screen rebuilds with the new palette (controllers live above, no data lost).
      home: KeyedSubtree(key: ValueKey(b), child: const AppShell()),
      builder: (context, child) => _LockGate(child: child!),
    );
  }
}

/// Covers every screen (dialogs and pushed pages too) with the [LockScreen] while
/// the app is locked. The app underneath keeps its state but is not painted,
/// focused or read out.
class _LockGate extends StatelessWidget {
  final Widget child;
  const _LockGate({required this.child});

  @override
  Widget build(BuildContext context) {
    final locked = context.select<LockController?, bool>((l) => l?.locked ?? false);
    return Stack(children: [
      Offstage(offstage: locked, child: ExcludeFocus(excluding: locked, child: child)),
      if (locked) const Positioned.fill(child: LockScreen()),
    ]);
  }
}

/// Bottom-nav shell: Home · Insights · Budgets · Invest · People.
/// Also opens quick entry for the day a tapped reminder asks for.
class AppShell extends StatefulWidget {
  const AppShell({super.key});

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  static const _pages = <AppTab, Widget>{
    AppTab.home: HomeView(),
    AppTab.insights: InsightsView(),
    AppTab.budgets: BudgetsView(),
    AppTab.invest: InvestView(),
    AppTab.people: PeopleView(),
  };

  StreamSubscription<DateTime>? _openSub;
  DateTime? _pendingDay; // tapped before the data finished loading

  @override
  void initState() {
    super.initState();
    _openSub = context.read<ReminderController?>()?.openDay.listen(_openDay);
  }

  @override
  void dispose() {
    _openSub?.cancel();
    super.dispose();
  }

  void _openDay(DateTime day) {
    if (!mounted) return;
    if (!context.read<AppController>().hasData) {
      setState(() => _pendingDay = day);
      return;
    }
    Navigator.of(context).popUntil((r) => r.isFirst); // close Settings / sheets first
    context.read<NavController>().go(AppTab.home);
    showQuickEntry(context, day);
  }

  @override
  Widget build(BuildContext context) {
    final nav = context.watch<NavController>();
    final ready = context.select<AppController, bool>((a) => a.hasData);
    final pending = _pendingDay;
    if (ready && pending != null) {
      _pendingDay = null;
      WidgetsBinding.instance.addPostFrameCallback((_) => _openDay(pending));
    }
    return Scaffold(
      body: !ready
          ? const Center(child: CircularProgressIndicator())
          : IndexedStack(index: nav.tab.index, children: [for (final t in AppTab.values) _pages[t]!]),
      bottomNavigationBar: NavigationBar(
        selectedIndex: nav.tab.index,
        onDestinationSelected: (i) => nav.go(AppTab.values[i]),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.home_outlined), selectedIcon: Icon(Icons.home), label: 'Home'),
          NavigationDestination(icon: Icon(Icons.insights_outlined), selectedIcon: Icon(Icons.insights), label: 'Insights'),
          NavigationDestination(icon: Icon(Icons.pie_chart_outline), selectedIcon: Icon(Icons.pie_chart), label: 'Budgets'),
          NavigationDestination(icon: Icon(Icons.trending_up), label: 'Invest'),
          NavigationDestination(icon: Icon(Icons.people_outline), selectedIcon: Icon(Icons.people), label: 'People'),
        ],
      ),
    );
  }
}
