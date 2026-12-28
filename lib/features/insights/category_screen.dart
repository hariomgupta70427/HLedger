import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/format/money.dart';
import '../../core/theme/app_theme.dart';
import '../../providers/app_provider.dart';
import '../../shared/widgets/entry_row.dart';
import '../../shared/widgets/ui.dart';
import '../entry/entry_sheet.dart';
import 'share_bar.dart';
import 'span.dart';

/// One category this month: the total, its limit, and every entry behind it.
class CategoryScreen extends StatelessWidget {
  const CategoryScreen({
    super.key,
    required this.category,
    this.span = Span.month,
  });

  final String category;
  final Span span;

  static Future<void> open(
    BuildContext context,
    String category, {
    Span span = Span.month,
  }) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => CategoryScreen(category: category, span: span),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<AppProvider>();
    final now = provider.now;
    final entries = [
      for (final t in provider.transactions)
        if (!t.isIncome &&
            t.category == category &&
            span.covers(t.timestamp, now))
          t,
    ];
    final total = entries.fold(0.0, (sum, t) => sum + t.amount);
    final monthly = span == Span.month;
    final limit = monthly
        ? provider.preferences.categoryLimits[category]
        : null;
    final daysInMonth = DateTime(now.year, now.month + 1, 0).day;

    final places = <String, (int, double)>{};
    for (final t in entries) {
      if (t.displayLabel == category) continue;
      final (visits, spent) = places[t.displayLabel] ?? (0, 0.0);
      places[t.displayLabel] = (visits + 1, spent + t.amount);
    }
    final top = places.entries.toList()
      ..sort((a, b) => b.value.$2.compareTo(a.value.$2));

    return Scaffold(
      appBar: AppBar(),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 32),
          children: [
            PageTitle(category),
            const SizedBox(height: 10),
            Align(
              alignment: Alignment.centerLeft,
              child: RollingAmount(total, style: AppType.figure(48)),
            ),
            const SizedBox(height: 8),
            Text(
              limit == null
                  ? monthly
                        ? 'this month, no limit set'
                        : span.phrase
                  : total > limit
                  ? '${Money.rupees(total - limit)} over your '
                        '${Money.rupees(limit)} limit'
                  : '${Money.rupees(limit - total)} left of your '
                        '${Money.rupees(limit)} limit',
              style: AppType.body.copyWith(
                color: limit != null && total > limit
                    ? AppColors.red
                    : AppColors.textSecondary,
              ),
            ),
            if (limit != null) ...[
              const SizedBox(height: 16),
              ShareBar(
                share: total / limit,
                mark: now.day / daysInMonth,
                isOver: total > limit,
              ),
              const SizedBox(height: 6),
              Text(
                'The mark is today, day ${now.day} of $daysInMonth.',
                style: AppType.note,
              ),
            ],
            if (monthly) ...[
              const SizedBox(height: 18),
              Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton(
                  onPressed: () => _setLimit(context, provider, limit),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Text(limit == null ? 'Set a limit' : 'Change limit'),
                  ),
                ),
              ),
            ],
            if (top.length > 1 && entries.length > top.length) ...[
              const SizedBox(height: 32),
              const SectionHeading('Where'),
              const SizedBox(height: 6),
              for (final MapEntry(key: name, value: (visits, spent))
                  in top.take(5))
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 9),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(name, style: AppType.bodyStrong),
                            Text(
                              visits == 1 ? 'Once' : '$visits times',
                              style: AppType.note,
                            ),
                          ],
                        ),
                      ),
                      Text(Money.rupees(spent), style: AppType.figure(16)),
                    ],
                  ),
                ),
            ],
            const SizedBox(height: 32),
            if (entries.isNotEmpty) const SectionHeading('Entries'),
            const SizedBox(height: 6),
            for (final t in entries)
              EntryRow(
                t,
                showCategory: false,
                onTap: () => EntrySheet.edit(context, t),
              ),
            if (entries.isEmpty)
              const Padding(
                padding: EdgeInsets.only(top: 16),
                child: Text('Nothing in this category here.'),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _setLimit(
    BuildContext context,
    AppProvider provider,
    double? current,
  ) async {
    final field = TextEditingController(
      text: current == null ? '' : current.toStringAsFixed(0),
    );
    final result = await showDialog<String>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text('$category limit'),
        content: TextField(
          controller: field,
          autofocus: true,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(
            prefixText: '₹ ',
            hintText: 'Amount a month',
          ),
        ),
        actions: [
          if (current != null)
            TextButton(
              onPressed: () => Navigator.pop(dialog, ''),
              child: const Text('Remove'),
            ),
          TextButton(
            onPressed: () => Navigator.pop(dialog, field.text),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (result == null) return;
    final amount = double.tryParse(result.replaceAll(',', '').trim());
    if (result.isEmpty) {
      await provider.setCategoryLimit(category, null);
    } else if (amount != null && amount > 0) {
      await provider.setCategoryLimit(category, amount);
    } else if (context.mounted) {
      showNote(context, 'Enter an amount above zero.', isError: true);
    }
  }
}
