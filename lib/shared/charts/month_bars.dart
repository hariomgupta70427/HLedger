import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/format/money.dart';
import '../../core/theme/app_theme.dart';
import '../../services/insights_engine.dart';
import '../widgets/ui.dart';

/// Spending, month by month. Income is written rather than drawn: a salary is
/// the same every month, and as a bar it only shrinks the ones that change.
class MonthBars extends StatefulWidget {
  const MonthBars({super.key, required this.months});

  final List<MonthTotal> months;

  @override
  State<MonthBars> createState() => _MonthBarsState();
}

class _MonthBarsState extends State<MonthBars> {
  int? _index;

  static const _height = 140.0;

  @override
  Widget build(BuildContext context) {
    final months = widget.months.length > 6
        ? widget.months.sublist(widget.months.length - 6)
        : widget.months;
    if (months.isEmpty) return const SizedBox.shrink();
    final index = math.min(_index ?? months.length - 1, months.length - 1);
    final selected = months[index];
    final top = months.fold<double>(1, (m, t) => math.max(m, t.spent));
    final kept = selected.received - selected.spent;
    final name = DateFormat('MMMM').format(selected.month);
    final current = index == months.length - 1;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          selected.received == 0
              ? 'Nothing received in $name.'
              : '${Money.rupees(selected.received)} came in during $name, '
                    '${Money.rupees(kept.abs())} '
                    '${kept < 0
                        ? 'less than you spent'
                        : current
                        ? 'kept so far'
                        : 'kept'}.',
          style: AppType.note,
        ),
        const SizedBox(height: 18),
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            for (var i = 0; i < months.length; i++)
              Expanded(
                child: Pressable(
                  selected: i == index,
                  label:
                      '${DateFormat('MMMM').format(months[i].month)}: spent '
                      '${Money.rupees(months[i].spent)}, received '
                      '${Money.rupees(months[i].received)}',
                  onTap: () => setState(() => _index = i),
                  child: Column(
                    children: [
                      FittedBox(
                        child: Text(
                          Money.compact(months[i].spent),
                          style: AppType.figure(
                            15,
                            color: i == index
                                ? AppColors.textPrimary
                                : AppColors.textSecondary,
                          ),
                        ),
                      ),
                      const SizedBox(height: 6),
                      _bar(months[i].spent / top, i == index),
                      const SizedBox(height: 8),
                      Text(
                        DateFormat('MMM').format(months[i].month),
                        style: AppType.note.copyWith(
                          fontSize: 14,
                          color: i == index
                              ? AppColors.textPrimary
                              : AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }

  Widget _bar(double share, bool selected) => TweenAnimationBuilder<double>(
    tween: Tween(begin: 0, end: share),
    duration: MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 700),
    curve: Motion.out,
    builder: (_, value, __) => AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      margin: const EdgeInsets.symmetric(horizontal: 5),
      height: math.max(value * _height, share > 0 ? 2 : 0),
      decoration: BoxDecoration(
        color: selected ? AppColors.field : AppColors.drained,
        borderRadius: AppShape.leaf(14),
      ),
    ),
  );
}
