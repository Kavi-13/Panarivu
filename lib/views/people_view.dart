import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../controllers/app_controller.dart';
import '../controllers/view_models.dart';
import '../core/format.dart';
import '../core/theme.dart';
import '../models/ledger.dart';
import 'person_view.dart';
import 'remind_view.dart';
import 'widgets/common.dart';

enum _Filter { all, owesYou, youOwe }

/// People tab: who owes you and whom you owe, WhatsApp reminders, add a person.
class PeopleView extends StatefulWidget {
  const PeopleView({super.key});
  @override
  State<PeopleView> createState() => _PeopleViewState();
}

class _PeopleViewState extends State<PeopleView> {
  _Filter _filter = _Filter.all;

  bool _keep(PersonBalance b) => switch (_filter) {
        _Filter.all => true,
        _Filter.owesYou => b.owesYou > 0,
        _Filter.youOwe => b.youOwe > 0,
      };

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppController>();
    final ledger = app.ledger;
    final people = app.peopleBalances.where(_keep).toList();
    final owing = app.owingYou;
    final oldest = app.oldestOwing;
    return Scaffold(
      appBar: AppBar(title: const Text('People')),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'add-person',
        onPressed: () => showPersonEditor(context),
        icon: const Icon(Icons.person_add_alt),
        label: const Text('Add person'),
      ),
      body: ScreenList(
        onRefresh: app.load,
        children: [
          PairRow(
            StatTile(label: 'Others owe you', value: inr(ledger.totalOwedToYou), valueColor: AppColors.receivable),
            StatTile(label: 'You owe', value: inr(ledger.totalYouOwe), valueColor: AppColors.warn),
          ),
          if (owing.isNotEmpty)
            AppCard(
              highlight: true,
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text('${owing.length == 1 ? '1 person owes' : '${owing.length} people owe'} you ${inr(ledger.totalOwedToYou)}',
                    style: AppText.cardTitle),
                if (oldest != null && (app.daysOwing(oldest) ?? 0) > 0)
                  Text('Oldest: ${oldest.person.name}, ${_days(app.daysOwing(oldest)!)}', style: AppText.small),
                const SizedBox(height: AppSpace.md),
                FilledButton.icon(
                  onPressed: () => openRemind(context),
                  icon: const Icon(Icons.send_outlined),
                  label: const Text('Remind on WhatsApp'),
                ),
              ]),
            ),
          Wrap(spacing: AppSpace.sm, children: [
            for (final (f, label) in const [(_Filter.all, 'All'), (_Filter.owesYou, 'Owe you'), (_Filter.youOwe, 'You owe')])
              ChoiceChip(label: Text(label), selected: _filter == f, onSelected: (_) => setState(() => _filter = f)),
          ]),
          if (app.people.isEmpty)
            const EmptyNote('Nobody yet. Add a person, or pick one from contacts when you lend, borrow or split.')
          else if (people.isEmpty)
            const EmptyNote('Nobody here.')
          else
            for (final b in people) PersonCard(b),
          const SizedBox(height: 72), // room for the button
        ],
      ),
    );
  }
}

String _days(int d) => d == 1 ? '1 day' : '$d days';

/// One person with their balance; tap to open.
class PersonCard extends StatelessWidget {
  final PersonBalance b;
  const PersonCard(this.b, {super.key});

  @override
  Widget build(BuildContext context) {
    final app = context.read<AppController>();
    final lines = <(String, Color)>[
      if (b.owesYou > 0) ('Owes you ${inr(b.owesYou)}', AppColors.receivable),
      if (b.youOwe > 0) ('You owe ${inr(b.youOwe)}', AppColors.warn),
      if (b.owesYou <= 0 && b.youOwe <= 0) ('Settled', AppColors.muted),
    ];
    final days = app.daysOwing(b);
    final sub = [
      if (b.openSinceDay != null) 'since ${dayShort.format(fromDayKey(b.openSinceDay!))}${days != null && days > 0 ? ' · ${_days(days)}' : ''}',
      if ((b.person.phone ?? '').isEmpty) 'no number',
    ].join(' · ');
    return AppCard(
      onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => PersonView(b.person.id!))),
      padding: const EdgeInsets.symmetric(horizontal: AppSpace.lg, vertical: AppSpace.md),
      child: Row(children: [
        Avatar(b.person.initials, size: 40),
        const SizedBox(width: AppSpace.md),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(b.person.name, style: AppText.cardTitle, overflow: TextOverflow.ellipsis),
            if (sub.isNotEmpty) Text(sub, style: AppText.label),
          ]),
        ),
        Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
          for (final (text, color) in lines) Text(text, style: AppText.num.copyWith(fontWeight: FontWeight.w600, color: color)),
        ]),
      ]),
    );
  }
}
