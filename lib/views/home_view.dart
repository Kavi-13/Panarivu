import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../controllers/app_controller.dart';
import '../controllers/reconcile_controller.dart';
import '../controllers/backup_controller.dart';
import '../controllers/nav_controller.dart';
import '../controllers/view_models.dart';
import '../core/format.dart';
import '../core/theme.dart';
import '../models/month_headline.dart';
import 'bank_mail_settings_view.dart';
import 'bulk_entry_view.dart';
import 'app_menu.dart';
import 'settings_view.dart';
import 'expense_sheet.dart';
import 'pay_view.dart';
import 'quick_entry_view.dart';
import 'reconcile_view.dart';
import 'widgets/common.dart';
import 'widgets/goal_card.dart';
import 'goals_view.dart';
import 'widgets/copy_limits_button.dart';
import 'widgets/day_calendar.dart';
import 'widgets/month_bar.dart';

/// Home: safe-to-spend, month tiles, daily calendar, budgets, investments, people.
class HomeView extends StatelessWidget {
  const HomeView({super.key});

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppController>();
    final s = app.summary;
    return Scaffold(
      drawer: const AppMenu(),
      appBar: MonthAppBar(menu: true, menuDot: context.watch<ReconcileController?>()?.menuDot ?? false, actions: [
        IconButton(
          tooltip: 'Bulk entry',
          icon: const Icon(Icons.event_repeat),
          onPressed: () => openBulkEntry(context),
        ),
      ]),
      floatingActionButton: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.end, children: [
        FloatingActionButton.extended(
          heroTag: 'add',
          tooltip: 'Quick entry for today',
          onPressed: () => showQuickEntry(context, app.today),
          backgroundColor: AppColors.surface,
          foregroundColor: AppColors.primary,
          icon: const Icon(Icons.add),
          label: const Text('Add entry'),
        ),
        const SizedBox(height: AppSpace.md),
        FloatingActionButton.extended(
          heroTag: 'pay',
          tooltip: 'Scan a UPI QR, pay and log it',
          onPressed: () => openPay(context),
          icon: const Icon(Icons.qr_code_scanner),
          label: const Text('Scan & pay'),
        ),
      ]),
      body: ScreenList(
        onRefresh: app.load,
        children: [
          const _Hero(),
          const _PendingPayments(),
          const _MailCue(),
          const _BackupNudge(),
          PairRow(
            StatTile(label: 'Income', value: inr(s.income), valueColor: AppColors.income),
            StatTile(label: 'Spent', value: inr(s.spent), valueColor: AppColors.expense),
          ),
          if (app.suggestMonthlySalary)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () => openBulkEntry(context),
                icon: const Icon(Icons.event_repeat, size: 20),
                label: const Text('Add monthly salary'),
              ),
            ),
          PairRow(
            StatTile(label: 'Invested', value: inr(s.invested), valueColor: AppColors.invest),
            StatTile(
              label: 'Left',
              value: inr(s.left),
              valueColor: app.leftLevel?.color,
              caption: s.income > 0 ? '${pctFine(s.left / s.income)} of income' : 'Add income to see it',
            ),
          ),
          AppCard(
            padding: const EdgeInsets.fromLTRB(AppSpace.md, AppSpace.lg, AppSpace.md, 14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: AppSpace.xs),
                child: CardTitle('Daily spend',
                    trailing: Text('${s.loggedDayCount} of ${s.lastLoggableDay} days logged', style: AppText.small)),
              ),
              const SizedBox(height: AppSpace.md),
              DayCalendar(summary: s, onDay: (d) => showQuickEntry(context, d)),
              const SizedBox(height: AppSpace.md),
              Padding(
                padding: EdgeInsets.symmetric(horizontal: AppSpace.xs),
                child: Legend([
                  ('Missed, tap to add', AppColors.expense),
                  ('Today', AppColors.accent),
                  ('No-spend day (₹0)', AppColors.income),
                ]),
              ),
            ]),
          ),
          const _BudgetCard(),
          for (final p in app.homeGoals) GoalCard(p, highlight: true, onTap: () => openGoals(context)),
          const _InvestCard(),
          PairRow(
            StatTile(
              label: 'Others owe you',
              value: inr(app.ledger.totalOwedToYou),
              valueColor: AppColors.receivable,
              caption: 'Receivable · ${_people(app.ledger.peopleOwingYou)}',
              onTap: () => _openPeople(context),
            ),
            StatTile(
              label: 'You owe',
              value: inr(app.ledger.totalYouOwe),
              valueColor: AppColors.warn,
              caption: 'Payable · ${_people(app.ledger.peopleYouOwe)}',
              onTap: () => _openPeople(context),
            ),
          ),
          Padding(
            padding: EdgeInsets.symmetric(horizontal: AppSpace.xs),
            child: Row(children: [
              Icon(Icons.smartphone, size: 16, color: AppColors.muted),
              SizedBox(width: AppSpace.sm),
              Expanded(child: Text('Saved on this phone · Google Sheets sync coming next', style: AppText.label)),
            ]),
          ),
        ],
      ),
    );
  }

  static String _people(int n) => n == 1 ? '1 person' : '$n people';


  static void _openPeople(BuildContext context) => context.read<NavController>().go(AppTab.people);
}

/// Small reminder to download a backup: never backed up, or not for 2 weeks.
/// "Later" hides it for a week. Renders nothing otherwise.
class _BackupNudge extends StatelessWidget {
  const _BackupNudge();

  @override
  Widget build(BuildContext context) {
    final backup = context.watch<BackupController?>();
    if (backup == null || !backup.showNudge) return const SizedBox.shrink();
    final days = backup.daysSinceBackup;
    return AppCard(
      padding: const EdgeInsets.fromLTRB(AppSpace.lg, AppSpace.md, AppSpace.xs, AppSpace.xs),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(Icons.cloud_download_outlined, size: 20, color: AppColors.primary),
          const SizedBox(width: AppSpace.md),
          Expanded(
            child: Text(
              days == null
                  ? 'Your data lives only on this phone. Download a backup so a lost phone doesn\'t lose it.'
                  : 'Last backup was $days days ago. Download a fresh one.',
              style: AppText.body,
            ),
          ),
        ]),
        Row(mainAxisAlignment: MainAxisAlignment.end, children: [
          TextButton(onPressed: backup.dismissNudge, child: const Text('Later')),
          TextButton(onPressed: () => downloadBackup(context, backup), child: const Text('Download backup')),
        ]),
      ]),
    );
  }
}

/// "Safe to spend ₹X per day" (or the month total when there is no per-day figure).
class _Hero extends StatelessWidget {
  const _Hero();

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppController>();
    final s = app.summary;
    final monthName = app.monthName;
    final h = app.headline;

    if (!app.hasBudget) {
      return AppCard(
        padding: const EdgeInsets.all(AppSpace.xl),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(s.isCurrentMonth ? 'Spent this month' : 'Spent in $monthName', style: AppText.small),
          const SizedBox(height: 2),
          Text(inr(s.spent), style: AppText.hero),
          Text(
            app.hasNoCategories
                ? 'Create your spending categories and set monthly limits to see how much is safe to spend each day.'
                : app.canCopyBudgets
                    ? 'No limits for $monthName yet. Set them to see how much is safe to spend each day.'
                    : 'Set budgets to see how much is safe to spend each day.',
            style: AppText.body,
          ),
          const SizedBox(height: AppSpace.sm),
          Wrap(spacing: AppSpace.sm, children: [
            if (app.canCopyBudgets && !app.hasNoCategories) const CopyLimitsButton(),
            TextButton(
              onPressed: () => context.read<NavController>().go(AppTab.budgets),
              style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: AppSpace.sm)),
              child: Text(app.hasNoCategories ? 'Create categories' : 'Set budgets'),
            ),
          ]),
        ]),
      );
    }

    final status = app.budgetStatus;
    final over = status == BudgetStatus.over;
    return AppCard(
      padding: const EdgeInsets.all(AppSpace.xl),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        // Spec M7 (Q1): the same headline as Insights, so both screens agree.
        if (h.kind == HeadlineKind.perDay) ...[
          Text('Safe to spend', style: AppText.small),
          const SizedBox(height: 2),
          Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
            Flexible(child: FittedBox(fit: BoxFit.scaleDown, child: Text(inr(h.perDayPaise), style: AppText.hero.copyWith(color: h.tone?.color)))),
            const SizedBox(width: 6),
            Text('per day', style: AppText.body.copyWith(fontSize: 16, color: AppColors.muted)),
          ]),
          Text('for the ${s.daysLeft} ${s.daysLeft == 1 ? 'day' : 'days'} left in $monthName · ${app.headlineSubline!.toLowerCase()}',
              style: AppText.body),
        ] else ...[
          Text(s.isCurrentMonth ? 'Safe to spend' : 'Spent in $monthName', style: AppText.small),
          const SizedBox(height: 2),
          Text(app.headlineText, style: AppText.cardTitle.copyWith(fontSize: 20, height: 1.3, color: h.tone?.color)),
          if (app.headlineSubline != null) Text(app.headlineSubline!, style: AppText.body),
        ],
        const SizedBox(height: 18),
        ThinBar(ratio: app.budgetRatio, color: status.color, height: 8),
        const SizedBox(height: AppSpace.sm),
        Row(children: [
          Expanded(child: Text('${inr(s.spent)} spent', style: AppText.body.copyWith(fontSize: 13))),
          const SizedBox(width: AppSpace.sm),
          Flexible(
            child: Text(
              over ? '${inr(-s.budgetLeft)} over ${inr(s.limitTotal)}' : '${inr(s.budgetLeft)} left of ${inr(s.limitTotal)}',
              textAlign: TextAlign.right,
              style: AppText.body.copyWith(fontSize: 13, color: over ? AppColors.expense : AppColors.textSoft),
            ),
          ),
        ]),
        if (s.limitIsAuto) ...[
          const SizedBox(height: AppSpace.md),
          InkWell(
            onTap: () => context.read<NavController>().go(AppTab.budgets),
            child: Row(children: [
              Icon(Icons.auto_awesome_outlined, size: 16, color: AppColors.muted),
              const SizedBox(width: AppSpace.sm),
              Expanded(
                child: Text(
                  'Auto limit: income ${inr(s.plannedIncome)} minus investing and a 10% cash buffer. '
                  'Set budgets to use your own.',
                  style: AppText.label,
                ),
              ),
            ]),
          ),
        ],
      ]),
    );
  }
}

class _BudgetCard extends StatelessWidget {
  const _BudgetCard();

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppController>();
    final nav = context.read<NavController>();
    final lines = app.budgetedLines;
    final link = TextButton(
      onPressed: () => nav.go(AppTab.budgets),
      child: Text(app.hasNoCategories ? 'Create categories' : (lines.isEmpty ? 'Set limits' : 'Edit limits')),
    );
    return AppCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        CardTitle('Budget-wise spent', trailing: link),
        const SizedBox(height: AppSpace.xs),
        if (lines.isNotEmpty)
          Gap([
            for (final l in lines) ProgressRow.budget(l),
          ])
        else if (app.summary.spentByCategory.isEmpty)
          EmptyNote(app.hasNoCategories
              ? 'No categories yet. Create your own in Budgets.'
              : (app.summary.isCurrentMonth ? 'Nothing spent yet this month' : 'Nothing spent in ${app.monthName}'))
        else
          Gap(gap: AppSpace.sm, [
            for (final MapEntry(key: c, value: v) in app.summary.spentByCategory.entries)
              Row(children: [
                Expanded(child: Text(c, style: AppText.body)),
                Text(inr(v), style: AppText.num.copyWith(color: AppColors.muted)),
              ]),
          ]),
      ]),
    );
  }
}

class _InvestCard extends StatelessWidget {
  const _InvestCard();

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppController>();
    final inv = app.investment;
    final streak = inv.streak;
    return AppCard(
      onTap: () => context.read<NavController>().go(AppTab.invest),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        CardTitle('Investments', trailing: Icon(Icons.chevron_right, color: AppColors.muted, size: 20)),
        const SizedBox(height: 10),
        Row(children: [
          Text('This month', style: AppText.body),
          const SizedBox(width: AppSpace.sm),
          Expanded(
            child: Text.rich(
              TextSpan(children: [
                TextSpan(text: inr(inv.thisMonth), style: const TextStyle(fontWeight: FontWeight.w600)),
                TextSpan(
                  text: app.investGoal > 0 ? ' of ${inr(app.investGoal)} goal' : ' · no goal set',
                  style: TextStyle(color: AppColors.muted),
                ),
              ]),
              textAlign: TextAlign.right,
              style: AppText.num,
            ),
          ),
        ]),
        if (app.investGoal > 0) ...[
          const SizedBox(height: 6),
          ThinBar(ratio: app.investGoalRatio, color: AppColors.invest),
        ],
        const SizedBox(height: 10),
        Row(children: [
          Expanded(child: Text('Total put in: ${inr(inv.total)}', style: AppText.small)),
          Text(streak == 0 ? 'No streak yet' : (streak == 1 ? '1 month' : '$streak months in a row'), style: AppText.small),
        ]),
      ]),
    );
  }
}

/// Bank mail needs the user: Gmail lost its connection, or a repayment to check.
class _MailCue extends StatelessWidget {
  const _MailCue();

  @override
  Widget build(BuildContext context) {
    final rc = context.watch<ReconcileController?>();
    if (rc == null) return const SizedBox.shrink();
    final String title, body, action;
    final void Function(BuildContext) open;
    final IconData icon;
    if (rc.needsReconnect) {
      (title, body, action, open, icon) = (
        'Gmail is not connected',
        "Bank mail can't confirm payments or spot repayments until you connect again.",
        'Reconnect',
        openBankMailSettings,
        Icons.link_off,
      );
    } else if (rc.paidBackHomeLine case final line?) {
      (title, body, action, open, icon) = ('Paid you back?', line, 'Check', openReconcile, Icons.call_received);
    } else {
      return const SizedBox.shrink();
    }
    return AppCard(
      highlight: true,
      child: Row(children: [
        Icon(icon, color: AppColors.warn),
        const SizedBox(width: AppSpace.sm),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: AppText.cardTitle),
            Text(body, style: AppText.small),
          ]),
        ),
        TextButton(onPressed: () => open(context), child: Text(action)),
      ]),
    );
  }
}

/// Payments the UPI app gave no clear answer for: confirm or drop each.
class _PendingPayments extends StatelessWidget {
  const _PendingPayments();

  @override
  Widget build(BuildContext context) {
    final pending = context.watch<AppController>().pendingPayments;
    if (pending.isEmpty) return const SizedBox.shrink();
    return AppCard(
      highlight: true,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Icon(Icons.schedule, color: AppColors.warn),
          const SizedBox(width: AppSpace.sm),
          Expanded(child: Text('${pending.length} ${pending.length == 1 ? 'payment needs' : 'payments need'} confirming', style: AppText.cardTitle)),
          if (context.watch<ReconcileController?>() != null)
            TextButton(onPressed: () => openReconcile(context), child: const Text('Reconcile')),
        ]),
        for (final e in pending.take(3))
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text('${e.payee ?? e.category} · ${inr(context.read<AppController>().originalTotalOf(e))}'),
            subtitle: Text('${dayShort.format(fromDayKey(e.day))} · did it go through?'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => showExpenseSheet(context, e),
          ),
      ]),
    );
  }
}
