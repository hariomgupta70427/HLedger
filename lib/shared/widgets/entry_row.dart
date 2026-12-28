import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/icons.dart';
import '../../core/theme/app_theme.dart';
import '../../models/transaction.dart';
import 'ui.dart';

/// One ledger entry. Money out is plain ink and money in is green with a plus:
/// most rows are spending, and a column of red says nothing.
class EntryRow extends StatelessWidget {
  const EntryRow(
    this.entry, {
    super.key,
    this.onTap,
    this.showDate = true,
    this.showCategory = true,
    this.padding = const EdgeInsets.symmetric(vertical: 10),
  });

  final Transaction entry;
  final VoidCallback? onTap;
  final bool showDate;

  /// Off inside a single category, where it would repeat on every row.
  final bool showCategory;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final named = entry.displayLabel != entry.category;
    final time = DateFormat(
      showDate ? 'd MMM, h:mm a' : 'h:mm a',
    ).format(entry.timestamp);

    return Pressable(
      onTap: onTap,
      child: Padding(
        padding: padding,
        child: Row(
          children: [
            if (showCategory) ...[
              LeafIcon(categoryIcon(entry.category)),
              const SizedBox(width: 14),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    entry.partyName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppType.bodyStrong,
                  ),
                  const SizedBox(height: 1),
                  Text(
                    named && showCategory ? '${entry.category}, $time' : time,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppType.note,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Text(
              '${entry.isIncome ? '+' : ''}${entry.formattedAmount}',
              style: AppType.figure(
                17.5,
                color: entry.isIncome ? AppColors.green : AppColors.textPrimary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
