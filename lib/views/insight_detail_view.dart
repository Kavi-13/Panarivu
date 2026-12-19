import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../controllers/app_controller.dart';
import '../controllers/view_models.dart';
import '../core/theme.dart';
import '../models/insights.dart';
import 'widgets/common.dart';
import 'widgets/insight_card.dart';
import 'widgets/mindset_score_card.dart';

Future<void> openInsightDetail(BuildContext context) =>
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => const InsightDetailView()));

/// "This month in detail": the ranked suggestions as full cards, then the score (spec M7).
class InsightDetailView extends StatelessWidget {
  const InsightDetailView({super.key});

  static String countLabel(InsightLevel l, int n) => switch (l) {
    InsightLevel.risk => n == 1 ? '1 risk' : '$n risks',
    InsightLevel.watch => '$n to watch',
    InsightLevel.tip => n == 1 ? '1 tip' : '$n tips',
    InsightLevel.win => n == 1 ? '1 win' : '$n wins',
  };

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppController>();
    return Scaffold(
      appBar: AppBar(title: const Text('This month in detail')),
      body: ScreenList(children: [
        if (app.insights.isEmpty)
          const EmptyNote('Add a few days of entries to see what to act on.')
        else ...[
          AppCard(
            highlight: true,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              CardTitle('${app.insights.length} things for ${app.monthName}'),
              const SizedBox(height: AppSpace.sm),
              Text(app.monthInOneLine, style: AppText.body),
              const SizedBox(height: AppSpace.md),
              Wrap(spacing: AppSpace.sm, runSpacing: AppSpace.sm, children: [
                for (final e in app.insightCounts.entries) Tag(countLabel(e.key, e.value), color: e.key.color),
              ]),
            ]),
          ),
          for (final i in app.insights) InsightCard(i),
        ],
        MindsetScoreCard(score: app.mindset.score, compact: true),
      ]),
    );
  }
}
