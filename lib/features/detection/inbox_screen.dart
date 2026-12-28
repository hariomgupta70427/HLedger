import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../core/icons.dart';
import '../../core/theme/app_theme.dart';
import '../../models/transaction.dart';
import '../../providers/app_provider.dart';
import '../../services/transaction_classifier.dart';
import '../../shared/widgets/ui.dart';
import '../entry/entry_sheet.dart';
import 'detection_screen.dart';
import 'source_name.dart';

/// Detected payments as a stack of cards: swipe right to add, left to ignore.
class InboxScreen extends StatelessWidget {
  const InboxScreen({super.key});

  static bool _isOpen = false;

  static Future<void> _ignoreAll(
    BuildContext context,
    AppProvider provider,
  ) async {
    final sure = await confirmDialog(
      context,
      title: 'Ignore everything here?',
      body:
          'All ${provider.pendingReviewCount} waiting payments will be left '
          'out of your ledger.',
      confirm: 'Ignore all',
    );
    if (sure) await provider.rejectAllPending();
  }

  /// A notification can arrive while the inbox is already showing, and a second
  /// copy on top would have to be closed twice.
  static Future<void> open(BuildContext context) async {
    if (_isOpen) return;
    _isOpen = true;
    await Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => const InboxScreen()));
    _isOpen = false;
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<AppProvider>();
    final pending = provider.pendingReview;
    final clear = provider.clearPending.length;

    return Scaffold(
      appBar: AppBar(
        title: Text(pending.isEmpty ? 'Review' : '${pending.length} to review'),
        actions: [
          if (pending.length > 1)
            TextButton(
              onPressed: () => _ignoreAll(context, provider),
              child: const Text('Ignore all'),
            ),
          IconButton(
            tooltip: 'Detection settings',
            onPressed: () => DetectionScreen.open(context),
            icon: const Icon(AppIcons.sensing, size: 22),
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: SafeArea(
        child: pending.isEmpty
            ? ListView(
                children: [
                  EmptyNote(
                    title: 'All clear',
                    body:
                        'The next payment your bank or UPI app announces '
                        'will wait here for you.',
                    action: 'Check detection',
                    onAction: () => DetectionScreen.open(context),
                  ),
                ],
              )
            : Column(
                children: [
                  Flexible(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
                      child: Align(
                        alignment: Alignment.topCenter,
                        heightFactor: 1,
                        child: ConstrainedBox(
                          constraints: BoxConstraints(
                            maxHeight:
                                430 *
                                MediaQuery.textScalerOf(
                                  context,
                                ).scale(1).clamp(1.0, 1.6),
                          ),
                          child: _Deck(provider: provider, pending: pending),
                        ),
                      ),
                    ),
                  ),
                  if (clear > 1)
                    TextButton(
                      onPressed: provider.confirmAllClear,
                      child: Text('Add the $clear sure ones'),
                    ),
                  const SizedBox(height: 8),
                ],
              ),
      ),
    );
  }
}

class _Deck extends StatefulWidget {
  const _Deck({required this.provider, required this.pending});

  final AppProvider provider;
  final List<Transaction> pending;

  @override
  State<_Deck> createState() => _DeckState();
}

class _DeckState extends State<_Deck> with SingleTickerProviderStateMixin {
  late final AnimationController _motion = AnimationController.unbounded(
    vsync: this,
  )..addListener(() => setState(() {}));
  bool _leaving = false;
  bool _armed = false;

  static const _threshold = 110.0;

  @override
  void dispose() {
    _motion.dispose();
    super.dispose();
  }

  void _drag(DragUpdateDetails d) {
    if (_leaving) return;
    _motion.value += d.delta.dx;
    final armed = _motion.value.abs() > _threshold;
    if (armed && !_armed) Feel.done();
    _armed = armed;
  }

  void _release(DragEndDetails d) {
    if (_leaving) return;
    final flung = d.velocity.pixelsPerSecond.dx;
    if (_motion.value.abs() > _threshold || flung.abs() > 900) {
      _decide(add: (_armed ? _motion.value : flung) > 0);
    } else {
      _motion.animateTo(
        0,
        duration: const Duration(milliseconds: 320),
        curve: Curves.easeOutBack,
      );
    }
  }

  Future<void> _decide({required bool add}) async {
    if (_leaving) return;
    _leaving = true;
    final entry = widget.pending.first;
    final provider = widget.provider;
    // Outlives this deck, which is gone once the last card is decided.
    final host = Navigator.of(context).context;
    final width = MediaQuery.sizeOf(context).width * 1.3;
    if (!MediaQuery.disableAnimationsOf(context)) {
      await _motion.animateTo(
        add ? width : -width,
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeIn,
      );
    }
    add
        ? await widget.provider.confirmPending(entry.id)
        : await widget.provider.rejectPending(entry.id);
    if (mounted) {
      _motion.value = 0;
      _armed = false;
      _leaving = false;
    }
    if (!add && host.mounted) {
      showNote(
        host,
        'Ignored ${entry.partyName}.',
        action: 'Undo',
        onAction: () => provider.restorePending(entry),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final shown = widget.pending.take(3).toList();
    final dx = _motion.value;
    final progress = (dx.abs() / _threshold).clamp(0.0, 1.0);

    return Column(
      children: [
        Expanded(
          child: Stack(
            children: [
              for (var i = shown.length - 1; i > 0; i--)
                Positioned.fill(
                  top: 14.0 * (2 - i) + 14 * progress * (i == 1 ? 1 : 0.5),
                  bottom: 0,
                  left: 14.0 * i - 14 * progress,
                  right: 14.0 * i - 14 * progress,
                  child: Opacity(
                    opacity: i == 1 ? 0.75 : 0.4,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: AppColors.surface2,
                        borderRadius: AppShape.leaf(AppShape.sheet),
                      ),
                    ),
                  ),
                ),
              Positioned.fill(
                top: 28,
                child: GestureDetector(
                  onHorizontalDragUpdate: _drag,
                  onHorizontalDragEnd: _release,
                  child: Transform.translate(
                    offset: Offset(dx, dx.abs() * 0.05),
                    child: Transform.rotate(
                      angle: dx / 2400 * math.pi,
                      child: _Card(shown.first, lean: dx / _threshold),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: OutlinedButton(
                onPressed: () => _decide(add: false),
                child: const Text('Ignore'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: FilledButton(
                onPressed: () => _decide(add: true),
                child: const Text('Add'),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _Card extends StatelessWidget {
  const _Card(this.entry, {required this.lean});

  final Transaction entry;

  /// How far the card is dragged: 1 is far enough to add, -1 to ignore.
  final double lean;

  @override
  Widget build(BuildContext context) {
    final sure = TransactionClassifier.isHighConfidence(entry.confidence ?? 0);
    return Container(
      decoration: BoxDecoration(
        color: Color.lerp(
          AppColors.surface,
          Color.lerp(
            AppColors.surface,
            lean > 0 ? AppColors.green : AppColors.red,
            0.12,
          )!,
          lean.abs().clamp(0.0, 1.0),
        ),
        borderRadius: AppShape.leaf(AppShape.sheet),
        border: Border.all(color: AppColors.border),
      ),
      child: LayoutBuilder(
        builder: (context, box) => SoftEdge(
          child: SingleChildScrollView(
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: box.maxHeight),
              child: Padding(
                padding: const EdgeInsets.all(22),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Row(
                      children: [
                        LeafIcon(categoryIcon(entry.category)),
                        const SizedBox(width: 13),
                        Expanded(
                          child: Text(
                            entry.category,
                            style: AppType.bodyStrong,
                          ),
                        ),
                        TextButton(
                          onPressed: () => EntrySheet.review(context, entry),
                          child: const Text('Edit'),
                        ),
                      ],
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            entry.isIncome ? 'Received' : 'Spent',
                            style: AppType.body.copyWith(
                              color: AppColors.textSecondary,
                            ),
                          ),
                          const SizedBox(height: 6),
                          FittedBox(
                            child: Text(
                              entry.formattedAmount,
                              style: AppType.figure(
                                54,
                                color: entry.isIncome
                                    ? AppColors.green
                                    : AppColors.textPrimary,
                              ),
                            ),
                          ),
                          const SizedBox(height: 12),
                          Text(
                            entry.partyName,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: AppType.headline.copyWith(fontSize: 22),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            DateFormat(
                              'EEEE, d MMM, h:mm a',
                            ).format(entry.timestamp),
                            style: AppType.note,
                          ),
                          if (sourceName(entry.origin) case final source?)
                            Text('Seen in $source', style: AppType.note),
                        ],
                      ),
                    ),
                    Text(
                      sure
                          ? 'Swipe right to add, left to ignore.'
                          : 'The category is a guess. Edit it once and HLedger '
                                'remembers.',
                      style: AppType.note.copyWith(
                        color: sure
                            ? AppColors.textSecondary
                            : AppColors.textPrimary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
