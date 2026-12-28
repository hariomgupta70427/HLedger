import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/format/money.dart';
import '../../core/theme/app_theme.dart';
import '../../models/transaction.dart';
import '../../providers/app_provider.dart';
import '../../shared/widgets/entry_row.dart';
import '../../shared/widgets/ui.dart';

/// Builds a history from bank SMS already on the phone. Everything found is
/// listed first; tapping an entry leaves it out.
class HistoryScreen extends StatefulWidget {
  const HistoryScreen({super.key});

  static Future<void> open(BuildContext context) => Navigator.of(
    context,
  ).push(MaterialPageRoute<void>(builder: (_) => const HistoryScreen()));

  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  int _months = 3;
  List<Transaction>? _found;
  final _excluded = <String>{};
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _read();
  }

  Future<void> _read() async {
    setState(() => _found = null);
    final months = _months;
    final now = DateTime.now();
    final found = await context.read<AppProvider>().readHistory(
      DateTime(now.year, now.month - months, now.day),
    );
    if (!mounted || months != _months) return;
    setState(() {
      _found = found;
      _excluded.clear();
    });
  }

  Future<void> _import(List<Transaction> entries) async {
    setState(() => _saving = true);
    final navigator = Navigator.of(context);
    try {
      await context.read<AppProvider>().importHistory(entries);
      if (mounted && ModalRoute.of(context)!.isCurrent) navigator.pop();
    } catch (e) {
      debugPrint('History import failed: $e');
      if (!mounted) return;
      setState(() => _saving = false);
      showNote(
        context,
        'Could not add these. Please try again.',
        isError: true,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final found = _found;
    final chosen = [
      for (final t in found ?? const <Transaction>[])
        if (!_excluded.contains(t.id)) t,
    ];
    double sum(bool income) => chosen
        .where((t) => t.isIncome == income)
        .fold(0.0, (total, t) => total + t.amount);

    return Scaffold(
      appBar: AppBar(title: const Text('Past months')),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
              child: SegmentedChoice<int>(
                options: const {1: '1 month', 3: '3 months', 6: '6 months'},
                value: _months,
                onChanged: (v) {
                  _months = v;
                  _read();
                },
              ),
            ),
            Expanded(
              child: found == null
                  ? const Center(child: CircularProgressIndicator())
                  : found.isEmpty
                  ? ListView(
                      children: const [
                        EmptyNote(
                          title: 'Nothing new to add',
                          body:
                              'No bank messages in this period, or your '
                              'ledger already has them.',
                        ),
                      ],
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      itemCount: found.length + 1,
                      itemBuilder: (_, index) {
                        if (index == 0) {
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 12),
                            child: Text(
                              '${Money.rupees(sum(false))} spent and '
                              '${Money.rupees(sum(true))} received. Tap '
                              'anything that does not belong.',
                              style: AppType.note,
                            ),
                          );
                        }
                        final t = found[index - 1];
                        final out = _excluded.contains(t.id);
                        return AnimatedOpacity(
                          duration: const Duration(milliseconds: 160),
                          opacity: out ? 0.35 : 1,
                          child: EntryRow(
                            t,
                            onTap: () => setState(
                              () => out
                                  ? _excluded.remove(t.id)
                                  : _excluded.add(t.id),
                            ),
                          ),
                        );
                      },
                    ),
            ),
            if (chosen.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
                child: SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: _saving ? null : () => _import(chosen),
                    child: Text(
                      _saving
                          ? 'Adding'
                          : 'Add ${chosen.length} '
                                '${chosen.length == 1 ? 'entry' : 'entries'}',
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
