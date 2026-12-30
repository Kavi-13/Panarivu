import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../controllers/reconcile_controller.dart';
import '../controllers/view_models.dart';
import '../core/theme.dart';
import 'bank_mail_settings_view.dart';
import 'goals_view.dart';
import 'reconcile_view.dart';
import 'settings_view.dart';

/// ☰ side menu opened from Home: screens that have no tab of their own.
class AppMenu extends StatelessWidget {
  const AppMenu({super.key});

  @override
  Widget build(BuildContext context) {
    final rc = context.watch<ReconcileController?>();
    final waiting = rc?.waitingCount ?? 0;
    void go(void Function(BuildContext) open) {
      Navigator.of(context).pop(); // close the menu first
      open(context);
    }

    return NavigationDrawer(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(28, 20, 16, 12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Panarivu', style: AppText.value.copyWith(color: AppColors.primary, fontWeight: FontWeight.w700)),
            Text('பணறிவு · money sense', style: AppText.small),
          ]),
        ),
        if (rc != null)
          _Item(
            icon: Icons.mark_email_read_outlined,
            label: 'Reconcile payments',
            badge: waiting,
            onTap: () => go(openReconcile),
          ),
        _Item(icon: Icons.flag_outlined, label: 'Goals', onTap: () => go(openGoals)),
        if (rc != null && rc.available)
          _Item(icon: Icons.sync, label: 'Bank mail sync', onTap: () => go(openBankMailSettings)),
        _Item(icon: Icons.settings_outlined, label: 'Settings', onTap: () => go(openSettings)),
      ],
    );
  }
}

class _Item extends StatelessWidget {
  const _Item({required this.icon, required this.label, required this.onTap, this.badge = 0});
  final IconData icon;
  final String label;
  final int badge;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: ListTile(
          minTileHeight: 52,
          shape: const StadiumBorder(),
          leading: Icon(icon),
          title: Text(label),
          trailing: badge > 0
              ? Badge(key: const ValueKey('menu-waiting'), label: Text('$badge'), backgroundColor: AppColors.primary)
              : null,
          onTap: onTap,
        ),
      );
}
