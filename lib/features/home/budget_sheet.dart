import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../core/format/money.dart';
import '../../core/theme/app_theme.dart';
import '../../providers/app_provider.dart';
import '../../shared/widgets/ui.dart';

/// Sets the month's budget, with the day it works out to shown as it moves.
class BudgetSheet extends StatefulWidget {
  const BudgetSheet({super.key});

  static Future<void> open(BuildContext context) =>
      showAppSheet<void>(context, (_) => const BudgetSheet());

  @override
  State<BudgetSheet> createState() => _BudgetSheetState();
}

class _BudgetSheetState extends State<BudgetSheet> {
  late double _amount;
  late final double _ceiling;
  late final TextEditingController _field;

  static const _step = 500.0;
  static final _group = NumberFormat.decimalPattern('en_IN');

  @override
  void initState() {
    super.initState();
    final i = context.read<AppProvider>().insights;
    _amount =
        i.budget ??
        (i.monthReceived > 0
            ? (i.monthReceived * 0.7 / _step).round() * _step
            : 25000.0);
    _ceiling = math.max(60000, (_amount * 2 / 10000).ceil() * 10000.0);
    _field = TextEditingController(text: _group.format(_amount.round()));
  }

  @override
  void dispose() {
    _field.dispose();
    super.dispose();
  }

  void _typed(String text) {
    final digits = text.replaceAll(RegExp(r'\D'), '');
    final value = double.tryParse(digits) ?? 0;
    setState(() => _amount = math.min(value, 10000000));
    final shown = digits.isEmpty ? '' : _group.format(_amount.round());
    if (shown != text) {
      _field.value = TextEditingValue(
        text: shown,
        selection: TextSelection.collapsed(offset: shown.length),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<AppProvider>();
    final i = provider.insights;
    final free = _amount - (i.monthSpent - i.everyday.today) - i.upcomingTotal;
    final perDay = free / i.daysLeft;
    final isSet = provider.preferences.monthlyBudget != null;

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Monthly budget', style: AppType.title),
          const SizedBox(height: 4),
          Text(
            i.budgetIsEstimate
                ? 'You have not set one, so HLedger is using what you usually '
                      'spend. Type or drag to choose your own.'
                : 'Today\'s number is worked out from this.',
            style: AppType.note,
          ),
          const SizedBox(height: 28),
          MediaQuery.withClampedTextScaling(
            maxScaleFactor: 1.15,
            child: TextField(
              controller: _field,
              onChanged: _typed,
              keyboardType: TextInputType.number,
              style: AppType.figure(46),
              decoration: InputDecoration(
                labelText: 'Budget for the month',
                prefixText: '₹',
                prefixStyle: AppType.figure(46),
                contentPadding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Center(
            child: Text(
              perDay > 0
                  ? '${Money.rupees(perDay)} a day for the ${i.daysLeft} '
                        '${i.daysLeft == 1 ? 'day' : 'days'} left'
                  : 'Already used by spending and bills this month',
              textAlign: TextAlign.center,
              style: AppType.note.copyWith(
                fontSize: 14,
                color: perDay > 0 ? AppColors.accent : AppColors.red,
              ),
            ),
          ),
          const SizedBox(height: 18),
          Slider(
            value: _amount.clamp(_step, _ceiling),
            min: _step,
            max: _ceiling,
            inactiveColor: AppColors.surface2,
            semanticFormatterCallback: Money.rupees,
            onChanged: (v) {
              final next = (v / _step).round() * _step;
              if (next == _amount) return;
              Feel.tick();
              setState(() => _amount = next);
              _field.text = _group.format(next.round());
            },
          ),
          const SizedBox(height: 4),
          for (final (label, value) in [
            ('Spent this month', i.monthSpent),
            if (i.lastPace.isNotEmpty) ('Spent last month', i.lastPace.last),
            if (i.upcomingTotal > 0) ('Bills still to come', i.upcomingTotal),
          ])
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 7),
              child: Row(
                children: [
                  Expanded(child: Text(label, style: AppType.note)),
                  Text(Money.rupees(value), style: AppType.figure(14)),
                ],
              ),
            ),
          const SizedBox(height: 18),
          FilledButton(
            onPressed: _amount < 1
                ? null
                : () {
                    provider.setMonthlyBudget(_amount);
                    Navigator.pop(context);
                  },
            child: const Text('Save budget'),
          ),
          if (isSet)
            TextButton(
              onPressed: () {
                provider.setMonthlyBudget(null);
                Navigator.pop(context);
              },
              child: const Text('Remove budget'),
            ),
        ],
      ),
    );
  }
}
