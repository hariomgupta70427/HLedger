import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../core/icons.dart';
import '../../core/format/money.dart';
import '../../core/theme/app_theme.dart';
import '../../providers/app_provider.dart';
import '../../services/appearance.dart';
import '../../services/firebase/auth_service.dart';
import '../../services/insights_engine.dart';
import '../../services/notification_capture.dart';
import '../../shared/charts/day_tank.dart';
import '../../shared/charts/pace_chart.dart';
import '../../shared/widgets/entry_row.dart';
import '../../shared/widgets/ui.dart';
import '../account/account_screen.dart';
import '../brief/brief_screen.dart';
import '../detection/detection_screen.dart';
import '../detection/inbox_screen.dart';
import '../entry/entry_sheet.dart';
import '../insights/spend_alert_tile.dart';
import '../tasks/tasks_screen.dart';
import 'app_shell.dart';
import 'budget_sheet.dart';
import 'dock.dart';

const _gutter = 16.0;

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<AppProvider>();

    return RefreshIndicator(
      onRefresh: provider.refresh,
      color: AppColors.accent,
      backgroundColor: AppColors.surface,
      child: ListenableBuilder(
        listenable: Appearance.instance,
        builder: (context, _) => ListView(
          padding: EdgeInsets.only(bottom: Dock.clearance(context)),
          children: [
            _Header(provider: provider),
            Arrive(
              order: 0,
              child: _Today(
                insights: provider.insights,
                loading: provider.isLoadingTransactions,
              ),
            ),
            if (provider.pendingReviewCount > 0)
              _ReviewStrip(provider: provider),
            const _DetectionPrompt(),
            for (final (index, part) in Appearance.instance.shown.indexed)
              if (_part(context, part, provider) case final section?)
                Arrive(key: ValueKey(part), order: index + 1, child: section),
          ],
        ),
      ),
    );
  }

  /// Null when a part has nothing to say today.
  Widget? _part(BuildContext context, HomePart part, AppProvider provider) {
    final i = provider.insights;
    switch (part) {
      case HomePart.brief:
        return Padding(
          padding: const EdgeInsets.only(top: 12),
          child: _BriefStrip(provider: provider),
        );
      case HomePart.alerts:
        return i.alerts.isEmpty ? null : _Alerts(alerts: i.alerts);
      case HomePart.upcoming:
        return i.upcoming.isEmpty ? null : _Upcoming(insights: i);
      case HomePart.tasks:
        final open = provider.tasks.where((t) => !t.completed).toList()
          ..sort(TasksScreen.order);
        if (open.isEmpty) return null;
        return _Section(
          title: 'Next to do',
          action: open.length > 3 ? 'All ${open.length}' : 'Tasks',
          onAction: () => ShellScope.go(context, AppTab.tasks),
          child: Panel(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Column(
              children: [
                for (final t in open.take(3))
                  TaskRow(t, provider: provider, inset: 16),
              ],
            ),
          ),
        );
      case HomePart.pace:
        // One day of entries has no pace to draw yet.
        if (provider.transactions.isEmpty || !i.coversYesterday) return null;
        return _Section(
          title: 'Everyday pace',
          note: _paceNote(i.everyday),
          action: 'Insights',
          onAction: () => ShellScope.go(context, AppTab.insights),
          child: Panel(child: PaceChart(insights: i)),
        );
      case HomePart.latest:
        return _Recent(provider: provider);
    }
  }

  static String _paceNote(EverydaySpend e) {
    final before = e.lastByNow;
    final gap = before == null ? 0.0 : e.total - before;
    return [
      if (before == null)
        'Your running total for the month.'
      else if (gap.abs() < 1)
        'Level with this day last month.'
      else
        '${Money.rupees(gap.abs())} ${gap > 0 ? 'more' : 'less'} than by this '
            'day last month.',
      if (e.fixed > 0) 'Fixed bills of ${Money.rupees(e.fixed)} are left out.',
    ].join(' ');
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.provider});

  final AppProvider provider;

  static String _greeting(DateTime now) => switch (now.hour) {
    < 5 => 'Late night',
    < 12 => 'Good morning',
    < 17 => 'Good afternoon',
    _ => 'Good evening',
  };

  @override
  Widget build(BuildContext context) {
    final waiting = provider.pendingReviewCount;
    final name = AuthService.firstName;
    return Padding(
      padding: const EdgeInsets.fromLTRB(_gutter + 6, 10, 8, 14),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${_greeting(provider.now)}'
                  '${name == null ? '' : ', $name'}',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: AppType.title.copyWith(fontSize: 22),
                ),
                Text(
                  DateFormat('EEEE, d MMMM').format(provider.now),
                  style: AppType.note,
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: waiting == 0
                ? 'Review inbox'
                : 'Review inbox, $waiting waiting',
            onPressed: () => InboxScreen.open(context),
            // The card below already says how many are waiting.
            icon: const Icon(AppIcons.inbox, size: 25),
          ),
          IconButton(
            tooltip: 'Account and settings',
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const AccountScreen()),
            ),
            icon: const Icon(AppIcons.settings, size: 25),
          ),
        ],
      ),
    );
  }
}

/// The one number the app is for: what today can still cost.
class _Today extends StatelessWidget {
  const _Today({required this.insights, required this.loading});

  final LedgerInsights insights;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final i = insights;
    final safe = i.safeToSpend;
    final allowance = i.allowanceToday ?? 0;
    final over = safe != null && safe < 0;
    final left = (i.budget ?? 0) - i.monthSpent;

    final String caption;
    if (loading) {
      caption = 'Opening your ledger';
    } else if (safe == null) {
      caption = 'Spent today';
    } else if (over && allowance == 0) {
      caption = 'Spent today, month is over budget';
    } else {
      caption = over ? 'Over for today' : 'Yours to spend today';
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: _gutter),
      child: Column(
        children: [
          DayTank(
            amount: safe == null || (over && allowance == 0)
                ? i.spentToday
                : safe.abs(),
            caption: caption,
            // Without a budget there is nothing to drain, so it stays full.
            level: safe == null
                ? 1
                : allowance <= 0
                ? 0
                : (safe / allowance).clamp(0.0, 1.0),
            isOver: over,
            onTap: () => BudgetSheet.open(context),
            facts: safe == null
                ? [
                    ('Spent this month', Money.rupees(i.monthSpent)),
                    ('Received', Money.rupees(i.monthReceived)),
                  ]
                : [
                    ('Spent today', Money.rupees(i.spentToday)),
                    (
                      left >= 0 ? 'Left this month' : 'Over budget',
                      Money.rupees(left.abs()),
                    ),
                    i.upcoming.isEmpty
                        ? ('Days to go', '${i.daysLeft}')
                        : ('Bills to come', Money.rupees(i.upcomingTotal)),
                  ],
            trialLimit: safe == null || safe < 50 ? 0 : safe * 1.5,
            trial: (spend) => _trial(i, spend),
            showHint: !Appearance.instance.triedTank,
            onTried: () => Appearance.instance.change(
              () => Appearance.instance.triedTank = true,
            ),
          ),
          if (safe == null)
            TextButton(
              onPressed: () => BudgetSheet.open(context),
              child: const Text('Set a monthly budget'),
            ),
        ],
      ),
    );
  }

  static TankTrial _trial(LedgerInsights i, double spend) {
    final left = i.safeToSpend! - spend;
    final tomorrow = i.tomorrowAfter(spend);
    return (
      left: left,
      caption: 'If you spend ${Money.rupees(spend)}',
      detail: tomorrow == null
          ? (left >= 0
                ? 'It is the last day, and the month still holds.'
                : 'It is the last day, so the month ends over budget.')
          : tomorrow <= 0
          ? 'Nothing would be left for the rest of the month.'
          : left >= 0
          ? 'left today. Tomorrow you would get ${Money.rupees(tomorrow)}.'
          : 'over for today. Tomorrow would shrink to '
                '${Money.rupees(tomorrow)}.',
    );
  }
}

/// Seven days of check-ins and the way into today's.
class _BriefStrip extends StatelessWidget {
  const _BriefStrip({required this.provider});

  final AppProvider provider;

  @override
  Widget build(BuildContext context) {
    final now = provider.now;
    final prefs = provider.preferences;
    final done = prefs.checkedIn(now);
    final streak = prefs.streak(now);

    bool checked(int back) =>
        prefs.checkedIn(DateTime(now.year, now.month, now.day - back));
    return Pressable(
      onTap: () => BriefScreen.open(context),
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: _gutter),
        padding: const EdgeInsets.fromLTRB(18, 15, 14, 15),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: AppShape.surfaceRadius,
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    done ? 'Day checked' : 'Today\'s brief',
                    style: AppType.bodyStrong,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    done
                        ? streak > 1
                              ? '$streak days in a row'
                              : 'Come back tomorrow'
                        : _hook(provider.insights),
                    style: AppType.note,
                  ),
                ],
              ),
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Row(
                  children: [
                    for (var back = 6; back >= 0; back--)
                      _dot(filled: checked(back)),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  '${[for (var b = 0; b < 7; b++)
                    if (checked(b)) b].length} '
                  'of 7 days',
                  style: AppType.note.copyWith(fontSize: 13),
                ),
              ],
            ),
            const SizedBox(width: 6),
            Icon(AppIcons.next, size: 18, color: AppColors.textSecondary),
          ],
        ),
      ),
    );
  }

  static String _hook(LedgerInsights i) {
    final bills = billsWithin(i, 7).length;
    return [
      i.coversYesterday
          ? 'Yesterday ${Money.rupees(i.spentYesterday)}'
          : 'A minute on where you stand',
      if (bills > 0) '$bills ${bills == 1 ? 'bill' : 'bills'} this week',
    ].join(', ');
  }

  Widget _dot({required bool filled}) => Container(
    width: 10,
    height: 15,
    margin: const EdgeInsets.only(left: 3),
    decoration: BoxDecoration(
      color: filled ? AppColors.accent : AppColors.drained,
      borderRadius: AppShape.leaf(5),
    ),
  );
}

class _ReviewStrip extends StatelessWidget {
  const _ReviewStrip({required this.provider});

  final AppProvider provider;

  @override
  Widget build(BuildContext context) {
    final first = provider.pendingReview.first;
    final more = provider.pendingReviewCount - 1;
    return _Section(
      title: 'Spotted for you',
      note: more == 0
          ? 'Is this right?'
          : 'Is this right? $more more ${more == 1 ? 'is' : 'are'} waiting.',
      action: 'Review all',
      onAction: () => InboxScreen.open(context),
      child: Panel(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
        child: Column(
          children: [
            EntryRow(first, onTap: () => EntrySheet.review(context, first)),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () {
                      provider.rejectPending(first.id);
                      showNote(
                        context,
                        'Ignored.',
                        action: 'Undo',
                        onAction: () => provider.restorePending(first),
                      );
                    },
                    child: const Text('Ignore'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: FilledButton(
                    onPressed: () {
                      Feel.done();
                      provider.confirmPending(first.id);
                    },
                    child: const Text('Add'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Appears only while no detection source is on.
class _DetectionPrompt extends StatefulWidget {
  const _DetectionPrompt();

  @override
  State<_DetectionPrompt> createState() => _DetectionPromptState();
}

class _DetectionPromptState extends State<_DetectionPrompt>
    with WidgetsBindingObserver {
  DetectionHealth? _health;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _check();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _check();
  }

  Future<void> _check() async {
    final health = await NotificationCapture.health();
    if (mounted) setState(() => _health = health);
  }

  @override
  Widget build(BuildContext context) {
    final health = _health;
    if (health == null || health.anySource) return const SizedBox.shrink();
    return _Section(
      title: 'Let the ledger fill itself',
      note:
          'Your bank texts you when you pay. Allow SMS once, in one tap, and '
          'each payment is offered to you here.',
      child: Align(
        alignment: Alignment.centerLeft,
        child: OutlinedButton(
          onPressed: () async {
            await DetectionScreen.turnOn(context);
            _check();
          },
          child: const Padding(
            padding: EdgeInsets.symmetric(horizontal: 18),
            child: Text('Turn it on'),
          ),
        ),
      ),
    );
  }
}

class _Alerts extends StatelessWidget {
  const _Alerts({required this.alerts});

  final List<SpendAlert> alerts;

  @override
  Widget build(BuildContext context) {
    return _Section(
      title: 'Worth a look',
      child: Panel(
        child: Column(
          children: [
            for (final (index, alert) in alerts.take(3).indexed) ...[
              if (index > 0) const Divider(height: 25),
              SpendAlertTile(alert),
            ],
          ],
        ),
      ),
    );
  }
}

class _Upcoming extends StatelessWidget {
  const _Upcoming({required this.insights});

  final LedgerInsights insights;

  @override
  Widget build(BuildContext context) {
    final i = insights;
    return Padding(
      padding: const EdgeInsets.only(top: 30),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: _gutter + 6),
            child: SectionHeading(
              'Coming up',
              note:
                  '${Money.rupees(i.upcomingTotal)} already set aside from '
                  'today\'s number.',
              action: 'All',
              onAction: () => ShellScope.go(context, AppTab.insights),
            ),
          ),
          const SizedBox(height: 14),
          SizedBox(
            height:
                132 * MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 1.4),
            child: ListView.separated(
              padding: const EdgeInsets.symmetric(horizontal: _gutter),
              scrollDirection: Axis.horizontal,
              itemCount: i.upcoming.length,
              separatorBuilder: (_, __) => const SizedBox(width: 8),
              itemBuilder: (_, index) => _bill(i.upcoming[index], i.now),
            ),
          ),
        ],
      ),
    );
  }

  Widget _bill(RecurringCharge charge, DateTime now) {
    final days = LedgerInsights.dayOf(
      charge.nextDate,
    ).difference(LedgerInsights.dayOf(now)).inDays;
    final when = switch (days) {
      < 0 => 'Expected ${DateFormat('d MMM').format(charge.nextDate)}',
      0 => 'Today',
      1 => 'Tomorrow',
      _ => 'In $days days',
    };
    return Container(
      width: 156,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: AppShape.leaf(AppShape.surface),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            when,
            maxLines: 1,
            style: AppType.note.copyWith(
              color: days <= 1 ? AppColors.accent : AppColors.textSecondary,
            ),
          ),
          const Spacer(),
          Text(Money.rupees(charge.amount), style: AppType.figure(22)),
          const SizedBox(height: 4),
          Text(
            charge.label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppType.note.copyWith(color: AppColors.textPrimary),
          ),
        ],
      ),
    );
  }
}

class _Recent extends StatelessWidget {
  const _Recent({required this.provider});

  final AppProvider provider;

  @override
  Widget build(BuildContext context) {
    final recent = provider.transactions.take(5).toList();
    if (recent.isEmpty && !provider.isLoadingTransactions) {
      return _Section(
        title: 'Start with one entry',
        note:
            'Add the last thing you paid for. Everything on this screen '
            'builds from there.',
        child: Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final category in const ['Food', 'Transport', 'Shopping'])
              ActionChip(
                shape: const StadiumBorder(),
                avatar: Icon(
                  categoryIcon(category),
                  size: 18,
                  color: AppColors.accent,
                ),
                label: Text(category, style: AppType.bodyStrong),
                backgroundColor: AppColors.surface,
                side: BorderSide.none,
                padding: const EdgeInsets.all(10),
                onPressed: () => EntrySheet.add(context, category: category),
              ),
          ],
        ),
      );
    }
    return _Section(
      title: 'Latest',
      action: 'Khaata',
      onAction: () => ShellScope.go(context, AppTab.khaata),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6),
        child: Column(
          children: [
            for (final t in recent)
              EntryRow(t, onTap: () => EntrySheet.edit(context, t)),
          ],
        ),
      ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({
    required this.title,
    required this.child,
    this.note,
    this.action,
    this.onAction,
  });

  final String title;
  final String? note;
  final String? action;
  final VoidCallback? onAction;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(_gutter, 30, _gutter, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: SectionHeading(
              title,
              note: note,
              action: action,
              onAction: onAction,
            ),
          ),
          // The action button already brings its own touch-target height.
          SizedBox(height: action != null && note == null ? 0 : 12),
          child,
        ],
      ),
    );
  }
}
