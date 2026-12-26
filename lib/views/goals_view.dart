import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../controllers/app_controller.dart';
import '../controllers/goal_edit_controller.dart';
import '../controllers/link_options.dart';
import '../core/format.dart';
import '../core/theme.dart';
import '../models/categories.dart';
import '../models/goals.dart';
import 'widgets/common.dart';
import 'widgets/goal_card.dart';
import 'widgets/link_field.dart';

void openGoals(BuildContext context) =>
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const GoalsView()));

void openGoalEditor(BuildContext context, {Goal? goal}) => Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => ChangeNotifierProvider(
        create: (c) => GoalEditController(c.read<AppController>(), existing: goal),
        child: const GoalEditView(),
      ),
    ));

/// Every savings goal with its progress and a Show on Home switch.
class GoalsView extends StatelessWidget {
  const GoalsView({super.key});

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppController>();
    final list = app.goalProgress;
    final onHome = list.where((p) => p.goal.onHome).length;
    return Scaffold(
      appBar: AppBar(toolbarHeight: 64, title: const Text('Goals')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => openGoalEditor(context),
        icon: const Icon(Icons.add),
        label: const Text('New goal'),
      ),
      body: ScreenList(
        onRefresh: app.load,
        children: [
          if (list.isEmpty)
            AppCard(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Save for something that matters', style: AppText.cardTitle),
                const SizedBox(height: AppSpace.sm),
                Text(
                    'A goal has a start date, a target date and what you need: money, grams of gold or silver, '
                    'or any investment type. Link investments to it when you add them.',
                    style: AppText.body),
              ]),
            )
          else ...[
            Text(
                '${list.length} ${list.length == 1 ? 'goal' : 'goals'} · $onHome shown on Home'
                '${onHome > Goals.homeMax ? ' (Home shows the nearest ${Goals.homeMax})' : ''}',
                style: AppText.small),
            for (final p in list)
              GoalCard(
                p,
                onTap: () => openGoalEditor(context, goal: p.goal),
                trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                  Text('Show on Home', style: AppText.body),
                  const SizedBox(width: AppSpace.xs),
                  Switch(
                    value: p.goal.onHome,
                    onChanged: (v) => app.setGoalOnHome(p.goal, v),
                  ),
                ]),
              ),
          ],
        ],
      ),
    );
  }
}

/// New or edit goal: name, dates, any number of targets, Track on Home.
class GoalEditView extends StatefulWidget {
  const GoalEditView({super.key});

  @override
  State<GoalEditView> createState() => _GoalEditViewState();
}

class _GoalEditViewState extends State<GoalEditView> {
  late final TextEditingController _name;

  @override
  void initState() {
    super.initState();
    _name = TextEditingController(text: context.read<GoalEditController>().name);
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _pickDate(GoalEditController c, {required bool start}) async {
    final initial = start ? c.start : c.target;
    final d = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
      helpText: start ? 'Start date' : 'Target date',
    );
    if (d != null) start ? c.setStart(d) : c.setTarget(d);
  }

  Future<void> _save(GoalEditController c) async {
    if (await c.save() && mounted) Navigator.of(context).pop();
  }

  Future<void> _delete(GoalEditController c) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('Delete this goal?'),
        content: const Text('Its investments stay. They are just no longer linked to a goal.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(d, true), child: const Text('Delete')),
        ],
      ),
    );
    if (ok != true) return;
    await c.delete();
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.watch<GoalEditController>();
    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 64,
        title: Text(c.isNew ? 'New goal' : 'Edit goal'),
        actions: [
          if (!c.isNew)
            IconButton(tooltip: 'Delete goal', icon: const Icon(Icons.delete_outline), onPressed: () => _delete(c)),
        ],
      ),
      body: ScreenList(children: [
        TextField(
          controller: _name,
          maxLength: Goals.maxNameLength,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(labelText: 'Goal name', hintText: "e.g. Amma & Appa's 60th wedding", counterText: ''),
          onChanged: c.setName,
        ),
        Row(children: [
          Expanded(child: _DateTile(label: 'Start date', date: c.start, onTap: () => _pickDate(c, start: true))),
          const SizedBox(width: AppSpace.md),
          Expanded(child: _DateTile(label: 'Target date', date: c.target, onTap: () => _pickDate(c, start: false))),
        ]),
        Row(children: [
          Expanded(child: Text('What do you need?', style: AppText.cardTitle)),
          Text('${c.targets.length} ${c.targets.length == 1 ? 'target' : 'targets'}', style: AppText.small),
        ]),
        for (var i = 0; i < c.targets.length; i++) _TargetEditor(key: ObjectKey(c.targets[i]), index: i),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(onPressed: c.addTarget, icon: const Icon(Icons.add, size: 20), label: const Text('Add another target')),
        ),
        Text(
            'Each investment type is counted in rupees or grams (set it on the type; Gold and Silver start as grams). '
            'Grams count what you bought, not today\'s price.',
            style: AppText.label),
        AppCard(
          padding: EdgeInsets.zero,
          child: SwitchListTile(
            value: c.onHome,
            onChanged: c.setOnHome,
            title: const Text('Track on Home'),
            subtitle: const Text("Show this goal's progress on the Home board"),
          ),
        ),
        if (c.error != null) Text(c.error!, style: AppText.body.copyWith(color: AppColors.expense)),
        FilledButton(
          onPressed: c.saving ? null : () => _save(c),
          child: Text(c.isNew ? 'Save goal' : 'Save changes'),
        ),
      ]),
    );
  }
}

class _DateTile extends StatelessWidget {
  final String label;
  final DateTime date;
  final VoidCallback onTap;
  const _DateTile({required this.label, required this.date, required this.onTap});

  @override
  Widget build(BuildContext context) => InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppSpace.fieldRadius),
        child: InputDecorator(
          decoration: InputDecoration(labelText: label, suffixIcon: const Icon(Icons.event_outlined, size: 20)),
          child: Text(dayShortYear.format(date), style: AppText.num),
        ),
      );
}

/// One target: investment type (link field) · amount in that type's unit · remove.
class _TargetEditor extends StatefulWidget {
  final int index;
  const _TargetEditor({super.key, required this.index});

  @override
  State<_TargetEditor> createState() => _TargetEditorState();
}

class _TargetEditorState extends State<_TargetEditor> {
  late final TextEditingController _amount;

  @override
  void initState() {
    super.initState();
    _amount = TextEditingController(text: context.read<GoalEditController>().targets[widget.index].amountText);
  }

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.watch<GoalEditController>();
    final t = c.targets[widget.index];
    final unit = c.unitOf(t);
    final grams = unit == MeasureUnit.grams;
    return AppCard(
      padding: const EdgeInsets.fromLTRB(AppSpace.md, AppSpace.md, AppSpace.xs, AppSpace.md),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(
          flex: 14,
          child: LinkField(
            target: LinkTargetX.of(MasterType.investment),
            value: t.category,
            label: 'Investment type',
            hint: c.categoryNames.isEmpty ? 'Create one' : 'Pick',
            onSelected: (o) => c.setCategory(widget.index, o.title),
          ),
        ),
        const SizedBox(width: AppSpace.sm),
        Expanded(
          flex: 10,
          child: TextField(
            controller: _amount,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              labelText: grams ? 'Grams' : 'Amount',
              prefixText: grams ? null : '${unit.short} ',
              suffixText: grams ? unit.short : null,
            ),
            onChanged: (v) => c.setAmount(widget.index, v),
          ),
        ),
        IconButton(
          tooltip: 'Remove target',
          icon: Icon(Icons.close, color: AppColors.muted),
          onPressed: () => c.removeTarget(widget.index),
        ),
      ]),
    );
  }
}
