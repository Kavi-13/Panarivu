import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../controllers/app_controller.dart';
import '../../core/theme.dart';
import '../../models/categories.dart';
import 'common.dart';

/// Quick-create / edit form for one master record (Frappe "quick entry"): an expense
/// category, income source or investment type. Shared by link fields and Budgets.
///
/// Pass a saved [record] (with an id) to edit it; [type] then comes from the record.
/// Otherwise a new record of [type] is created, prefilled with [initialName] /
/// [initialKind]. Returns the saved record (null when cancelled).
Future<BudgetCategory?> showMasterEditor(
  BuildContext context, {
  MasterType type = MasterType.expense,
  BudgetCategory? record,
  String initialName = '',
  Need initialKind = Need.need,
}) {
  final app = context.read<AppController>();
  final editing = record?.id != null ? record : null;
  return showDialog<BudgetCategory>(
    context: context,
    builder: (_) => _MasterEditorDialog(
      app: app,
      type: editing?.type ?? record?.type ?? type,
      existing: editing,
      initialName: editing?.name ?? (initialName.isEmpty ? record?.name ?? '' : initialName),
      initialKind: editing?.kind ?? record?.kind ?? initialKind,
    ),
  );
}

class _MasterEditorDialog extends StatefulWidget {
  final AppController app;
  final MasterType type;
  final BudgetCategory? existing;
  final String initialName;
  final Need initialKind;
  const _MasterEditorDialog({
    required this.app,
    required this.type,
    required this.existing,
    required this.initialName,
    required this.initialKind,
  });

  @override
  State<_MasterEditorDialog> createState() => _MasterEditorDialogState();
}

class _MasterEditorDialogState extends State<_MasterEditorDialog> {
  late final _name = TextEditingController(text: widget.initialName);
  late Need _kind = widget.initialKind;
  late bool _obligation = widget.existing?.isObligation ?? false;
  late Liquidity _liquidity = widget.existing?.liquidity ?? Categories.liquidityOf(widget.initialName);
  bool _liquidityTouched = false;
  late MeasureUnit _unit = widget.existing?.unit ?? Categories.unitOf(widget.initialName);
  bool _unitTouched = false;
  bool _touched = false;
  bool _busy = false;
  String? _serverError;

  BudgetCategory? get _existing => widget.existing;
  MasterType get _type => widget.type;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  /// Inline validation; shown once the user has typed or tried to save.
  String? get _localError {
    if (Categories.cleanName(_name.text) != null) return null;
    return _name.text.trim().isEmpty ? 'Enter a name' : 'Keep it to ${Categories.maxNameLength} characters';
  }

  Future<void> _run(Future<BudgetCategory> Function() action) async {
    setState(() {
      _busy = true;
      _serverError = null;
    });
    try {
      final saved = await action();
      if (mounted) Navigator.pop(context, saved);
    } on DuplicateCategoryError catch (e) {
      if (mounted) setState(() => _serverError = e.toString());
    } on ArgumentError catch (e) {
      if (mounted) setState(() => _serverError = '${e.message}');
    } catch (_) {
      if (mounted) setState(() => _serverError = 'Could not save. Try again.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<BudgetCategory> _update(BudgetCategory c) async {
    await widget.app.updateCategory(c);
    return c.copyWith(name: Categories.cleanName(c.name));
  }

  Future<BudgetCategory> _create() async {
    final app = widget.app;
    final liq = _type == MasterType.investment ? _liquidity : null;
    final c = await app.addCategory(_name.text, _kind,
        type: _type, liquidity: liq, unit: _type == MasterType.investment ? _unit : null);
    return _obligation ? _update(c.copyWith(isObligation: true)) : c;
  }

  void _save() {
    setState(() => _touched = true);
    if (_localError != null) return;
    final e = _existing;
    _run(() => e == null
        ? _create()
        : _update(e.copyWith(
            name: _name.text,
            kind: _kind,
            isObligation: _obligation,
            liquidity: _type == MasterType.investment ? _liquidity : null,
            unit: _type == MasterType.investment ? _unit : null,
          )));
  }

  void _toggleArchive() {
    final e = _existing!;
    _run(() => _update(e.copyWith(archived: !e.archived)));
  }

  String get _example => switch (_type) {
        MasterType.expense => 'e.g. Food & groceries',
        MasterType.income => 'e.g. Salary',
        MasterType.investment => 'e.g. Mutual fund SIP',
      };

  List<Widget> get _typeFields => switch (_type) {
        MasterType.expense => [
            Text('Counts as', style: AppText.label),
            const SizedBox(height: AppSpace.xs),
            SegmentedButton<Need>(
              segments: [for (final n in Need.values) ButtonSegment(value: n, label: Text(n.label))],
              selected: {_kind},
              onSelectionChanged: _busy ? null : (v) => setState(() => _kind = v.first),
              style: segmentedStyle,
            ),
            const SizedBox(height: AppSpace.xs),
            Text(_kind.hint, style: AppText.label),
            const SizedBox(height: AppSpace.sm),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: _obligation,
              onChanged: _busy ? null : (v) => setState(() => _obligation = v),
              title: Text(ObligationStyle.label, style: AppText.rowLabel.copyWith(color: AppColors.text)),
              subtitle: Text(ObligationStyle.hint, style: AppText.label),
            ),
          ],
        MasterType.income => const [],
        MasterType.investment => [
            Text('Liquidity', style: AppText.label),
            const SizedBox(height: AppSpace.xs),
            SegmentedButton<Liquidity>(
              segments: [for (final l in Liquidity.values) ButtonSegment(value: l, label: Text(l.label))],
              selected: {_liquidity},
              showSelectedIcon: false,
              onSelectionChanged: _busy
                  ? null
                  : (v) => setState(() {
                        _liquidity = v.first;
                        _liquidityTouched = true;
                      }),
              style: segmentedStyle,
            ),
            const SizedBox(height: AppSpace.xs),
            Text(_liquidity.hint, style: AppText.label),
            const SizedBox(height: AppSpace.md),
            Text('Counted in', style: AppText.label),
            const SizedBox(height: AppSpace.xs),
            SegmentedButton<MeasureUnit>(
              segments: [for (final u in MeasureUnit.values) ButtonSegment(value: u, label: Text(u.label))],
              selected: {_unit},
              showSelectedIcon: false,
              onSelectionChanged: _busy
                  ? null
                  : (v) => setState(() {
                        _unit = v.first;
                        _unitTouched = true;
                      }),
              style: segmentedStyle,
            ),
            const SizedBox(height: AppSpace.xs),
            Text(
                _unit == MeasureUnit.grams
                    ? 'You enter the grams bought with each investment (gold, silver). Goals count grams.'
                    : 'Goals count the money put in.',
                style: AppText.label),
            if (_existing != null && _unit != _existing!.unit)
              Text('Past investments are not converted.', style: AppText.label.copyWith(color: AppColors.warn)),
          ],
      };

  @override
  Widget build(BuildContext context) {
    final e = _existing;
    final error = _serverError ?? (_touched ? _localError : null);
    final label = _type.label.toLowerCase();
    return AlertDialog(
      title: Text(e == null ? 'New $label' : 'Edit $label'),
      content: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          TextField(
            controller: _name,
            autofocus: e == null,
            maxLength: Categories.maxNameLength,
            textCapitalization: TextCapitalization.sentences,
            textInputAction: TextInputAction.done,
            enabled: !_busy,
            decoration: InputDecoration(labelText: 'Name', hintText: _example, errorText: error),
            onChanged: (_) => setState(() {
              _touched = true;
              _serverError = null;
              // A new investment type follows the suggested default until the user picks one.
              if (_type == MasterType.investment && e == null && !_liquidityTouched) {
                _liquidity = Categories.liquidityOf(Categories.cleanName(_name.text));
              }
              if (_type == MasterType.investment && e == null && !_unitTouched) {
                _unit = Categories.unitOf(Categories.cleanName(_name.text));
              }
            }),
            onSubmitted: (_) => _save(),
          ),
          const SizedBox(height: AppSpace.sm),
          ..._typeFields,
          if (e != null) ...[
            const SizedBox(height: AppSpace.md),
            Text(
              e.archived
                  ? 'Archived: hidden from pickers. Unarchive to use it again.'
                  : 'Renaming keeps past entries${_type == MasterType.expense ? ' and limits' : ''}. '
                      'Archive hides it from pickers; history stays.',
              style: AppText.label,
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: _busy ? null : _toggleArchive,
                icon: Icon(e.archived ? Icons.unarchive_outlined : Icons.archive_outlined, size: 20),
                label: Text(e.archived ? 'Unarchive' : 'Archive'),
              ),
            ),
          ],
        ]),
      ),
      actions: [
        TextButton(onPressed: _busy ? null : () => Navigator.pop(context), child: const Text('Cancel')),
        TextButton(onPressed: _busy ? null : _save, child: Text(_busy ? 'Saving…' : (e == null ? 'Create' : 'Save'))),
      ],
    );
  }
}

/// One-tap chips for [suggestions] (name, Need/Want). Tapping creates the category.
class CategorySuggestions extends StatelessWidget {
  final List<(String, Need)> suggestions;
  const CategorySuggestions(this.suggestions, {super.key});

  Future<void> _add(BuildContext context, String name, Need kind) async {
    final app = context.read<AppController>();
    try {
      await app.addCategory(name, kind);
      if (context.mounted) toast(context, 'Added $name');
    } on DuplicateCategoryError catch (e) {
      if (context.mounted) toast(context, e.toString());
    }
  }

  @override
  Widget build(BuildContext context) => Wrap(
        spacing: AppSpace.sm,
        runSpacing: AppSpace.xs,
        children: [
          for (final (name, kind) in suggestions)
            ActionChip(
              avatar: Icon(Icons.add, size: 18, color: kind.color),
              label: Text('$name · ${kind.label}'),
              tooltip: 'Create $name (${kind.label})',
              materialTapTargetSize: MaterialTapTargetSize.padded,
              backgroundColor: AppColors.surfaceHigh,
              side: BorderSide(color: AppColors.outline),
              labelStyle: AppText.small.copyWith(color: AppColors.text),
              onPressed: () => _add(context, name, kind),
            ),
        ],
      );
}
