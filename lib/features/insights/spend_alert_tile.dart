import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../core/format/money.dart';
import '../../core/icons.dart';
import '../../core/theme/app_theme.dart';
import '../../shared/widgets/ui.dart';
import '../../providers/app_provider.dart';
import '../../services/insights_engine.dart';

class SpendAlertTile extends StatelessWidget {
  const SpendAlertTile(this.alert, {super.key});

  final SpendAlert alert;

  @override
  Widget build(BuildContext context) {
    final a = alert;
    final (title, detail) = switch (a.kind) {
      AlertKind.doubleCharge => (
        '${a.label} may have charged you twice',
        'Two payments of ${Money.rupees(a.amount)} within half an hour on '
            '${DateFormat('d MMMM').format(a.date)}.',
      ),
      AlertKind.unusual => (
        '${Money.rupees(a.amount)} at ${a.label}',
        'You usually spend about ${Money.rupees(a.usual)} there.',
      ),
      AlertKind.priceRise => (
        '${a.label} went up by ${Money.rupees(a.amount - a.usual)}',
        'It was ${Money.rupees(a.usual)}, now ${Money.rupees(a.amount)}.',
      ),
    };
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        LeafIcon(switch (a.kind) {
          AlertKind.doubleCharge => AppIcons.twice,
          AlertKind.unusual => AppIcons.open,
          AlertKind.priceRise => AppIcons.rise,
        }, size: 42),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: AppType.bodyStrong),
              const SizedBox(height: 2),
              Text(detail, style: AppType.note),
            ],
          ),
        ),
        IconButton(
          tooltip: 'Dismiss',
          onPressed: () => context.read<AppProvider>().dismissAlert(a.id),
          icon: Icon(AppIcons.close, size: 18, color: AppColors.textSecondary),
        ),
      ],
    );
  }
}
