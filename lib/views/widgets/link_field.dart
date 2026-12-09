import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../controllers/app_controller.dart';
import '../../controllers/contacts_controller.dart';
import '../../controllers/link_options.dart';
import '../../data/contacts_source.dart';
import '../../core/theme.dart';
import '../../models/categories.dart';
import '../../models/entry.dart';
import '../people_view.dart';
import 'category_editor.dart';
import 'common.dart';

/// Extra action shown at the top of a link field's search sheet (e.g. "Pick from contacts").
/// [run] returns true when it picked something itself; the sheet then closes.
class LinkAction {
  final IconData icon;
  final String label;
  final Future<bool> Function() run;
  const LinkAction({required this.icon, required this.label, required this.run});
}

/// A Frappe-style Link field: shows the linked record (title + short description);
/// tapping opens a search sheet with matching records, one-tap suggestions and
/// "+ Create a new …" (quick-create form, selects the new record on save).
/// Long-press or the open icon opens the linked record.
class LinkField extends StatelessWidget {
  final LinkTarget target;

  /// Title of the selected record (null: nothing picked).
  final String? value;

  /// Description under the title; defaults to the record's link description.
  final String? subtitle;
  final ValueChanged<LinkOption> onSelected;

  /// Replaces the default quick-create (master editor / new person name). Receives the
  /// typed text; returns the new record's title, or null when cancelled.
  final Future<String?> Function(String typed)? onCreate;
  final String? label;
  final String? hint;
  final String? errorText;
  final VoidCallback? onClear;
  final bool enabled;
  final List<LinkAction> actions;

  const LinkField({
    super.key,
    required this.target,
    required this.value,
    required this.onSelected,
    this.subtitle,
    this.onCreate,
    this.label,
    this.hint,
    this.errorText,
    this.onClear,
    this.enabled = true,
    this.actions = const [],
  });

  /// The master record behind [value] (null for people or unsaved names).
  BudgetCategory? _record(AppController app) {
    final t = target.masterType, v = value;
    return t == null || v == null ? null : app.masterNamed(t, v);
  }

  Person? _person(AppController app) {
    final v = value?.toLowerCase();
    return target != LinkTarget.person || v == null ? null : app.people.where((p) => p.name.toLowerCase() == v).firstOrNull;
  }

  bool _canOpen(AppController app) => _record(app) != null || _person(app) != null;

  Future<void> _search(BuildContext context) async {
    final picked = await showModalBottomSheet<LinkOption>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (_) => _LinkSearchSheet(field: this),
    );
    if (picked != null) onSelected(picked);
  }

  /// Opens the linked record: the master editor, or People for a person.
  Future<void> _open(BuildContext context) async {
    final app = context.read<AppController>();
    final r = _record(app);
    if (r != null) {
      final saved = await showMasterEditor(context, record: r);
      // A rename keeps the link pointing at the record.
      if (saved != null && !saved.archived && saved.name != value) onSelected(LinkOption(id: saved.id, title: saved.name));
    } else if (_person(app) != null) {
      await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const PeopleView()));
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppController>();
    final v = value;
    final sub = v == null
        ? ''
        : subtitle ?? app.linkOptions(target, query: v).where((o) => o.title == v).firstOrNull?.subtitle ?? '';
    final canOpen = v != null && _canOpen(app);
    final icon = Icon(Icons.unfold_more, size: 20, color: AppColors.muted);
    Widget small(IconData i, String tip, VoidCallback onTap) => IconButton(
          tooltip: tip,
          visualDensity: VisualDensity.compact,
          constraints: const BoxConstraints(minWidth: 36, minHeight: 44),
          padding: EdgeInsets.zero,
          icon: Icon(i, size: 18, color: AppColors.muted),
          onPressed: enabled ? onTap : null,
        );
    final hasSub = sub.isNotEmpty;
    return Semantics(
      button: true,
      label: v == null ? (hint ?? 'Pick ${target.label}') : '${target.label}: $v',
      child: InkWell(
        onTap: enabled ? () => _search(context) : null,
        onLongPress: enabled && canOpen ? () => _open(context) : null,
        borderRadius: BorderRadius.circular(AppSpace.fieldRadius),
        child: InputDecorator(
          isEmpty: v == null,
          decoration: InputDecoration(
            enabled: enabled,
            labelText: label,
            hintText: hint ?? 'Pick',
            errorText: errorText,
            contentPadding: EdgeInsets.fromLTRB(AppSpace.md, hasSub ? 5 : 14, 0, hasSub ? 5 : 14),
            suffixIconConstraints: const BoxConstraints(minHeight: 44, minWidth: 32),
            suffixIcon: v == null
                ? Padding(padding: const EdgeInsets.only(right: AppSpace.sm), child: icon)
                : Row(mainAxisSize: MainAxisSize.min, children: [
                    if (canOpen) small(Icons.open_in_new, 'Open ${target.label}', () => _open(context)),
                    if (onClear != null) small(Icons.close, 'Clear', onClear!),
                    if (!canOpen && onClear == null) Padding(padding: const EdgeInsets.only(right: AppSpace.sm), child: icon),
                  ]),
          ),
          child: v == null
              ? null
              : Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                  Text(v, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppText.num.copyWith(fontSize: 15, color: AppColors.text)),
                  if (hasSub)
                    Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: AppText.label.copyWith(fontSize: 11)),
                ]),
        ),
      ),
    );
  }
}

/// Full-height search sheet: query field, matches, suggestions and "+ Create a new …".
class _LinkSearchSheet extends StatefulWidget {
  final LinkField field;
  const _LinkSearchSheet({required this.field});

  @override
  State<_LinkSearchSheet> createState() => _LinkSearchSheetState();
}

class _LinkSearchSheetState extends State<_LinkSearchSheet> {
  final _query = TextEditingController();
  bool _busy = false;

  LinkTarget get _t => widget.field.target;

  /// Phone contacts (people fields only); null where the app has none (tests).
  ContactsController? _contacts(BuildContext context, {bool listen = true}) {
    if (_t != LinkTarget.person) return null;
    try {
      return Provider.of<ContactsController>(context, listen: listen);
    } on ProviderNotFoundException {
      return null;
    }
  }

  @override
  void initState() {
    super.initState();
    // Loads in the background if contacts were allowed before; never asks here.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _contacts(context, listen: false)?.ensureLoaded();
    });
    // Back from the settings page (contacts allowed there): load without a re-open.
    _life = AppLifecycleListener(onResume: () {
      if (mounted) _contacts(context, listen: false)?.ensureLoaded();
    });
  }

  late final AppLifecycleListener _life;

  /// A contact becomes the existing person with that number (or name), else a new
  /// person saved with the entry. The rest of the address book is never stored.
  Future<void> _pickContact(PhoneContact c) async {
    setState(() => _busy = true);
    try {
      final ref = await context.read<AppController>().personFromContact(c.name, c.phone);
      if (mounted) _pick(LinkOption(id: ref.id, title: ref.name, phone: ref.phone));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    _life.dispose();
    _query.dispose();
    super.dispose();
  }

  void _pick(LinkOption o) => Navigator.of(context).pop(o);

  /// "+ Create a new …": the field's override, else the master editor (or, for people,
  /// the typed name as a new person, saved with the entry).
  Future<void> _create() async {
    final typed = _query.text.trim();
    final custom = widget.field.onCreate;
    final mt = _t.masterType;
    LinkOption? created;
    if (custom != null) {
      final name = await custom(typed);
      if (name != null) created = LinkOption(title: name);
    } else if (mt != null) {
      final suggested = Categories.suggestions.where((s) => s.$1.toLowerCase() == typed.toLowerCase()).firstOrNull;
      final c = await showMasterEditor(context, type: mt, initialName: typed, initialKind: suggested?.$2 ?? Need.need);
      if (c != null) created = LinkOption(id: c.id, title: c.name);
    } else {
      final name = typed.isNotEmpty ? typed : await _askName();
      if (name != null && name.isNotEmpty) created = LinkOption(title: name);
    }
    if (created != null && mounted) _pick(created);
  }

  Future<String?> _askName() {
    var text = '';
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('New ${_t.label.toLowerCase()}'),
        content: TextField(
          autofocus: true,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(labelText: 'Name'),
          onChanged: (v) => text = v,
          onSubmitted: (v) => Navigator.pop(ctx, v.trim()),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(ctx, text.trim()), child: const Text('Add')),
        ],
      ),
    );
  }

  /// One tap on a suggestion creates the record with its defaults and selects it.
  Future<void> _createSuggested(String name) async {
    final app = context.read<AppController>();
    final mt = _t.masterType!;
    final kind = Categories.suggestions.where((s) => s.$1 == name).firstOrNull?.$2 ?? Need.want;
    setState(() => _busy = true);
    try {
      final c = await app.addCategory(name, kind, type: mt);
      if (mounted) _pick(LinkOption(id: c.id, title: c.name));
    } on DuplicateCategoryError catch (e) {
      if (mounted) toast(context, e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _runAction(LinkAction a) async {
    final done = await a.run();
    if (done && mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppController>();
    final q = _query.text.trim();
    final options = app.linkOptions(_t, query: q);
    final lower = q.toLowerCase();
    final suggestions = [
      for (final s in app.linkSuggestions(_t))
        if (lower.isEmpty || s.toLowerCase().contains(lower)) s,
    ];
    final showSuggestions = suggestions.isNotEmpty && (options.isEmpty || (q.isEmpty && options.length < 3));
    final canCreate = q.isEmpty || !app.linkExists(_t, q);
    final selected = widget.field.value;
    final isPerson = _t == LinkTarget.person;
    final contacts = _contacts(context);
    final fromContacts = contacts?.search(q, app.people) ?? const <PhoneContact>[];

    return FractionallySizedBox(
      heightFactor: 0.9,
      child: Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(AppSpace.xl, 0, AppSpace.sm, AppSpace.sm),
            child: Row(children: [
              Expanded(child: Text('Select ${_t.label.toLowerCase()}', style: AppText.cardTitle)),
              IconButton(
                tooltip: 'Close',
                icon: Icon(Icons.close, color: AppColors.textSoft),
                onPressed: () => Navigator.of(context).pop(),
              ),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpace.lg),
            child: TextField(
              controller: _query,
              autofocus: true,
              textCapitalization: isPerson ? TextCapitalization.words : TextCapitalization.sentences,
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                hintText: 'Search or type a new name',
                prefixIcon: Icon(Icons.search, size: 20, color: AppColors.muted),
              ),
              onChanged: (_) => setState(() {}),
              onSubmitted: (_) {
                if (options.isNotEmpty) {
                  _pick(options.first);
                } else if (canCreate && q.isNotEmpty) {
                  _create();
                }
              },
            ),
          ),
          const SizedBox(height: AppSpace.sm),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.only(bottom: AppSpace.xl),
              children: [
                for (final a in widget.field.actions)
                  ListTile(
                    leading: Icon(a.icon, color: AppColors.accent),
                    title: Text(a.label, style: AppText.rowLabel.copyWith(color: AppColors.accent)),
                    onTap: _busy ? null : () => _runAction(a),
                  ),
                if (options.isEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(AppSpace.xl, AppSpace.md, AppSpace.xl, AppSpace.sm),
                    child: Text(
                      q.isEmpty ? 'No ${_t.label.toLowerCase()} yet.' : 'No ${_t.label.toLowerCase()} matches “$q”.',
                      style: AppText.small,
                    ),
                  ),
                for (final o in options)
                  ListTile(
                    leading: isPerson ? Avatar(Person(name: o.title).initials) : null,
                    title: Text(o.title, style: AppText.rowLabel.copyWith(color: AppColors.text)),
                    subtitle: o.subtitle.isEmpty ? null : Text(o.subtitle, style: AppText.label),
                    trailing: o.title == selected ? Icon(Icons.check, color: AppColors.accent) : null,
                    onTap: _busy ? null : () => _pick(o),
                  ),
                if (fromContacts.isNotEmpty) ...[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(AppSpace.lg, AppSpace.md, AppSpace.lg, AppSpace.xs),
                    child: Text('FROM CONTACTS', style: AppText.label.copyWith(fontWeight: FontWeight.w700, letterSpacing: .4)),
                  ),
                  for (final c in fromContacts)
                    ListTile(
                      leading: CircleAvatar(backgroundColor: AppColors.surfaceHigh, child: Icon(Icons.person_outline, color: AppColors.textSoft)),
                      title: Text(c.name, style: AppText.rowLabel.copyWith(color: AppColors.text)),
                      subtitle: Text(c.phone, style: AppText.label),
                      trailing: Text('Add', style: AppText.label.copyWith(color: AppColors.accent, fontWeight: FontWeight.w600)),
                      onTap: _busy ? null : () => _pickContact(c),
                    ),
                ],
                if (contacts != null && contacts.status == ContactsStatus.denied)
                  ListTile(
                    leading: Icon(Icons.contacts_outlined, color: AppColors.accent),
                    title: Text(contacts.refused ? 'Contacts are off · open settings to allow' : 'Allow contacts to search them here',
                        style: AppText.rowLabel.copyWith(color: AppColors.accent)),
                    subtitle: Text(contacts.refused ? 'Permissions → Contacts → Allow, then come back' : 'Only the person you pick is saved',
                        style: AppText.label),
                    onTap: _busy ? null : contacts.allow,
                  ),
                if (contacts != null && contacts.status == ContactsStatus.loading)
                  Padding(
                    padding: const EdgeInsets.all(AppSpace.md),
                    child: Text('Loading contacts…', style: AppText.small, textAlign: TextAlign.center),
                  ),
                if (showSuggestions)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(AppSpace.lg, AppSpace.md, AppSpace.lg, AppSpace.sm),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('Suggestions · tap to create', style: AppText.label),
                      const SizedBox(height: AppSpace.xs),
                      Wrap(spacing: AppSpace.sm, runSpacing: AppSpace.xs, children: [
                        for (final s in suggestions)
                          ActionChip(
                            avatar: Icon(Icons.add, size: 18, color: AppColors.accent),
                            label: Text(s),
                            tooltip: 'Create $s',
                            materialTapTargetSize: MaterialTapTargetSize.padded,
                            backgroundColor: AppColors.surfaceHigh,
                            side: BorderSide(color: AppColors.outline),
                            labelStyle: AppText.small.copyWith(color: AppColors.text),
                            onPressed: _busy ? null : () => _createSuggested(s),
                          ),
                      ]),
                    ]),
                  ),
                if (canCreate)
                  DecoratedBox(
                    decoration: BoxDecoration(border: Border(top: BorderSide(color: AppColors.hairline))),
                    child: ListTile(
                      leading: isPerson ? Icon(Icons.person_add_alt, color: AppColors.accent) : null,
                      title: Text(
                        '+ Create a new ${_t.label}',
                        style: AppText.rowLabel.copyWith(color: AppColors.accent, fontWeight: FontWeight.w600),
                      ),
                      subtitle: q.isEmpty
                          ? null
                          : Text(isPerson ? '“$q” · added when you save' : '“$q”', style: AppText.label),
                      onTap: _busy ? null : _create,
                    ),
                  ),
              ],
            ),
          ),
        ]),
      ),
    );
  }
}
