import 'package:material_ui/material_ui.dart';

import '../../core/theme.dart';
import '../../models/usual.dart';

/// "↑ ₹1,900 above usual" / "Usual" (spec Part 4c C1). The words carry the meaning; colour
/// only supports it. [upIsGood] for income-like numbers (more is better).
class VersusChip extends StatelessWidget {
  final Comparison c;
  final bool upIsGood;
  const VersusChip(this.c, {super.key, this.upIsGood = false});

  @override
  Widget build(BuildContext context) {
    if (c.versus == Versus.notEnough) return const SizedBox.shrink();
    final good = switch (c.versus) {
      Versus.above => upIsGood,
      Versus.below => !upIsGood,
      _ => null,
    };
    final fg = good == null ? AppColors.textSoft : (good ? AppColors.income : AppColors.warn);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: good == null ? AppColors.surfaceHigh : fg.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(AppSpace.radiusS),
      ),
      child: Text(c.label, style: AppText.tag.copyWith(color: fg, fontSize: 11)),
    );
  }
}
