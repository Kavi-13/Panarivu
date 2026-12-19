import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../controllers/nav_controller.dart';
import '../../core/theme.dart';
import '../../models/insights.dart';
import 'common.dart';
import 'mindset_metric_card.dart' show WhyExpander;

/// One suggestion in full: level tag, title, body, "Why?" and its action button.
class InsightCard extends StatelessWidget {
  const InsightCard(this.insight, {super.key});
  final Insight insight;

  @override
  Widget build(BuildContext context) {
    final i = insight;
    return AppCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Align(alignment: Alignment.centerLeft, child: i.level.tag),
        const SizedBox(height: AppSpace.sm),
        Text(i.title, style: AppText.cardTitle),
        const SizedBox(height: AppSpace.xs),
        Text(i.body, style: AppText.body),
        if (i.why.isNotEmpty || i.actionLabel.isNotEmpty) ...[
          const SizedBox(height: AppSpace.md),
          WhyExpander(
            i.why,
            action: i.actionLabel.isEmpty
                ? null
                : OutlinedButton(
                    style: OutlinedButton.styleFrom(minimumSize: const Size(44, 44)),
                    onPressed: () {
                      Navigator.of(context).maybePop();
                      context.read<NavController>().handle(i.action);
                    },
                    child: Text(i.actionLabel),
                  ),
          ),
        ],
      ]),
    );
  }
}
