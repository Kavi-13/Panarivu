import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../controllers/app_controller.dart';
import '../../core/format.dart';
import '../../core/theme.dart';
import '../../models/entry.dart';
import '../../models/settlement.dart';
import 'amount_field.dart';
import 'common.dart';

/// The answer to "what is the extra?" (see [askExtra]).
typedef ExtraAnswer = ({ExtraIs choice, DateTime? earlierOn, String earlierNote});

String _firstName(String name) => name.trim().split(RegExp(r'\s+')).first;

/// Plain amount text for a field: 1500, 750.50.
String _amountText(int paise) => paise % 100 == 0 ? '${paise ~/ 100}' : (paise / 100).toStringAsFixed(2);

/// "Got paid" (they owe you) or "I paid" (you owe them) for [person]: when, how much
/// (the full balance prefilled; less for a part payment), how, and a note. Paying more
/// than the balance asks what the extra is.
Future<void> showSettleSheet(BuildContext context, Person person, {required bool theyPay}) => showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => _SettleSheet(person, theyPay),
    );

class _SettleSheet extends StatefulWidget {
  final Person person;
  final bool theyPay;
  const _SettleSheet(this.person, this.theyPay);

  @override
  State<_SettleSheet> createState() => _SettleSheetState();
}

class _SettleSheetState extends State<_SettleSheet> {
  static const _methods = ['UPI', 'Cash', 'Bank'];
  late DateTime _on;
  String _amount = '';
  int _amountKey = 0; // bumps to refill the amount field from a chip
  String _method = 'UPI';
  String _note = '';
  bool _busy = false;

  int get _open {
    final b = context.read<AppController>().ledger.of(widget.person.id);
    return (widget.theyPay ? b?.owesYou : b?.youOwe) ?? 0;
  }

  @override
  void initState() {
    super.initState();
    _on = context.read<AppController>().today;
    _amount = _open > 0 ? _amountText(_open) : '';
  }

  void _fill(int paise) => setState(() {
        _amount = _amountText(paise);
        _amountKey++;
      });

  Future<void> _pickDate() async {
    final today = context.read<AppController>().today;
    final d = await showDatePicker(context: context, initialDate: _on, firstDate: DateTime(2000), lastDate: today);
    if (d != null) setState(() => _on = dateOnly(d));
  }

  Future<void> _save() async {
    if (_busy) return; // a double tap must not save twice
    final app = context.read<AppController>();
    final paise = parsePaise(_amount);
    if (paise == null || paise <= 0) return toast(context, 'Enter an amount');
    setState(() => _busy = true);
    try {
      final open = _open;
      final extra = Settlement.extra(openPaise: open, amountPaise: paise);
      ExtraAnswer? answer;
      if (extra > 0) {
        answer = await askExtra(context, name: widget.person.name, open: open, extra: extra, theyPay: widget.theyPay, payDay: _on);
        if (answer == null || !mounted) return;
      }
      await app.settle(
        personId: widget.person.id!,
        theyPay: widget.theyPay,
        amountPaise: paise,
        on: _on,
        note: Settlement.noteWith(_method, _note),
        extraIs: answer?.choice,
        earlierOn: answer?.earlierOn,
        earlierNote: answer?.earlierNote ?? '',
      );
      if (!mounted) return;
      final b = app.ledger.of(widget.person.id);
      final left = (widget.theyPay ? b?.owesYou : b?.youOwe) ?? 0;
      Navigator.of(context).pop();
      toast(context, left == 0 ? '${_firstName(widget.person.name)} is settled' : 'Saved. ${inr(left)} still open.');
    } on ArgumentError catch (e) {
      if (mounted) toast(context, '${e.message}');
    } catch (_) {
      if (mounted) toast(context, 'Could not save. Try again.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppController>();
    final today = app.today, yesterday = today.subtract(const Duration(days: 1));
    final open = _open;
    final first = _firstName(widget.person.name);
    final paise = parsePaise(_amount) ?? 0;
    final extra = Settlement.extra(openPaise: open, amountPaise: paise);
    final picked = _on != today && _on != yesterday;
    Widget dayChip(String label, DateTime d) => ChoiceChip(
          label: Text(label),
          selected: _on == d,
          onSelected: (_) => setState(() => _on = d),
        );
    return Padding(
      padding: EdgeInsets.fromLTRB(AppSpace.lg, 0, AppSpace.lg, AppSpace.lg + MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
          Text(widget.theyPay ? '$first paid you' : 'You paid $first', style: AppText.cardTitle.copyWith(fontSize: 20)),
          Text(
            open > 0 ? (widget.theyPay ? '$first owes you ${inr(open)}' : 'You owe $first ${inr(open)}') : 'Nothing open with $first',
            style: AppText.small,
          ),
          const SizedBox(height: AppSpace.md),
          Text('When', style: AppText.label),
          const SizedBox(height: AppSpace.xs),
          Wrap(spacing: AppSpace.sm, children: [
            dayChip('Today', today),
            dayChip('Yesterday', yesterday),
            ChoiceChip(
              avatar: const Icon(Icons.calendar_today_outlined, size: 16),
              label: Text(picked ? dayShort.format(_on) : 'Pick date'),
              selected: picked,
              onSelected: (_) => _pickDate(),
            ),
          ]),
          const SizedBox(height: AppSpace.md),
          Text('Amount', style: AppText.label),
          const SizedBox(height: AppSpace.xs),
          AmountField(key: ValueKey(_amountKey), initial: _amount, onChanged: (v) => setState(() => _amount = v)),
          if (open > 0)
            Wrap(spacing: AppSpace.sm, children: [
              ActionChip(label: Text('Full ${inr(open)}'), onPressed: () => _fill(open)),
              if (open >= 200) ActionChip(label: Text('Half ${inr(open ~/ 2)}'), onPressed: () => _fill(open ~/ 2)),
            ]),
          const SizedBox(height: AppSpace.md),
          Text('How', style: AppText.label),
          const SizedBox(height: AppSpace.xs),
          SegmentedButton<String>(
            segments: [for (final m in _methods) ButtonSegment(value: m, label: Text(m))],
            selected: {_method},
            onSelectionChanged: (v) => setState(() => _method = v.first),
            style: segmentedStyle,
          ),
          const SizedBox(height: AppSpace.md),
          TextField(
            textCapitalization: TextCapitalization.sentences,
            maxLength: 80,
            decoration: const InputDecoration(labelText: 'Note (optional)', hintText: 'e.g. Dinner share', counterText: ''),
            onChanged: (v) => _note = v,
          ),
          if (paise > 0) ...[
            const SizedBox(height: AppSpace.sm),
            Container(
              padding: const EdgeInsets.all(AppSpace.md),
              decoration: BoxDecoration(color: AppColors.surfaceHigh, borderRadius: BorderRadius.circular(AppSpace.fieldRadius)),
              child: Text(
                extra > 0
                    ? '${inr(extra)} more than ${open > 0 ? 'the open ${inr(open)}' : 'is open'}. You’ll be asked what it is.'
                    : paise == open
                        ? 'After saving: $first is settled.'
                        : 'After saving: ${inr(open - paise)} still open.',
                style: AppText.body.copyWith(fontSize: 13),
              ),
            ),
          ],
          const SizedBox(height: AppSpace.md),
          FilledButton(
            onPressed: _busy || paise <= 0 ? null : _save,
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
            child: Text(paise <= 0 ? 'Enter an amount' : 'Save · ${_on == today ? 'Today' : dayShort.format(_on)} · ${inr(paise)}'),
          ),
        ]),
      ),
    );
  }
}

/// "Ravi gave ₹50 more than he owes. What is the extra?" Null when cancelled.
/// [open] is the balance before this payment, [extra] what goes beyond it.
Future<ExtraAnswer?> askExtra(
  BuildContext context, {
  required String name,
  required int open,
  required int extra,
  required bool theyPay,
  required DateTime payDay,
}) =>
    showModalBottomSheet<ExtraAnswer>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => _ExtraSheet(name: name, open: open, extra: extra, theyPay: theyPay, payDay: payDay),
    );

class _ExtraSheet extends StatefulWidget {
  final String name;
  final int open, extra;
  final bool theyPay;
  final DateTime payDay;
  const _ExtraSheet({required this.name, required this.open, required this.extra, required this.theyPay, required this.payDay});

  @override
  State<_ExtraSheet> createState() => _ExtraSheetState();
}

class _ExtraSheetState extends State<_ExtraSheet> {
  ExtraIs _choice = ExtraIs.earlierLoan;
  late DateTime _earlier = widget.payDay;
  String _method = 'Cash';

  Future<void> _pickDate() async {
    final d = await showDatePicker(context: context, initialDate: _earlier, firstDate: DateTime(2000), lastDate: widget.payDay);
    if (d != null) setState(() => _earlier = dateOnly(d));
  }

  @override
  Widget build(BuildContext context) {
    final first = _firstName(widget.name);
    final x = inr(widget.extra);
    final total = inr(widget.open + widget.extra);
    Widget option(ExtraIs v, String title, String body, [Widget? more]) => Card(
          margin: const EdgeInsets.only(bottom: AppSpace.sm),
          elevation: 0,
          color: _choice == v ? AppColors.selected : AppColors.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: BorderSide(color: _choice == v ? AppColors.primary : AppColors.outline, width: _choice == v ? 2 : 1),
          ),
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: () => setState(() => _choice = v),
            child: Padding(
              padding: const EdgeInsets.all(AppSpace.md),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Icon(_choice == v ? Icons.radio_button_checked : Icons.radio_button_off, color: _choice == v ? AppColors.primary : AppColors.muted),
                const SizedBox(width: AppSpace.md),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(title, style: AppText.body.copyWith(color: AppColors.text, fontWeight: FontWeight.w600)),
                    Text(body, style: AppText.small),
                    if (more != null && _choice == v) ...[const SizedBox(height: AppSpace.sm), more],
                  ]),
                ),
              ]),
            ),
          ),
        );
    final earlierLabel = widget.theyPay ? 'I gave $first earlier, not recorded' : '$first gave me earlier, not recorded';
    return Padding(
      padding: const EdgeInsets.fromLTRB(AppSpace.lg, 0, AppSpace.lg, AppSpace.lg),
      child: SingleChildScrollView(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
          Text(widget.theyPay ? '$first gave $x more than owed' : 'You paid $x more than you owe', style: AppText.cardTitle.copyWith(fontSize: 20)),
          const SizedBox(height: AppSpace.xs),
          Text('Open: ${inr(widget.open)} · paying $total. What is the extra $x?', style: AppText.body),
          const SizedBox(height: AppSpace.md),
          option(
            ExtraIs.earlierLoan,
            earlierLabel,
            'Adds $x ${widget.theyPay ? 'receivable' : 'payable'} on its own date; this payment settles both.',
            Wrap(spacing: AppSpace.sm, runSpacing: AppSpace.xs, children: [
              ActionChip(
                avatar: const Icon(Icons.calendar_today_outlined, size: 16),
                label: Text('On ${dayShort.format(_earlier)}'),
                onPressed: _pickDate,
              ),
              for (final m in const ['Cash', 'UPI'])
                ChoiceChip(label: Text(m), selected: _method == m, onSelected: (_) => setState(() => _method = m)),
            ]),
          ),
          option(
            ExtraIs.advance,
            widget.theyPay ? 'It’s an advance: I owe $first $x' : 'It’s an advance: $first owes me $x',
            widget.theyPay ? '$first moves to Payable $x until you pay it back.' : '$first moves to Receivable $x.',
          ),
          if (widget.open > 0)
            option(ExtraIs.typo, 'Typo: it was ${inr(widget.open)}', 'Saves ${inr(widget.open)} and settles $first.'),
          const SizedBox(height: AppSpace.sm),
          Row(children: [
            Expanded(child: OutlinedButton(onPressed: () => Navigator.of(context).pop(), style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(52)), child: const Text('Back'))),
            const SizedBox(width: AppSpace.sm),
            Expanded(
              flex: 2,
              child: FilledButton(
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
                onPressed: () => Navigator.of(context).pop<ExtraAnswer>((
                  choice: _choice,
                  earlierOn: _choice == ExtraIs.earlierLoan ? _earlier : null,
                  earlierNote: _choice == ExtraIs.earlierLoan ? Settlement.noteWith(widget.theyPay ? 'Given earlier' : 'Borrowed earlier', _method) : '',
                )),
                child: Text(_choice == ExtraIs.earlierLoan ? 'Save both' : 'Save'),
              ),
            ),
          ]),
        ]),
      ),
    );
  }
}
