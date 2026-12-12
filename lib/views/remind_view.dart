import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../controllers/app_controller.dart';
import '../controllers/remind_controller.dart';
import '../core/format.dart';
import '../core/theme.dart';
import '../data/whatsapp_launcher.dart';
import 'person_view.dart';
import 'widgets/common.dart';

/// "Remind on WhatsApp": pick people who owe you, then send one by one.
Future<void> openRemind(BuildContext context, {Iterable<int> preselect = const [], WhatsAppLauncher? whatsapp}) {
  final app = context.read<AppController>();
  return Navigator.of(context).push(MaterialPageRoute<void>(
    builder: (_) => ChangeNotifierProvider(
      create: (_) => RemindController(app, whatsapp ?? DeviceWhatsAppLauncher(), preselect: preselect),
      child: const RemindView(),
    ),
  ));
}

class RemindView extends StatelessWidget {
  const RemindView({super.key});

  static Future<void> _run(BuildContext context, Future<String?> Function() f) async {
    final err = await f();
    if (err != null && context.mounted) toast(context, err);
  }

  @override
  Widget build(BuildContext context) {
    context.watch<AppController>(); // a number added here updates the list
    final c = context.watch<RemindController>();
    return Scaffold(
      appBar: AppBar(title: const Text('Remind on WhatsApp')),
      body: switch (c.stage) {
        RemindStage.select => _Select(c),
        RemindStage.sending => _Sending(c),
        RemindStage.done => _Done(c),
      },
    );
  }
}

class _Select extends StatelessWidget {
  final RemindController c;
  const _Select(this.c);

  @override
  Widget build(BuildContext context) {
    final people = c.candidates;
    final ready = c.ready.length;
    if (people.isEmpty) return const ScreenList(children: [EmptyNote('Nobody owes you right now.')]);
    return Column(children: [
      Expanded(
        child: ScreenList(children: [
          Text('Each person gets their own message with the dates, amounts, notes and total. '
              'WhatsApp opens with it typed in — you tap send, come back, and go to the next person.',
              style: AppText.small),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(onPressed: c.toggleAll, child: Text(c.allSelected ? 'Clear all' : 'Select all')),
          ),
          for (final b in people) _PersonPick(c, b.person.id!),
        ]),
      ),
      SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: ready == 0 ? null : () => RemindView._run(context, c.start),
              icon: const Icon(Icons.send_outlined),
              label: Text(ready == 0 ? 'Pick people' : 'Send to $ready ${ready == 1 ? 'person' : 'people'}'),
            ),
          ),
        ),
      ),
    ]);
  }
}

class _PersonPick extends StatelessWidget {
  final RemindController c;
  final int id;
  const _PersonPick(this.c, this.id);

  @override
  Widget build(BuildContext context) {
    final app = context.read<AppController>();
    final p = app.personById(id)!;
    final has = c.hasNumber(p);
    final owes = app.owesYouNow(id);
    return AppCard(
      padding: const EdgeInsets.fromLTRB(AppSpace.sm, AppSpace.sm, AppSpace.md, AppSpace.sm),
      onTap: has ? () => c.toggle(id) : () => showPersonEditor(context, person: p),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Checkbox(value: has && c.selected.contains(id), onChanged: has ? (_) => c.toggle(id) : null),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(p.name, style: AppText.cardTitle, overflow: TextOverflow.ellipsis),
              Text(has ? 'WhatsApp ${p.phone}' : 'No WhatsApp number · tap to add', style: AppText.small.copyWith(color: has ? null : AppColors.warn)),
            ]),
          ),
          Text(inr(owes), style: AppText.num.copyWith(fontWeight: FontWeight.w600, color: AppColors.receivable)),
        ]),
        if (has)
          Theme(
            data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
            child: ExpansionTile(
              tilePadding: const EdgeInsets.only(left: AppSpace.md),
              title: Text('Preview message', style: AppText.small),
              children: [_Bubble(c.messageFor(id), margin: const EdgeInsets.fromLTRB(AppSpace.md, 0, 0, AppSpace.sm))],
            ),
          ),
      ]),
    );
  }
}

class _Bubble extends StatelessWidget {
  final String text;
  final EdgeInsets margin;
  const _Bubble(this.text, {this.margin = EdgeInsets.zero});
  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        margin: margin,
        padding: const EdgeInsets.all(AppSpace.md),
        decoration: BoxDecoration(color: AppColors.bg, borderRadius: BorderRadius.circular(AppSpace.fieldRadius)),
        child: SelectableText(text.replaceAll('*', ''), style: AppText.body.copyWith(color: AppColors.text)),
      );
}

class _Sending extends StatelessWidget {
  final RemindController c;
  const _Sending(this.c);

  @override
  Widget build(BuildContext context) {
    final app = context.read<AppController>();
    final id = c.current!;
    final name = app.personById(id)?.name ?? 'Someone';
    final next = c.nextId == null ? null : app.personById(c.nextId)?.name;
    final opened = c.currentOpened;
    return ScreenList(children: [
      Text('${c.index + 1} of ${c.queue.length}', style: AppText.label),
      LinearProgressIndicator(value: (c.index + (opened ? 1 : 0)) / c.queue.length),
      AppCard(
        highlight: true,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(name, style: AppText.cardTitle),
          Text(opened ? 'WhatsApp opened. Tap send there, then come back.' : 'Opening WhatsApp…', style: AppText.small),
          const SizedBox(height: AppSpace.sm),
          _Bubble(c.messageFor(id)),
        ]),
      ),
      FilledButton.icon(
        onPressed: c.busy ? null : () => RemindView._run(context, c.next),
        icon: Icon(next == null ? Icons.check : Icons.arrow_forward),
        label: Text(next == null ? 'Done' : 'Send to $next'),
      ),
      Row(children: [
        Expanded(
          child: OutlinedButton(
            onPressed: c.busy ? null : () => RemindView._run(context, c.openCurrent),
            child: const Text('Open again'),
          ),
        ),
        const SizedBox(width: AppSpace.sm),
        Expanded(child: OutlinedButton(onPressed: c.busy ? null : c.restart, child: const Text('Stop'))),
      ]),
    ]);
  }
}

class _Done extends StatelessWidget {
  final RemindController c;
  const _Done(this.c);

  @override
  Widget build(BuildContext context) {
    final n = c.opened.length;
    return ScreenList(children: [
      Icon(Icons.check_circle_outline, size: 56, color: AppColors.income),
      Text('Reminders ready for $n ${n == 1 ? 'person' : 'people'}', style: AppText.cardTitle, textAlign: TextAlign.center),
      Text('WhatsApp only sends when you tap send there. If you skipped someone, open the list again.',
          style: AppText.small, textAlign: TextAlign.center),
      FilledButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Close')),
      OutlinedButton(onPressed: c.restart, child: const Text('Back to the list')),
    ]);
  }
}
