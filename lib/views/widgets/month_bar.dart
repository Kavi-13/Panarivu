import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../controllers/app_controller.dart';
import '../../core/format.dart';
import '../../core/theme.dart';

/// App bar with ‹ Month Year › used by every month-based screen.
/// On a pushed screen it shows a back button and moves ‹ › to the right,
/// with [prefix] on its own small line so the month stays readable at 360dp.
class MonthAppBar extends StatelessWidget implements PreferredSizeWidget {
  final String? prefix; // e.g. "Budgets ·"
  final List<Widget> actions; // extra icon buttons after ›
  final bool menu; // ☰ before ‹ (Home): opens the Scaffold's drawer
  final bool menuDot; // a dot on ☰: something in the menu wants the user
  const MonthAppBar({super.key, this.prefix, this.actions = const [], this.menu = false, this.menuDot = false});

  @override
  Size get preferredSize => const Size.fromHeight(64);

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppController>();
    final title = monthTitle.format(app.month);
    final pushed = ModalRoute.of(context)?.impliesAppBarDismissal ?? false;
    final prev = IconButton(
      tooltip: 'Previous month',
      icon: const Icon(Icons.chevron_left),
      onPressed: () => app.changeMonth(-1),
    );
    final next = IconButton(
      tooltip: 'Next month',
      icon: const Icon(Icons.chevron_right),
      onPressed: app.canGoForward ? () => app.changeMonth(1) : null,
    );
    if (pushed) {
      final label = prefix?.replaceAll(RegExp(r'\s*·\s*$'), '');
      return AppBar(
        toolbarHeight: 64,
        leading: const BackButton(),
        centerTitle: false,
        titleSpacing: 0,
        title: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          if (label != null) Text(label, style: AppText.small),
          Text(title, overflow: TextOverflow.ellipsis),
        ]),
        actions: [prev, next, ...actions],
      );
    }
    if (menu) {
      return AppBar(
        toolbarHeight: 64,
        leadingWidth: 96,
        leading: Row(children: [
          Builder(
            builder: (ctx) => IconButton(
              tooltip: 'Menu',
              icon: menuDot
                  ? Badge(key: const ValueKey('menu-dot'), backgroundColor: AppColors.primary, child: const Icon(Icons.menu))
                  : const Icon(Icons.menu),
              onPressed: () => Scaffold.of(ctx).openDrawer(),
            ),
          ),
          prev,
        ]),
        titleSpacing: 0,
        title: Text(prefix == null ? title : '$prefix $title'),
        actions: [next, ...actions],
      );
    }
    return AppBar(
      toolbarHeight: 64,
      leading: prev,
      title: Text(prefix == null ? title : '$prefix $title'),
      actions: [next, ...actions],
    );
  }
}
