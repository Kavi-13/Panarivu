import 'package:material_ui/material_ui.dart';

import '../../core/theme.dart';

/// "It was paid" / "It failed" for a pending payment (expense sheet, Reconcile).
/// [failedLikely]: a bank mail says it failed, so "It failed" becomes the main button.
class PaidFailedButtons extends StatelessWidget {
  const PaidFailedButtons({super.key, required this.onPaid, required this.onFailed, this.failedLikely = false});
  final VoidCallback? onPaid;
  final VoidCallback? onFailed;
  final bool failedLikely;

  @override
  Widget build(BuildContext context) {
    const paid = Text('It was paid'), failed = Text('It failed');
    return Row(children: [
      Expanded(
        child: failedLikely ? OutlinedButton(onPressed: onPaid, child: paid) : FilledButton(onPressed: onPaid, child: paid),
      ),
      const SizedBox(width: AppSpace.sm),
      Expanded(
        child: failedLikely
            ? FilledButton(onPressed: onFailed, style: FilledButton.styleFrom(backgroundColor: AppColors.expense), child: failed)
            : OutlinedButton(onPressed: onFailed, style: OutlinedButton.styleFrom(foregroundColor: AppColors.expense), child: failed),
      ),
    ]);
  }
}
