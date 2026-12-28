import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../core/icons.dart';
import '../../core/format/money.dart';
import '../../core/theme/app_theme.dart';
import '../../providers/app_provider.dart';
import '../../services/insights_engine.dart';
import '../../shared/charts/money_flow.dart';
import '../../shared/charts/money_map.dart';
import '../../shared/charts/month_bars.dart';
import '../../shared/charts/spend_calendar.dart';
import '../../shared/widgets/ui.dart';
import '../entry/entry_sheet.dart';
import '../home/dock.dart';
import 'category_screen.dart';
import 'share_bar.dart';
import 'span.dart';
import 'spend_alert_tile.dart';

/// What the ledger adds up to: where the month is heading, what repeats, and
/// which habits cost more than they look.
class InsightsScreen extends StatelessWidget {
  const InsightsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<AppProvider>();
    final i = provider.insights;

    if (provider.transactions.isEmpty) {
      return ListView(
        children: [
          EmptyNote(
            title: 'Insights come from your entries',
            body:
                'After about a week you will see a month-end forecast. After '
                'a few months, subscriptions and price rises find themselves.',
            action: 'Add an entry',
            onAction: () => EntrySheet.add(context),
          ),
        ],
      );
    }

    return ListView(
      padding: EdgeInsets.fromLTRB(16, 14, 16, Dock.clearance(context)),
      children: [
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: 6),
          child: PageTitle('Insights'),
        ),
        const SizedBox(height: 20),
        _Forecast(insights: i),
        if (i.categories.isNotEmpty) ...[
          const SizedBox(height: 34),
          const _Head(
            'How the money moved',
            note: 'Touch a stream to follow it.',
          ),
          Panel(
            child: MoneyFlow(
              received: i.monthReceived,
              categories: i.categories,
              onOpen: (category) => CategoryScreen.open(context, category),
            ),
          ),
        ],
        if (i.alerts.isNotEmpty) ...[
          const SizedBox(height: 34),
          const _Head('Worth a look'),
          Panel(
            child: Column(
              children: [
                for (final (index, alert) in i.alerts.indexed) ...[
                  if (index > 0) const Divider(height: 25),
                  SpendAlertTile(alert),
                ],
              ],
            ),
          ),
        ],
        if (i.everyday.categories.isNotEmpty) ...[
          const SizedBox(height: 34),
          _Head(
            'Where everyday money went',
            note: [
              '${Money.rupees(i.everyday.total)} this month.',
              if (i.everyday.fixed > 0)
                'Fixed bills of ${Money.rupees(i.everyday.fixed)} are not '
                    'shown.',
            ].join(' '),
          ),
          MoneyMap(
            categories: i.everyday.categories,
            onOpen: (category) => category.isEmpty
                ? null
                : CategoryScreen.open(context, category),
          ),
        ],
        const SizedBox(height: 34),
        SpendCalendar(insights: i),
        const SizedBox(height: 34),
        _Categories(provider: provider),
        if (i.recurring.isNotEmpty) ...[
          const SizedBox(height: 34),
          _Head(
            'Fixed costs',
            note:
                '${Money.rupees(i.recurringPerMonth)} a month, or '
                '${Money.compact(i.recurringPerMonth * 12)} a year, before you '
                'choose to spend anything.',
          ),
          Panel(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            child: Column(
              children: [
                for (final charge in i.recurring) _RecurringRow(charge),
              ],
            ),
          ),
        ],
        const SizedBox(height: 34),
        const _Head('Month by month'),
        Panel(child: MonthBars(months: i.months)),
        if (i.habits.isNotEmpty) ...[
          const SizedBox(height: 34),
          const _Head(
            'Small, but often',
            note: 'Each one is easy to forget. Together they are not small.',
          ),
          Panel(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 6),
            child: Column(
              children: [
                for (final habit in i.habits.take(4)) _HabitRow(habit),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _Head extends StatelessWidget {
  const _Head(this.title, {this.note});

  final String title;
  final String? note;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(6, 0, 6, 12),
    child: SectionHeading(title, note: note),
  );
}

class _Forecast extends StatelessWidget {
  const _Forecast({required this.insights});

  final LedgerInsights insights;

  @override
  Widget build(BuildContext context) {
    final i = insights;
    final projected = i.projected;
    if (projected == null) {
      return SectionHeading(
        '${Money.rupees(i.monthSpent)} spent this month',
        note: 'A month-end forecast appears after five days of entries.',
      );
    }
    final budget = i.budget;
    final gap = budget == null ? null : budget - projected;
    final month = DateFormat('MMMM').format(i.now);

    final under = gap == null || gap >= 0;
    return Container(
      padding: const EdgeInsets.fromLTRB(22, 22, 22, 20),
      decoration: BoxDecoration(
        color: AppColors.field,
        borderRadius: AppShape.leaf(34),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '$month is heading for',
            style: AppType.title.copyWith(color: AppColors.onField),
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: RollingAmount(
              projected,
              style: AppType.figure(56, color: AppColors.onField),
            ),
          ),
          if (budget != null) ...[
            const SizedBox(height: 14),
            _Runway(spent: i.monthSpent, projected: projected, budget: budget),
            const SizedBox(height: 12),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  under ? AppIcons.done : AppIcons.warning,
                  size: 21,
                  color: AppColors.onField,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '${Money.rupees(gap!.abs())} ${under ? 'inside' : 'over'} '
                    '${i.budgetIsEstimate ? 'your usual month' : 'your budget'}',
                    style: AppType.bodyStrong.copyWith(
                      color: AppColors.onField,
                    ),
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: 6),
          Text(
            '${Money.rupees(i.monthSpent)} spent'
            '${i.upcomingTotal > 0 ? ', ${Money.rupees(i.upcomingTotal)} in bills to come' : ''}'
            ', and your usual everyday pace for the days left.',
            style: AppType.note.copyWith(
              color: AppColors.onField.withValues(alpha: 0.86),
            ),
          ),
        ],
      ),
    );
  }
}

/// Spent, then heading for, against the budget as the far mark.
class _Runway extends StatelessWidget {
  const _Runway({
    required this.spent,
    required this.projected,
    required this.budget,
  });

  final double spent;
  final double projected;
  final double budget;

  @override
  Widget build(BuildContext context) {
    final end = math.max(budget, projected) * 1.04;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Motion.still(context)
          ? Duration.zero
          : const Duration(milliseconds: 1000),
      curve: Motion.out,
      builder: (_, t, __) => SizedBox(
        height: 26,
        child: LayoutBuilder(
          builder: (_, box) {
            double x(double v) => box.maxWidth * v / end;
            Widget bar(double width, double alpha) => Positioned(
              left: 0,
              top: 6,
              bottom: 6,
              width: width * t,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: AppColors.onField.withValues(alpha: alpha),
                  borderRadius: BorderRadius.circular(7),
                ),
              ),
            );
            return Stack(
              children: [
                bar(box.maxWidth / t.clamp(0.01, 1), 0.16),
                bar(x(projected), 0.36),
                bar(x(spent), 1),
                Positioned(
                  left: x(budget) - 1.5,
                  top: 0,
                  bottom: 0,
                  width: 3,
                  child: const DecoratedBox(
                    decoration: BoxDecoration(
                      color: AppColors.onField,
                      borderRadius: BorderRadius.all(Radius.circular(2)),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _Categories extends StatefulWidget {
  const _Categories({required this.provider});

  final AppProvider provider;

  @override
  State<_Categories> createState() => _CategoriesState();
}

class _CategoriesState extends State<_Categories> {
  /// Early in a month there is little to show yet, so last month leads.
  late Span _span = widget.provider.insights.categories.isEmpty
      ? Span.lastMonth
      : Span.month;

  @override
  Widget build(BuildContext context) {
    final provider = widget.provider;
    final i = provider.insights;
    final compare = _span == Span.month && i.lastPace.isNotEmpty;
    final categories = _span == Span.month
        ? i.categories
        : LedgerInsights.categoriesOf(
            provider.transactions.where(
              (t) => _span.covers(t.timestamp, provider.now),
            ),
          );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Head(
          'All categories',
          note: compare
              ? 'Fixed bills included, against the same days last month.'
              : 'Fixed bills included.',
        ),
        SegmentedChoice<Span>(
          options: {for (final span in Span.values) span: span.label},
          value: _span,
          onChanged: (v) => setState(() => _span = v),
        ),
        const SizedBox(height: 10),
        Panel(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (categories.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  child: Text(
                    'Nothing spent ${_span.phrase}.',
                    style: AppType.note,
                  ),
                ),
              for (final c in categories)
                _CategoryRow(
                  c,
                  span: _span,
                  largest: categories.first.amount,
                  limit: _span == Span.month
                      ? provider.preferences.categoryLimits[c.category]
                      : null,
                  compare: compare,
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _RecurringRow extends StatelessWidget {
  const _RecurringRow(this.charge);

  final RecurringCharge charge;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 11),
      child: Row(
        children: [
          LeafIcon(categoryIcon(charge.category)),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  charge.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppType.bodyStrong,
                ),
                Text(
                  'Next on ${DateFormat('d MMMM').format(charge.nextDate)}',
                  style: AppType.note,
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(Money.rupees(charge.amount), style: AppType.figure(16)),
              Text('a ${charge.cadence.unit}', style: AppType.note),
            ],
          ),
        ],
      ),
    );
  }
}

class _CategoryRow extends StatelessWidget {
  const _CategoryRow(
    this.spend, {
    required this.largest,
    required this.limit,
    required this.compare,
    required this.span,
  });

  final CategorySpend spend;
  final double largest;
  final double? limit;
  final bool compare;
  final Span span;

  @override
  Widget build(BuildContext context) {
    final cap = limit;
    final over = cap != null && spend.amount > cap;
    final change = spend.amount - spend.before;
    final String detail;
    if (cap != null) {
      detail = over
          ? '${Money.rupees(spend.amount - cap)} over your limit'
          : '${Money.rupees(cap - spend.amount)} left of ${Money.rupees(cap)}';
    } else if (!compare) {
      detail =
          '${(spend.share * 100).round()}% ${span == Span.all ? 'of everything' : 'of the month'}';
    } else if (spend.before == 0) {
      detail = 'Nothing by now last month';
    } else if (change.abs() < 1) {
      detail = 'Same as last month';
    } else {
      detail = '${Money.rupees(change.abs())} ${change >= 0 ? 'more' : 'less'}';
    }

    return Pressable(
      onTap: () => CategoryScreen.open(context, spend.category, span: span),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 11),
        child: Column(
          children: [
            Row(
              children: [
                LeafIcon(categoryIcon(spend.category)),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(spend.category, style: AppType.bodyStrong),
                      Text(
                        detail,
                        style: AppType.note.copyWith(
                          color: over ? AppColors.red : AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                Text(Money.rupees(spend.amount), style: AppType.figure(16)),
              ],
            ),
            const SizedBox(height: 10),
            ShareBar(share: spend.amount / largest, isOver: over),
          ],
        ),
      ),
    );
  }
}

class _HabitRow extends StatelessWidget {
  const _HabitRow(this.habit);

  final MerchantSpend habit;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 11),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(habit.label, style: AppType.bodyStrong),
                Text(
                  '${habit.visits} times, about '
                  '${Money.rupees(habit.amount / habit.visits)} each',
                  style: AppType.note,
                ),
              ],
            ),
          ),
          Text(Money.rupees(habit.amount), style: AppType.figure(16)),
        ],
      ),
    );
  }
}
