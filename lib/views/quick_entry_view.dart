import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../controllers/app_controller.dart';
import '../controllers/link_options.dart';
import '../controllers/quick_entry_controller.dart';
import '../core/format.dart';
import '../core/theme.dart';
import '../controllers/view_models.dart';
import '../models/categories.dart';
import '../models/entry.dart';
import 'bulk_entry_view.dart';
import 'expense_sheet.dart';
import 'widgets/settle_sheet.dart';
import 'widgets/amount_field.dart';
import 'widgets/collapsible_section.dart';
import 'widgets/common.dart';
import 'widgets/link_field.dart';

/// Opens the quick-entry sheet for [day], first switching to that day's month
/// so its saved entries and no-spend mark are loaded.
Future<void> showQuickEntry(BuildContext context, DateTime day) async {
  final app = context.read<AppController>();
  await app.showMonthOf(day);
  if (!context.mounted) return;
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
    builder: (_) => ChangeNotifierProvider(
      create: (_) => QuickEntryController(app, day),
      child: _QuickEntrySheet(host: context),
    ),
  );
}

class _QuickEntrySheet extends StatelessWidget {
  /// Context under the sheet: toasts shown after the sheet closes go there.
  final BuildContext host;
  const _QuickEntrySheet({required this.host});

  @override
  Widget build(BuildContext context) => FractionallySizedBox(
        heightFactor: 1,
        // Own messenger so "Fix the highlighted rows" shows above the sheet.
        child: ScaffoldMessenger(
          child: Scaffold(
            backgroundColor: Colors.transparent,
            body: Builder(builder: (context) => _SheetBody(host: host)),
          ),
        ),
      );
}

class _SheetBody extends StatelessWidget {
  final BuildContext host;
  const _SheetBody({required this.host});

  void _closeWith(BuildContext context, String message) {
    Navigator.of(context).pop();
    if (host.mounted) toast(host, message);
  }

  Future<void> _save(BuildContext context, QuickEntryController c) async {
    // A repayment over the open balance: ask what the extra is before saving.
    for (final o in c.overpaidRows) {
      final r = c.rows[o.section]![o.index];
      final a = await askExtra(context, name: r.person!.name, open: o.open, extra: o.extra, theyPay: o.theyPay, payDay: c.day);
      if (a == null || !context.mounted) return;
      c.setExtra(o.section, o.index, a.choice, earlierDay: a.earlierOn == null ? null : dayKey(a.earlierOn!), earlierNote: a.earlierNote);
    }
    final int? n;
    try {
      n = await c.save();
    } catch (_) {
      if (context.mounted) toast(context, 'Could not save. Try again.');
      return;
    }
    if (!context.mounted) return;
    if (n == null) {
      toast(context, 'Fix the highlighted rows');
    } else {
      _closeWith(context, n == 1 ? 'Saved 1 entry' : 'Saved $n entries');
    }
  }

  Future<void> _noSpend(BuildContext context, QuickEntryController c) async {
    await c.markNoSpend();
    if (context.mounted) _closeWith(context, 'Marked as a no-spend day');
  }

  @override
  Widget build(BuildContext context) {
    context.watch<AppController>(); // saved list follows reloads
    final c = context.watch<QuickEntryController>();
    final saved = c.saved;
    final n = c.totalCount;
    final isToday = c.day == c.app.today;

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      // Header
      Padding(
        padding: const EdgeInsets.fromLTRB(AppSpace.xl, 0, AppSpace.sm, 0),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(dayTitle.format(c.day), style: AppText.value.copyWith(fontSize: 22)),
              const SizedBox(height: 2),
              for (final line in c.headerLines) Text(line, style: AppText.small),
            ]),
          ),
          IconButton(
            tooltip: 'Close',
            iconSize: 24,
            icon: Icon(Icons.close, color: AppColors.textSoft),
            onPressed: () => Navigator.of(context).pop(),
          ),
        ]),
      ),
      Expanded(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(AppSpace.lg, AppSpace.md, AppSpace.lg, AppSpace.lg),
          children: [
            if (saved.isEmpty)
              Align(
                alignment: Alignment.centerLeft,
                child: c.isNoSpend
                    ? Tag('Marked as a no-spend day', color: AppColors.income, icon: Icons.check_rounded)
                    : OutlinedButton.icon(
                        onPressed: () => _noSpend(context, c),
                        icon: const Icon(Icons.check_circle_outline, size: 18),
                        label: Text(isToday ? 'Nothing spent today' : 'Nothing spent this day'),
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(44, 44),
                          foregroundColor: AppColors.text,
                          side: BorderSide(color: AppColors.outline),
                          shape: const StadiumBorder(),
                        ),
                      ),
              )
            else
              _SavedCard(saved),
            const SizedBox(height: AppSpace.md),
            Gap(gap: 10, [
              for (final s in EntrySection.values)
                CollapsibleSection(
                  color: s.kinds.first.color,
                  title: s.title,
                  subtitle: s.subtitle,
                  summary: c.filledCount(s) == 0 ? 'None' : '${c.filledCount(s)} · ${inr(c.sectionTotal(s))}',
                  expanded: c.expanded.contains(s),
                  onToggle: () => c.toggle(s),
                  child: _SectionBody(s),
                ),
            ]),
          ],
        ),
      ),
      // Footer
      Container(
        padding: const EdgeInsets.fromLTRB(AppSpace.lg, AppSpace.md, AppSpace.lg, AppSpace.xl),
        decoration: BoxDecoration(border: Border(top: BorderSide(color: AppColors.hairline))),
        child: FilledButton(
          onPressed: c.canSave ? () => _save(context, c) : null,
          child: Text(c.saving ? 'Saving…' : (n == 1 ? 'Save 1 entry' : 'Save $n entries')),
        ),
      ),
    ]);
  }
}

/// Entries already saved on this day, each deletable.
class _SavedCard extends StatelessWidget {
  final List<Entry> saved;
  const _SavedCard(this.saved);

  Future<void> _delete(BuildContext context, QuickEntryController c, Entry e) async {
    if (e.isBulk) return _deleteBulk(context, c, e);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete this entry?'),
        content: Text('${e.kind.label} · ${c.savedLabel(e)} · ${inr(e.amountPaise)}'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: TextButton.styleFrom(foregroundColor: AppColors.expense),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok == true && e.id != null) await c.deleteSaved(e.id!);
  }

  /// A split entry: delete just this day, or undo the whole monthly split.
  Future<void> _deleteBulk(BuildContext context, QuickEntryController c, Entry e) async {
    final batch = c.app.batchById(e.batchId!);
    final whole = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete just this day, or the whole split?'),
        content: Text(batch == null
            ? '${c.savedLabel(e)} · ${inr(e.amountPaise)} is part of a monthly split.'
            : '${c.savedLabel(e)} · ${inr(e.amountPaise)} is part of a split of ${inr(batch.total)} '
                'over ${batch.days} days (${batch.range}).'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Just this day')),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: TextButton.styleFrom(foregroundColor: AppColors.expense),
            child: const Text('Whole split'),
          ),
        ],
      ),
    );
    if (whole == null) return;
    if (whole) {
      final n = await c.deleteBatch(e.batchId!);
      if (context.mounted) toast(context, 'Removed the split from $n ${n == 1 ? 'day' : 'days'}');
    } else if (e.id != null) {
      await c.deleteSaved(e.id!);
    }
  }

  /// Expenses (and the shares split from one) open the expense sheet; a share is
  /// never deleted on its own, so the split's total stays right.
  static Entry? _sheetEntry(QuickEntryController c, Entry e) {
    if (e.id == null) return null;
    if (e.kind == EntryKind.expense) return e;
    return e.kind == EntryKind.lent ? c.app.splitExpenseOf(e) : null;
  }

  Widget _row(BuildContext context, QuickEntryController c, Entry e) {
    final sheet = _sheetEntry(c, e);
    return InkWell(
      onTap: sheet == null ? null : () => showExpenseSheet(context, sheet),
      child: Row(children: [
        const SizedBox(width: AppSpace.md),
        Expanded(
          child: Row(children: [
            Flexible(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(c.savedLabel(e).isEmpty ? e.kind.label : c.savedLabel(e), style: AppText.body.copyWith(color: AppColors.text), overflow: TextOverflow.ellipsis),
                if (e.note.trim().isNotEmpty) Text(e.note.trim(), style: AppText.small, maxLines: 1, overflow: TextOverflow.ellipsis),
              ]),
            ),
            if (e.kind == EntryKind.repayment || e.kind == EntryKind.paidBack) ...[const SizedBox(width: AppSpace.xs), Tag(e.kind.label, color: e.kind.color)],
            if (e.isBulk) ...[const SizedBox(width: AppSpace.xs), Tag('Monthly', color: AppColors.accent)],
            if (e.pending) ...[const SizedBox(width: AppSpace.xs), Tag('Pending', color: AppColors.warn)],
            if (e.isSplit) ...[const SizedBox(width: AppSpace.xs), Tag('Split', color: AppColors.receivable)],
          ]),
        ),
        Text(inr(e.amountPaise), style: AppText.num),
        IconButton(
          tooltip: sheet != null ? 'Open expense' : 'Delete entry',
          icon: Icon(sheet != null ? Icons.chevron_right : Icons.delete_outline, size: 20, color: AppColors.muted),
          onPressed: sheet != null ? () => showExpenseSheet(context, sheet) : () => _delete(context, c, e),
        ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.watch<QuickEntryController>();
    final n = saved.length;
    return CollapsibleSection(
      color: AppColors.muted,
      title: 'Saved',
      summary: n == 1 ? '1 entry' : '$n entries',
      expanded: c.savedExpanded,
      onToggle: c.toggleSaved,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        for (final g in c.savedGroups) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(AppSpace.xs, AppSpace.sm, AppSpace.md, AppSpace.xs),
            child: Row(children: [
              Dot(g.section.kinds.first.color),
              const SizedBox(width: AppSpace.sm),
              Expanded(child: Text(g.section.title, style: AppText.rowLabel.copyWith(fontWeight: FontWeight.w600, color: AppColors.text))),
              Text(inr(g.total), style: AppText.num.copyWith(fontWeight: FontWeight.w600)),
            ]),
          ),
          for (final e in g.entries) _row(context, c, e),
        ],
      ]),
    );
  }
}

/// Rows of one section plus "Add row".
class _SectionBody extends StatelessWidget {
  final EntrySection section;
  const _SectionBody(this.section);

  String? get _leftHeader => section.hasModes
      ? null
      : switch (section) {
          EntrySection.expense => 'Category',
          EntrySection.investment => 'Where',
          _ => 'Name',
        };

  @override
  Widget build(BuildContext context) {
    final c = context.watch<QuickEntryController>();
    final rows = c.rows[section]!;
    final header = _leftHeader;
    return Gap(gap: AppSpace.sm, [
      if (header != null)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpace.xs),
          child: _RowLayout(
            left: Text(header, style: AppText.label),
            right: Text('Amount (₹)', style: AppText.label),
            trailing: const SizedBox(width: 48),
          ),
        ),
      for (var i = 0; i < rows.length; i++) _RowEditor(key: ObjectKey(rows[i]), section: section, index: i),
      Wrap(spacing: AppSpace.sm, children: [
        TextButton.icon(
          onPressed: () => c.addRow(section),
          icon: const Icon(Icons.add, size: 20),
          label: const Text('Add row'),
        ),
        if (section == EntrySection.income)
          TextButton.icon(
            onPressed: () {
              // Close the sheet, then open Bulk entry on the same navigator (same month).
              final nav = Navigator.of(context);
              nav.pop();
              nav.push(MaterialPageRoute<void>(builder: (_) => const BulkEntryView()));
            },
            icon: const Icon(Icons.event_repeat, size: 20),
            label: const Text('Monthly split…'),
          ),
      ]),
    ]);
  }
}

/// Left field (flex 1.4) · amount (flex 1) · trailing button — same columns as the header.
class _RowLayout extends StatelessWidget {
  final Widget left, right, trailing;
  const _RowLayout({required this.left, required this.right, required this.trailing});
  @override
  Widget build(BuildContext context) => Row(children: [
        Expanded(flex: 14, child: left),
        const SizedBox(width: AppSpace.sm),
        Expanded(flex: 10, child: right),
        trailing,
      ]);
}

class _RowEditor extends StatelessWidget {
  final EntrySection section;
  final int index;
  const _RowEditor({super.key, required this.section, required this.index});

  @override
  Widget build(BuildContext context) {
    final c = context.watch<QuickEntryController>();
    final s = section, i = index;
    final row = c.rows[s]![i];
    final error = c.showErrors ? row.error : null;
    final settle = c.settlement(row);

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (s.hasModes) ...[
          SegmentedButton<EntryKind>(
            segments: [for (final k in s.kinds) ButtonSegment(value: k, label: Text(modeLabel(k)))],
            selected: {row.kind},
            onSelectionChanged: (v) => c.setKind(s, i, v.first),
            style: segmentedStyle,
          ),
          const SizedBox(height: AppSpace.sm),
        ],
        _RowLayout(
          left: _RowLink(section: s, index: i),
          right: AmountField(initial: row.amountText, onChanged: (v) => c.setAmount(s, i, v)),
          trailing: IconButton(
            tooltip: 'Remove row',
            icon: Icon(Icons.close, color: AppColors.muted),
            onPressed: () => c.removeRow(s, i),
          ),
        ),
        if (row.kind == EntryKind.investment) _InvestExtras(section: s, index: i),
        const SizedBox(height: AppSpace.xs),
        _NoteField(section: s, index: i),
        if (error != null)
          Padding(
            padding: const EdgeInsets.only(top: AppSpace.xs, left: AppSpace.xs),
            child: Text(error, style: AppText.label.copyWith(color: AppColors.expense)),
          ),
        if (settle != null)
          Container(
            margin: const EdgeInsets.only(top: AppSpace.sm),
            padding: const EdgeInsets.symmetric(horizontal: AppSpace.md, vertical: AppSpace.sm),
            decoration: BoxDecoration(
              color: AppColors.accent.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(AppSpace.fieldRadius),
            ),
            child: Text(
              settle.receivable
                  ? "Settles ${settle.firstName}'s receivable: ${inr(settle.before)} → ${inr(settle.after)}. Not counted as real income."
                  : 'Settles what you owe ${settle.firstName}: ${inr(settle.before)} → ${inr(settle.after)}. Not counted as spending.',
              style: AppText.body.copyWith(fontSize: 13),
            ),
          ),
      ]);
  }
}

/// The row's optional note, with one-tap chips of notes used before with the same
/// category or person (shown while the note is empty).
class _NoteField extends StatefulWidget {
  final EntrySection section;
  final int index;
  const _NoteField({required this.section, required this.index});

  @override
  State<_NoteField> createState() => _NoteFieldState();
}

class _NoteFieldState extends State<_NoteField> {
  late final TextEditingController _text;

  @override
  void initState() {
    super.initState();
    final c = context.read<QuickEntryController>();
    _text = TextEditingController(text: c.rows[widget.section]![widget.index].note);
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _set(QuickEntryController c, String v) {
    c.setNote(widget.section, widget.index, v);
    setState(() {}); // chips show only while empty
  }

  @override
  Widget build(BuildContext context) {
    final c = context.watch<QuickEntryController>();
    final row = c.rows[widget.section]![widget.index];
    if (row.note != _text.text) _text.text = row.note; // cleared after save
    final chips = _text.text.trim().isEmpty ? c.noteSuggestions(row) : const <String>[];
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      TextField(
        controller: _text,
        textCapitalization: TextCapitalization.sentences,
        maxLength: 80,
        decoration: InputDecoration(
          isDense: true,
          counterText: '',
          hintText: 'Note (optional), e.g. Breakfast',
          prefixIcon: Icon(Icons.notes, size: 18, color: AppColors.muted),
          prefixIconConstraints: const BoxConstraints(minWidth: 40, minHeight: 40),
        ),
        onChanged: (v) => _set(c, v),
      ),
      if (chips.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(top: AppSpace.xs),
          child: Wrap(spacing: AppSpace.xs, runSpacing: 0, children: [
            for (final n in chips)
              ActionChip(
                label: Text(n),
                tooltip: 'Note: $n',
                visualDensity: VisualDensity.compact,
                backgroundColor: AppColors.surfaceHigh,
                side: BorderSide(color: AppColors.outline),
                labelStyle: AppText.small.copyWith(color: AppColors.text),
                onPressed: () {
                  _text.text = n;
                  _set(c, n);
                },
              ),
          ]),
        ),
    ]);
  }
}

/// Investment rows: grams bought (gram types such as gold and silver) and the goal
/// the money is kept for, as chips. The only goal that fits is picked already.
class _InvestExtras extends StatefulWidget {
  final EntrySection section;
  final int index;
  const _InvestExtras({required this.section, required this.index});

  @override
  State<_InvestExtras> createState() => _InvestExtrasState();
}

class _InvestExtrasState extends State<_InvestExtras> {
  late final TextEditingController _grams;

  @override
  void initState() {
    super.initState();
    _grams = TextEditingController(text: context.read<QuickEntryController>().rows[widget.section]![widget.index].gramsText);
  }

  @override
  void dispose() {
    _grams.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.watch<QuickEntryController>();
    final s = widget.section, i = widget.index;
    final row = c.rows[s]![i];
    if (row.gramsText != _grams.text) _grams.text = row.gramsText; // cleared after save
    final goals = c.goalsFor(row);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (row.needsGrams) ...[
        const SizedBox(height: AppSpace.sm),
        TextField(
          controller: _grams,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(
            isDense: true,
            labelText: 'Grams of ${row.category} bought',
            suffixText: 'g',
            prefixIcon: Icon(Icons.scale_outlined, size: 18, color: AppColors.muted),
            prefixIconConstraints: const BoxConstraints(minWidth: 40, minHeight: 40),
          ),
          onChanged: (v) => c.setGrams(s, i, v),
        ),
      ],
      if (goals.isNotEmpty) ...[
        const SizedBox(height: AppSpace.sm),
        Text('For goal', style: AppText.label),
        Wrap(spacing: AppSpace.xs, children: [
          for (final g in goals)
            ChoiceChip(
              label: Text(g.name),
              selected: row.goalId == g.id,
              onSelected: (_) => c.setGoal(s, i, g.id),
            ),
          ChoiceChip(label: const Text('No goal'), selected: row.goalId == null, onSelected: (_) => c.setGoal(s, i, null)),
        ]),
      ],
    ]);
  }
}

/// The row's link field: the section's master list, or a person.
class _RowLink extends StatelessWidget {
  final EntrySection section;
  final int index;
  const _RowLink({required this.section, required this.index});

  @override
  Widget build(BuildContext context) {
    final c = context.watch<QuickEntryController>();
    final s = section, i = index;
    final row = c.rows[s]![i];
    final mt = s.masterType;
    if (row.kind.needsCategory && mt != null) {
      return LinkField(
        target: LinkTargetX.of(mt),
        value: row.category,
        hint: c.categoriesFor(s).isEmpty ? 'Create ${mt.label.toLowerCase()}' : 'Pick',
        onSelected: (o) => c.setCategory(s, i, o.title),
      );
    }
    final p = row.person;
    return LinkField(
      target: LinkTarget.person,
      value: p?.name,
      subtitle: p != null && p.isNew ? 'New · added on save' : null,
      hint: 'Name',
      onSelected: (o) => c.setPerson(
        s,
        i,
        PersonRef(id: o.id, name: o.title, phone: o.phone ?? (o.id == null ? null : c.app.personById(o.id)?.phone)),
      ),
      onClear: () => c.clearPerson(s, i),
    );
  }
}
