import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../controllers/app_controller.dart';
import '../../controllers/link_options.dart';
import '../../controllers/pay_controller.dart';
import '../../controllers/quick_entry_controller.dart' show PersonRef;
import '../../core/format.dart';
import '../../core/theme.dart';
import 'amount_field.dart';
import 'common.dart';
import 'link_field.dart';

/// Who shares a payment: Equal or Custom, one row per person, "+ Add person".
/// Your share stays an expense; the others' shares become "owes you".
/// Used by Pay & log and by "Split this expense" on a saved expense.
class SplitEditor extends StatelessWidget {
  final SplitDraft draft;
  final int? totalPaise;
  final String category;
  final VoidCallback onChanged;

  const SplitEditor({super.key, required this.draft, required this.totalPaise, required this.category, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppController>();
    final s = draft.shares(totalPaise);
    final owed = draft.owedFor(totalPaise);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SegmentedButton<bool>(
        style: segmentedStyle,
        showSelectedIcon: false,
        segments: const [ButtonSegment(value: false, label: Text('Equal')), ButtonSegment(value: true, label: Text('Custom'))],
        selected: {draft.custom},
        onSelectionChanged: (v) {
          draft.custom = v.first;
          onChanged();
        },
      ),
      const SizedBox(height: AppSpace.sm),
      _ShareRow(
        initials: 'You',
        mine: true,
        title: 'You',
        subtitle: 'Expense · $category',
        amount: draft.custom ? null : s.mine,
        text: draft.customText[0],
        onText: (t) {
          draft.customText[0] = t;
          onChanged();
        },
      ),
      for (var i = 0; i < draft.people.length; i++)
        _ShareRow(
          key: ValueKey('share-${draft.people[i].name}'),
          initials: initialsOf(draft.people[i].name),
          title: draft.people[i].name,
          subtitle: _owesLine(app, draft.people[i], i < s.others.length ? s.others[i] : 0),
          amount: draft.custom ? null : (i < s.others.length ? s.others[i] : 0),
          text: draft.customText[i + 1],
          onText: (t) {
            draft.customText[i + 1] = t;
            onChanged();
          },
          onRemove: () {
            draft.removeAt(i);
            onChanged();
          },
        ),
      const SizedBox(height: AppSpace.sm),
      LinkField(
        target: LinkTarget.person,
        value: null,
        hint: 'Add person',
        onSelected: (o) {
          draft.add(PersonRef(id: o.id, name: o.title, phone: o.phone ?? (o.id == null ? null : app.personById(o.id)?.phone)));
          onChanged();
        },
      ),
      const SizedBox(height: AppSpace.md),
      Container(
        padding: const EdgeInsets.all(AppSpace.md),
        decoration: BoxDecoration(color: AppColors.bg, borderRadius: BorderRadius.circular(AppSpace.fieldRadius)),
        child: s.error != null
            ? Text(s.error!, style: AppText.small.copyWith(color: AppColors.expense))
            : Text(
                'Your expense ${inr(s.mine)} · ${draft.people.length == 1 ? draft.people.first.name : 'others'} owe you ${inr(owed)}',
                style: AppText.small.copyWith(color: AppColors.textSoft)),
      ),
    ]);
  }

  static String _owesLine(AppController app, PersonRef p, int share) {
    if (p.id == null) return 'New person · owes ${inr(share)}';
    final now = app.owesYouNow(p.id);
    return now > 0 ? 'Owes ${inr(now)} → ${inr(now + share)}' : 'Owes ${inr(share)}';
  }
}

String initialsOf(String name) {
  final parts = name.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
  return parts.take(2).map((w) => w[0].toUpperCase()).join();
}

class _ShareRow extends StatelessWidget {
  final String initials, title, subtitle, text;
  final bool mine;
  final int? amount; // null = custom (editable)
  final ValueChanged<String> onText;
  final VoidCallback? onRemove;

  const _ShareRow({
    super.key,
    required this.initials,
    required this.title,
    required this.subtitle,
    required this.amount,
    required this.text,
    required this.onText,
    this.mine = false,
    this.onRemove,
  });

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpace.xs),
        child: Row(children: [
          CircleAvatar(
            radius: 16,
            backgroundColor: mine ? AppColors.primary : AppColors.avatarBg,
            child: Text(initials, style: AppText.small.copyWith(color: mine ? AppColors.onPrimary : AppColors.avatarText, fontWeight: FontWeight.w700)),
          ),
          const SizedBox(width: AppSpace.md),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: AppText.body.copyWith(color: AppColors.text), overflow: TextOverflow.ellipsis),
              Text(subtitle, style: AppText.small, overflow: TextOverflow.ellipsis),
            ]),
          ),
          if (amount != null)
            Text(inr(amount!), style: AppText.num)
          else
            SizedBox(width: 110, child: AmountField(initial: text, onChanged: onText)),
          if (onRemove != null)
            IconButton(tooltip: 'Remove $title', icon: Icon(Icons.close, size: 18, color: AppColors.muted), onPressed: onRemove)
          else
            const SizedBox(width: 48),
        ]),
      );
}
