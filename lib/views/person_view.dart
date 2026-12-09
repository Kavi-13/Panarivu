import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../controllers/app_controller.dart';
import '../core/format.dart';
import '../core/theme.dart';
import '../models/dues.dart';
import '../models/entry.dart';
import 'remind_view.dart';
import 'widgets/common.dart';
import 'widgets/contact_pick.dart';
import 'widgets/settle_sheet.dart';

/// One person: balance, WhatsApp number, reminder and every entry with them.
class PersonView extends StatelessWidget {
  final int id;
  const PersonView(this.id, {super.key});

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppController>();
    final p = app.personById(id);
    if (p == null) return Scaffold(appBar: AppBar(), body: const EmptyNote('This person is no longer here.'));
    final b = app.ledger.of(id);
    final owes = b?.owesYou ?? 0, youOwe = b?.youOwe ?? 0;
    final number = whatsappNumber(p.phone);
    final entries = app.entriesOfPerson(id);
    return Scaffold(
      appBar: AppBar(
        title: Text(p.name, overflow: TextOverflow.ellipsis),
        actions: [IconButton(tooltip: 'Edit', icon: const Icon(Icons.edit_outlined), onPressed: () => showPersonEditor(context, person: p))],
      ),
      body: ScreenList(
        onRefresh: app.load,
        children: [
          PairRow(
            StatTile(label: 'Owes you', value: inr(owes), valueColor: owes > 0 ? AppColors.receivable : null),
            StatTile(label: 'You owe', value: inr(youOwe), valueColor: youOwe > 0 ? AppColors.warn : null),
          ),
          AppCard(
            onTap: () => showPersonEditor(context, person: p),
            child: Row(children: [
              Icon(Icons.phone_outlined, color: AppColors.textSoft),
              const SizedBox(width: AppSpace.md),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(p.phone ?? 'No WhatsApp number', style: AppText.body.copyWith(color: AppColors.text)),
                  Text(
                    p.phone == null
                        ? 'Add one to send reminders'
                        : number == null
                            ? 'Not a mobile number WhatsApp can use'
                            : 'WhatsApp +$number',
                    style: AppText.small.copyWith(color: p.phone != null && number == null ? AppColors.expense : null),
                  ),
                ]),
              ),
              Icon(Icons.edit_outlined, size: 18, color: AppColors.muted),
            ]),
          ),
          if (owes > 0)
            Row(children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: () => showSettleSheet(context, p, theyPay: true),
                  style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                  icon: const Icon(Icons.call_received),
                  label: const Text('Got paid'),
                ),
              ),
              const SizedBox(width: AppSpace.sm),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: number == null
                      ? () => showPersonEditor(context, person: p)
                      : () => openRemind(context, preselect: [id]),
                  style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                  icon: Icon(number == null ? Icons.phone_outlined : Icons.send_outlined),
                  label: Text(number == null ? 'Add number' : 'Remind'),
                ),
              ),
            ]),
          if (youOwe > 0)
            FilledButton.icon(
              onPressed: () => showSettleSheet(context, p, theyPay: false),
              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
              icon: const Icon(Icons.call_made),
              label: Text('I paid ${p.name.trim().split(RegExp(r'\s+')).first}'),
            ),
          AppCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              const CardTitle('History'),
              if (entries.isEmpty)
                const EmptyNote('No money lent, borrowed or repaid yet.')
              else
                for (final e in entries) _EntryRow(e),
            ]),
          ),
        ],
      ),
    );
  }
}

class _EntryRow extends StatelessWidget {
  final Entry e;
  const _EntryRow(this.e);

  @override
  Widget build(BuildContext context) {
    final out = e.kind == EntryKind.lent || e.kind == EntryKind.paidBack; // money left you
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpace.xs),
      child: Row(children: [
        SizedBox(width: 56, child: Text(dayShort.format(fromDayKey(e.day)), style: AppText.small)),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(e.isSplit ? '${e.kind.label} · from split' : e.kind.label, style: AppText.body.copyWith(color: AppColors.text)),
            if (e.note.isNotEmpty) Text(e.note, style: AppText.small, overflow: TextOverflow.ellipsis),
          ]),
        ),
        Text('${out ? '−' : '+'}${inr(e.amountPaise)}', style: AppText.num.copyWith(color: e.kind.color)),
      ]),
    );
  }
}

/// Add a person (no [person]) or edit one: name and WhatsApp number, or pick from contacts.
Future<void> showPersonEditor(BuildContext context, {Person? person}) => showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _PersonEditor(person),
    );

class _PersonEditor extends StatefulWidget {
  final Person? person;
  const _PersonEditor(this.person);
  @override
  State<_PersonEditor> createState() => _PersonEditorState();
}

class _PersonEditorState extends State<_PersonEditor> {
  late final _name = TextEditingController(text: widget.person?.name ?? '');
  late final _phone = TextEditingController(text: widget.person?.phone ?? '');
  bool _busy = false;

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    super.dispose();
  }

  Future<void> _fromContacts() async {
    final c = await pickContact(context);
    if (c == null || !mounted) return;
    setState(() {
      if (widget.person == null) _name.text = c.name;
      if (c.phone != null) _phone.text = c.phone!;
    });
    if (c.phone == null) toast(context, 'This contact has no phone number');
  }

  Future<void> _save() async {
    final app = context.read<AppController>();
    final phone = _phone.text.trim();
    if (phone.isNotEmpty && whatsappNumber(phone) == null) {
      return toast(context, 'That doesn’t look like a mobile number. Use 10 digits, or +country code.');
    }
    setState(() => _busy = true);
    try {
      final p = widget.person;
      if (p == null) {
        await app.addPerson(_name.text, phone: phone);
      } else {
        await app.updatePerson(p.id!, name: _name.text, phone: phone);
      }
      if (mounted) Navigator.of(context).pop();
    } on ArgumentError catch (e) {
      if (mounted) toast(context, '${e.message}');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.fromLTRB(16, 8, 16, 16 + MediaQuery.viewInsetsOf(context).bottom),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(widget.person == null ? 'Add person' : 'Edit ${widget.person!.name}', style: AppText.cardTitle),
          const SizedBox(height: AppSpace.md),
          OutlinedButton.icon(
            onPressed: _busy ? null : _fromContacts,
            icon: const Icon(Icons.contacts_outlined),
            label: Text(widget.person == null ? 'Pick from contacts' : 'Take number from contacts'),
          ),
          const SizedBox(height: AppSpace.md),
          TextField(controller: _name, textCapitalization: TextCapitalization.words, decoration: const InputDecoration(labelText: 'Name')),
          const SizedBox(height: AppSpace.md),
          TextField(
            controller: _phone,
            keyboardType: TextInputType.phone,
            decoration: const InputDecoration(labelText: 'WhatsApp number', hintText: '98400 12345 or +971…'),
          ),
          const SizedBox(height: AppSpace.lg),
          FilledButton(onPressed: _busy ? null : _save, child: Text(widget.person == null ? 'Add' : 'Save')),
        ]),
      );
}
