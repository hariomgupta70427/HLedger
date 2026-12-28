import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../core/format/money.dart';
import '../../core/icons.dart';
import '../../core/theme/app_theme.dart';
import '../../models/transaction.dart';
import '../../providers/app_provider.dart';
import '../../shared/widgets/entry_row.dart';
import '../../shared/widgets/ui.dart';
import '../detection/inbox_screen.dart';
import '../entry/entry_sheet.dart';
import '../home/dock.dart';

enum _Show { all, spent, received }

/// The full ledger: searchable, grouped by day, every entry editable.
class KhaataScreen extends StatefulWidget {
  const KhaataScreen({super.key});

  @override
  State<KhaataScreen> createState() => _KhaataScreenState();
}

class _KhaataScreenState extends State<KhaataScreen> {
  final _search = TextEditingController();
  _Show _show = _Show.all;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  bool _matches(Transaction t) {
    if (_show == _Show.spent && t.isIncome) return false;
    if (_show == _Show.received && !t.isIncome) return false;
    final query = _search.text.trim().toLowerCase();
    if (query.isEmpty) return true;
    return t.displayLabel.toLowerCase().contains(query) ||
        t.category.toLowerCase().contains(query) ||
        t.amount.toStringAsFixed(2).startsWith(query.replaceAll(',', ''));
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<AppProvider>();
    final entries = provider.transactions.where(_matches).toList();
    final days = _groupByDay(entries);
    // One flat list, so only what is on screen is built. A sliver per day would
    // lay out every day of the ledger at once.
    final rows = <Object>[
      for (final day in days) ...[day, ...day.entries],
    ];
    final searching = _search.text.trim().isNotEmpty || _show != _Show.all;

    return RefreshIndicator(
      onRefresh: provider.refresh,
      color: AppColors.accent,
      backgroundColor: AppColors.surface,
      child: CustomScrollView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
            sliver: SliverList.list(
              children: [
                PageTitle(
                  'Khaata',
                  trailing: Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        searching ? 'Shown here' : 'Net balance',
                        style: AppType.note,
                      ),
                      Text(
                        searching
                            ? Money.signed(_net(entries))
                            : Money.rupees(provider.balance),
                        style: AppType.figure(22),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 18),
                TextField(
                  controller: _search,
                  onChanged: (_) => setState(() {}),
                  textInputAction: TextInputAction.search,
                  decoration: InputDecoration(
                    hintText: 'Search a name, category or amount',
                    prefixIcon: Icon(
                      AppIcons.search,
                      size: 21,
                      color: AppColors.textSecondary,
                    ),
                    suffixIcon: _search.text.isEmpty
                        ? null
                        : IconButton(
                            tooltip: 'Clear search',
                            onPressed: () => setState(_search.clear),
                            icon: const Icon(AppIcons.close, size: 19),
                          ),
                  ),
                ),
                const SizedBox(height: 10),
                SegmentedChoice<_Show>(
                  options: const {
                    _Show.all: 'All',
                    _Show.spent: 'Spent',
                    _Show.received: 'Received',
                  },
                  value: _show,
                  onChanged: (v) => setState(() => _show = v),
                ),
                if (provider.pendingReviewCount > 0)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: ListTile(
                      contentPadding: EdgeInsets.zero,
                      onTap: () => InboxScreen.open(context),
                      title: Text(
                        '${provider.pendingReviewCount} waiting for review',
                        style: AppType.bodyStrong.copyWith(
                          color: AppColors.accent,
                        ),
                      ),
                      trailing: Icon(AppIcons.next, color: AppColors.accent),
                    ),
                  ),
              ],
            ),
          ),
          if (days.isEmpty && !provider.isLoadingTransactions)
            SliverToBoxAdapter(
              child: searching
                  ? const EmptyNote(
                      title: 'No match',
                      body: 'Try a shorter word, or switch back to All.',
                    )
                  : EmptyNote(
                      title: 'Nothing here yet',
                      body:
                          'Entries you add or approve are kept here, newest '
                          'first.',
                      action: 'Add an entry',
                      onAction: () => EntrySheet.add(context),
                    ),
            ),
          SliverList.builder(
            itemCount: rows.length,
            itemBuilder: (_, index) => switch (rows[index]) {
              final _Day day => _DayHeader(day, now: provider.now),
              final Transaction entry => _row(provider, entry),
              _ => null,
            },
          ),
          SliverPadding(
            padding: EdgeInsets.only(bottom: Dock.clearance(context)),
          ),
        ],
      ),
    );
  }

  Widget _row(AppProvider provider, Transaction t) {
    return EntryRow(
      t,
      showDate: false,
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 11),
      onTap: () => EntrySheet.edit(context, t),
    );
  }

  static double _net(List<Transaction> list) =>
      list.fold(0.0, (sum, t) => t.isIncome ? sum + t.amount : sum - t.amount);

  static List<_Day> _groupByDay(List<Transaction> entries) {
    final days = <_Day>[];
    for (final t in entries) {
      final date = DateTime(
        t.timestamp.year,
        t.timestamp.month,
        t.timestamp.day,
      );
      if (days.isEmpty || days.last.date != date) days.add(_Day(date, []));
      days.last.entries.add(t);
    }
    return days;
  }
}

class _Day {
  _Day(this.date, this.entries);

  final DateTime date;
  final List<Transaction> entries;

  double get spent =>
      entries.where((t) => !t.isIncome).fold(0.0, (sum, t) => sum + t.amount);
}

class _DayHeader extends StatelessWidget {
  const _DayHeader(this.day, {required this.now});

  final _Day day;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final ago = DateTime(
      now.year,
      now.month,
      now.day,
    ).difference(day.date).inDays;
    final label = switch (ago) {
      0 => 'Today',
      1 => 'Yesterday',
      _ => DateFormat(
        day.date.year == now.year ? 'EEEE, d MMMM' : 'd MMMM yyyy',
      ).format(day.date),
    };
    return Container(
      color: AppColors.background,
      padding: const EdgeInsets.fromLTRB(20, 24, 20, 6),
      child: Row(
        children: [
          Expanded(
            child: Text(label, style: AppType.title.copyWith(fontSize: 18)),
          ),
          if (day.spent > 0)
            Text(
              Money.rupees(day.spent),
              style: AppType.figure(15, color: AppColors.textSecondary),
            ),
        ],
      ),
    );
  }
}
