import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../core/format/money.dart';
import '../../core/icons.dart';
import '../../core/theme/app_theme.dart';
import '../../providers/app_provider.dart';
import '../../services/insights_engine.dart';
import '../../shared/widgets/ui.dart';
import '../detection/inbox_screen.dart';

/// The day in a few cards: tap right to go on, left to go back. Reaching the
/// end marks the day as checked.
class BriefScreen extends StatefulWidget {
  const BriefScreen({super.key});

  static Future<void> open(BuildContext context) => Navigator.of(context).push(
    PageRouteBuilder<void>(
      transitionDuration: const Duration(milliseconds: 320),
      pageBuilder: (_, __, ___) => const BriefScreen(),
      transitionsBuilder: (_, animation, __, child) => FadeTransition(
        opacity: animation,
        child: ScaleTransition(
          scale: Tween(begin: 0.96, end: 1.0).animate(
            CurvedAnimation(parent: animation, curve: Curves.easeOutCubic),
          ),
          child: child,
        ),
      ),
    ),
  );

  @override
  State<BriefScreen> createState() => _BriefScreenState();
}

class BriefCard {
  const BriefCard({
    required this.lead,
    required this.figure,
    required this.detail,
    this.isWarning = false,
    this.week = const [],
    this.typical = 0,
    this.rows = const [],
  });

  final String lead;
  final double figure;
  final String detail;
  final bool isWarning;

  /// Seven days ending on the one in question, oldest first.
  final List<double> week;
  final double typical;

  /// Lines of evidence under the figure: what, and how much.
  final List<(String, String)> rows;
}

/// Fixed charges expected in the next [days] days.
List<RecurringCharge> billsWithin(LedgerInsights i, int days) => [
  for (final c in i.recurring)
    if (LedgerInsights.dayOf(
          c.nextDate,
        ).difference(LedgerInsights.dayOf(i.now)).inDays <=
        days)
      c,
];

/// Only cards with something to say. A quiet day gets a short brief.
List<BriefCard> briefCards(LedgerInsights i) {
  final cards = <BriefCard>[];

  final yesterday = i.spentYesterday;
  final typical = i.typicalDay;
  if (i.coversYesterday) {
    cards.add(
      BriefCard(
        lead: 'Yesterday cost you',
        figure: yesterday,
        detail: yesterday == 0
            ? 'Nothing at all. Those days are what a month is made of.'
            : typical == 0
            ? 'That is your first full day on record.'
            : yesterday > typical * 1.3
            ? 'More than usual. A normal day is about '
                  '${Money.rupees(typical)}.'
            : yesterday < typical * 0.7
            ? 'Lighter than usual. A normal day is about '
                  '${Money.rupees(typical)}.'
            : 'About what a day normally costs you.',
        isWarning: typical > 0 && yesterday > typical * 1.3,
        typical: typical,
        week: [
          for (var back = 7; back >= 1; back--)
            i.byDay[LedgerInsights.dayOf(
                  i.now,
                ).subtract(Duration(days: back))] ??
                0,
        ],
      ),
    );
  }

  final safe = i.safeToSpend;
  if (safe != null) {
    cards.add(
      BriefCard(
        lead: safe >= 0 ? 'Today you can still spend' : 'Today is over by',
        figure: safe.abs(),
        detail: i.allowanceToday == 0
            ? 'This month\'s budget is used up, so every rupee from here is '
                  'extra.'
            : safe >= 0
            ? 'Stay near it and the month ends inside '
                  '${Money.rupees(i.budget!)}.'
            : 'Tomorrow\'s number will shrink a little to make up for it.',
        isWarning: safe < 0,
      ),
    );
  }

  final soon = billsWithin(i, 7);
  if (soon.isNotEmpty) {
    cards.add(
      BriefCard(
        lead: soon.length == 1
            ? '${soon.first.label} is due '
                  '${DateFormat('EEEE').format(soon.first.nextDate)}'
            : '${soon.length} bills land this week',
        figure: soon.fold(0.0, (sum, c) => sum + c.amount),
        detail: soon.length == 1
            ? 'Keep it in the account.'
            : 'Already set aside from today\'s number.',
        rows: [
          if (soon.length > 1)
            for (final c in soon.take(4))
              (
                '${DateFormat('EEE d').format(c.nextDate)}  ${c.label}',
                Money.rupees(c.amount),
              ),
        ],
      ),
    );
  }

  if (i.alerts.isNotEmpty) {
    final a = i.alerts.first;
    cards.add(switch (a.kind) {
      AlertKind.doubleCharge => BriefCard(
        lead: '${a.label} may have charged twice',
        figure: a.amount,
        detail:
            'Two identical payments, minutes apart. Check your bank '
            'statement.',
        isWarning: true,
      ),
      AlertKind.unusual => BriefCard(
        lead: '${a.label} was higher than usual',
        figure: a.amount,
        detail: 'You normally spend about ${Money.rupees(a.usual)} there.',
        isWarning: true,
      ),
      AlertKind.priceRise => BriefCard(
        lead: '${a.label} raised its price to',
        figure: a.amount,
        detail: 'It was ${Money.rupees(a.usual)}. Still worth it?',
        isWarning: true,
      ),
    });
  }

  final before = i.lastMonthByNow;
  if (before != null && before > 0) {
    final gap = i.monthSpent - before;
    cards.add(
      BriefCard(
        lead: gap > 0 ? 'Ahead of last month by' : 'Under last month by',
        figure: gap.abs(),
        detail: i.projected == null
            ? 'Compared with the same day.'
            : 'At this pace the month ends near '
                  '${Money.rupees(i.projected!)}.',
        isWarning: gap > before * 0.15,
      ),
    );
  }
  return cards;
}

class _BriefScreenState extends State<BriefScreen> {
  /// Fixed when the ledger first arrives, so cards do not change underfoot.
  List<BriefCard>? _loaded;
  List<BriefCard> get _cards => _loaded!;
  int _index = 0;

  /// The evening reminder can open this before the ledger has loaded, and an
  /// empty brief would then count as a day checked.
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final provider = context.watch<AppProvider>();
    if (_loaded != null || !provider.isReady) return;
    _loaded = briefCards(provider.insights);
    if (_cards.isEmpty) _finish();
  }

  void _finish() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (mounted) context.read<AppProvider>().checkIn();
  });

  void _move(int by) {
    final next = _index + by;
    if (next < 0 || next > _cards.length) return;
    Feel.tick();
    setState(() => _index = next);
    if (next == _cards.length) {
      Feel.done();
      _finish();
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loaded == null) {
      return Scaffold(
        appBar: AppBar(),
        body: const Center(child: CircularProgressIndicator()),
      );
    }
    final atEnd = _index == _cards.length;
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 8, 0),
              child: Row(
                children: [
                  for (var i = 0; i <= _cards.length; i++)
                    Expanded(
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 250),
                        height: 6,
                        margin: const EdgeInsets.only(right: 4),
                        decoration: BoxDecoration(
                          color: i <= _index
                              ? AppColors.accent
                              : AppColors.drained,
                          borderRadius: BorderRadius.circular(3),
                        ),
                      ),
                    ),
                  IconButton(
                    tooltip: 'Close',
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(AppIcons.close, size: 22),
                  ),
                ],
              ),
            ),
            Expanded(
              child: AnimatedSwitcher(
                duration: Motion.settle,
                switchInCurve: Motion.out,
                switchOutCurve: Curves.easeIn,
                transitionBuilder: (child, animation) => FadeTransition(
                  opacity: animation,
                  child: SlideTransition(
                    position: Tween(
                      begin: const Offset(0.12, 0),
                      end: Offset.zero,
                    ).animate(animation),
                    child: child,
                  ),
                ),
                child: atEnd
                    ? const _Closing(key: ValueKey('end'))
                    : _card(_cards[_index]),
              ),
            ),
            if (!atEnd)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
                child: Row(
                  children: [
                    if (_index > 0) ...[
                      OutlinedButton(
                        onPressed: () => _move(-1),
                        child: const Padding(
                          padding: EdgeInsets.symmetric(horizontal: 14),
                          child: Text('Back'),
                        ),
                      ),
                      const SizedBox(width: 10),
                    ],
                    Expanded(
                      child: FilledButton(
                        onPressed: () => _move(1),
                        child: const Text('Next'),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _card(BriefCard card) {
    return GestureDetector(
      key: ValueKey(_index),
      behavior: HitTestBehavior.opaque,
      onTapUp: (d) => _move(
        d.localPosition.dx < MediaQuery.sizeOf(context).width * 0.3 ? -1 : 1,
      ),
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(card.lead, style: AppType.headline),
              const SizedBox(height: 18),
              Align(
                alignment: Alignment.centerLeft,
                child: RollingAmount(
                  card.figure,
                  style: AppType.figure(
                    80,
                    color: card.isWarning ? AppColors.red : AppColors.accent,
                  ),
                ),
              ),
              const SizedBox(height: 22),
              Text(
                card.detail,
                style: AppType.body.copyWith(
                  fontSize: 17,
                  color: AppColors.textSecondary,
                ),
              ),
              if (card.week.any((v) => v > 0)) ...[
                const SizedBox(height: 36),
                _Week(card.week, typical: card.typical),
              ],
              if (card.rows.isNotEmpty) const SizedBox(height: 24),
              for (final (what, amount) in card.rows)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Row(
                    children: [
                      Expanded(child: Text(what, style: AppType.bodyStrong)),
                      Text(amount, style: AppType.figure(16)),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Seven days as bars, the last one lit, with a line at a normal day.
class _Week extends StatelessWidget {
  const _Week(this.days, {required this.typical});

  final List<double> days;
  final double typical;

  static const _height = 120.0;

  @override
  Widget build(BuildContext context) {
    final now = context.read<AppProvider>().now;
    // One rent day would squash the rest, so a bar stops at four normal days.
    final highest = days.reduce(math.max);
    final top = typical > 0 ? math.min(highest, typical * 4) : highest;
    final scale = math.max(top, typical);
    return ExcludeSemantics(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            height: _height,
            child: Stack(
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    for (var i = 0; i < days.length; i++)
                      Expanded(
                        child: Container(
                          height: days[i] == 0
                              ? 2
                              : math.max(
                                  4,
                                  _height * math.min(1, days[i] / scale),
                                ),
                          margin: const EdgeInsets.symmetric(horizontal: 5),
                          decoration: BoxDecoration(
                            color: i == days.length - 1
                                ? AppColors.accent
                                : AppColors.faint,
                            borderRadius: AppShape.leaf(12),
                          ),
                        ),
                      ),
                  ],
                ),
                if (typical > 0)
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: _height * typical / scale,
                    child: Container(height: 1, color: AppColors.textSecondary),
                  ),
                if (typical > 0)
                  Positioned(
                    left: 0,
                    bottom: _height * typical / scale + 3,
                    child: ColoredBox(
                      color: AppColors.background,
                      child: Text('A normal day ', style: AppType.note),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              for (var back = 7; back >= 1; back--)
                Expanded(
                  child: Text(
                    DateFormat('E')
                        .format(DateTime(now.year, now.month, now.day - back))
                        .substring(0, 1),
                    textAlign: TextAlign.center,
                    style: AppType.note.copyWith(fontSize: 12),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Closing extends StatelessWidget {
  const _Closing({super.key});

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<AppProvider>();
    final streak = provider.preferences.streak(provider.now);
    final waiting = provider.pendingReviewCount;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 72, 20, 20),
            children: [
              Text('That is today.', style: AppType.display),
              const SizedBox(height: 12),
              Text(
                streak > 1
                    ? '$streak days in a row. People who look daily are rarely '
                          'surprised at month end.'
                    : 'Look again tomorrow and this becomes a habit.',
                style: AppType.body.copyWith(
                  fontSize: 17,
                  color: AppColors.textSecondary,
                ),
              ),
              const SizedBox(height: 36),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: provider.preferences.eveningReminder,
                onChanged: provider.setEveningReminder,
                title: Text('Remind me at 9 pm', style: AppType.bodyStrong),
                subtitle: Text('One a day, no more.', style: AppType.note),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (waiting > 0) ...[
                FilledButton(
                  onPressed: () {
                    final navigator = Navigator.of(context);
                    navigator.pop();
                    InboxScreen.open(navigator.context);
                  },
                  child: Text('Review $waiting waiting'),
                ),
                const SizedBox(height: 10),
                OutlinedButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Done'),
                ),
              ] else
                FilledButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Done'),
                ),
            ],
          ),
        ),
      ],
    );
  }
}
