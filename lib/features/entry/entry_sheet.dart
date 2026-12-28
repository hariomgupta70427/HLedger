import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../core/icons.dart';
import '../../core/theme/app_theme.dart';
import '../../models/transaction.dart';
import '../../providers/app_provider.dart';
import '../../services/merchant_memory.dart';
import '../../services/transaction_classifier.dart';
import '../../shared/widgets/ui.dart';

/// Adds, edits or reviews one entry. The keypad is built in, so the amount can
/// be typed the moment the sheet opens.
class EntrySheet extends StatefulWidget {
  const EntrySheet._({this.entry, this.reviewing = false, this.category});

  final Transaction? entry;
  final bool reviewing;
  final String? category;

  static Future<void> add(BuildContext context, {String? category}) =>
      showAppSheet<void>(context, (_) => EntrySheet._(category: category));

  static Future<void> edit(BuildContext context, Transaction entry) =>
      showAppSheet<void>(context, (_) => EntrySheet._(entry: entry));

  /// Corrects a detected entry before it enters the ledger.
  static Future<void> review(BuildContext context, Transaction entry) =>
      showAppSheet<void>(
        context,
        (_) => EntrySheet._(entry: entry, reviewing: true),
      );

  @override
  State<EntrySheet> createState() => _EntrySheetState();
}

class _EntrySheetState extends State<EntrySheet> {
  late final _label = TextEditingController(
    text:
        widget.entry == null ||
            widget.entry!.displayLabel == widget.entry!.category
        ? ''
        : widget.entry!.displayLabel,
  );
  late String _digits = _initialDigits();
  late String _type = widget.entry?.type ?? 'expense';
  late String _category = widget.entry?.category ?? widget.category ?? 'Food';
  late DateTime _when = widget.entry?.timestamp ?? DateTime.now();

  /// An existing entry's own category leads, so it is seen without scrolling.
  late final List<String> _categories = [
    _category,
    ...TransactionClassifier.categories.where((c) => c != _category),
  ];

  /// Once the user picks a category, a remembered one must not replace it.
  late bool _categoryChosen = widget.entry != null || widget.category != null;
  bool _typing = false;
  bool _saving = false;
  String? _problem;

  static const _maxAmount = 10000000;

  String _initialDigits() {
    final amount = widget.entry?.amount;
    if (amount == null) return '';
    return amount == amount.roundToDouble()
        ? amount.toStringAsFixed(0)
        : amount.toStringAsFixed(2);
  }

  double get _amount => double.tryParse(_digits) ?? 0;

  @override
  void dispose() {
    _label.dispose();
    super.dispose();
  }

  void _press(String key) {
    Feel.tick();
    setState(() {
      if (key == 'back') {
        if (_digits.isNotEmpty)
          _digits = _digits.substring(0, _digits.length - 1);
        return;
      }
      if (key == '.') {
        if (!_digits.contains('.'))
          _digits = _digits.isEmpty ? '0.' : '$_digits.';
        return;
      }
      final point = _digits.indexOf('.');
      if (point != -1 && _digits.length - point > 2) return;
      final next = _digits == '0' ? key : '$_digits$key';
      if ((double.tryParse(next) ?? 0) <= _maxAmount) _digits = next;
    });
  }

  void _labelChanged(String text) {
    if (_categoryChosen) return;
    final known = MerchantMemory.categoryFor(text);
    if (known != null && known != _category) setState(() => _category = known);
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final day = await showDatePicker(
      context: context,
      initialDate: _when.isAfter(now) ? now : _when,
      firstDate: DateTime(now.year - 5),
      lastDate: now,
    );
    if (day == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_when),
    );
    if (!mounted) return;
    setState(() {
      _when = DateTime(
        day.year,
        day.month,
        day.day,
        time?.hour ?? _when.hour,
        time?.minute ?? _when.minute,
      );
    });
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _problem = null;
    });
    final provider = context.read<AppProvider>();
    final label = _label.text.trim();
    final original = widget.entry;
    final entry = Transaction(
      id: original?.id ?? '',
      userId: provider.userId ?? '',
      amount: _amount,
      type: _type,
      category: _category,
      description: label.isEmpty ? _category : label,
      person: label,
      timestamp: _when,
      source: original?.source ?? TransactionSource.manual,
      confidence: original?.confidence,
      status: original?.status ?? TransactionStatus.confirmed,
      detectionKey: original?.detectionKey,
      origin: original?.origin,
    );
    final navigator = Navigator.of(context);
    Feel.done();
    try {
      if (widget.reviewing) {
        await provider.confirmPending(entry.id, edited: entry);
      } else if (original != null) {
        await provider.updateTransaction(entry);
      } else {
        await provider.addTransaction(entry);
      }
      if (mounted && ModalRoute.of(context)!.isCurrent) navigator.pop();
    } catch (e) {
      debugPrint('Entry not saved: $e');
      if (mounted) {
        setState(() {
          _saving = false;
          _problem = 'Could not save. Please try again.';
        });
      }
    }
  }

  Future<void> _delete() async {
    final provider = context.read<AppProvider>();
    final entry = widget.entry!;
    final shell = Navigator.of(context).context;
    Navigator.pop(context);
    await deleteWithUndo(shell, provider, entry);
  }

  @override
  Widget build(BuildContext context) {
    final editing = widget.entry != null && !widget.reviewing;
    final keyboardUp = MediaQuery.viewInsetsOf(context).bottom > 0;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: SegmentedChoice<String>(
                        options: const {
                          'expense': 'Spent',
                          'income': 'Received',
                        },
                        value: _type,
                        onChanged: (v) => setState(() => _type = v),
                      ),
                    ),
                    const SizedBox(width: 10),
                    TextButton.icon(
                      onPressed: _pickDate,
                      style: TextButton.styleFrom(
                        foregroundColor: AppColors.textPrimary,
                      ),
                      icon: const Icon(AppIcons.time, size: 18),
                      label: Text(_whenLabel()),
                    ),
                  ],
                ),
                const SizedBox(height: 22),
                Semantics(
                  label: 'Amount $_digits rupees',
                  excludeSemantics: true,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      '₹${_digits.isEmpty ? '0' : _grouped(_digits)}',
                      style: AppType.figure(
                        66,
                        color: _digits.isEmpty
                            ? AppColors.textSecondary.withValues(alpha: 0.5)
                            : AppColors.textPrimary,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 20),
                TextField(
                  controller: _label,
                  maxLength: 80,
                  textCapitalization: TextCapitalization.sentences,
                  onTap: () => setState(() => _typing = true),
                  onChanged: _labelChanged,
                  decoration: InputDecoration(
                    counterText: '',
                    hintText: _type == 'expense' ? 'Paid to, or for' : 'From',
                  ),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  height: 48,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    // Runs to the sheet's edge, so a cut chip shows there is more.
                    clipBehavior: Clip.none,
                    children: [
                      for (final category in _categories)
                        Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: _categoryChip(category),
                        ),
                    ],
                  ),
                ),
                // The system keyboard and the keypad would not fit together.
                if (!(_typing && keyboardUp)) ...[
                  const SizedBox(height: 10),
                  _keypad(),
                ],
              ],
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 10, 20, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_problem case final problem?) ProblemLine(problem),
              Row(
                children: [
                  if (editing) ...[
                    IconButton.outlined(
                      tooltip: 'Delete entry',
                      onPressed: _delete,
                      style: IconButton.styleFrom(
                        fixedSize: const Size(56, 56),
                        backgroundColor: AppColors.surface2,
                        side: BorderSide.none,
                        shape: const CircleBorder(),
                      ),
                      icon: Icon(AppIcons.delete, color: AppColors.red),
                    ),
                    const SizedBox(width: 10),
                  ],
                  Expanded(
                    child: FilledButton(
                      onPressed: _amount > 0 && !_saving ? _save : null,
                      child: Text(editing ? 'Save changes' : 'Add to Khaata'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  String _whenLabel() {
    final now = DateTime.now();
    final days = DateTime(
      now.year,
      now.month,
      now.day,
    ).difference(DateTime(_when.year, _when.month, _when.day)).inDays;
    return switch (days) {
      0 => 'Today',
      1 => 'Yesterday',
      _ => DateFormat('d MMM').format(_when),
    };
  }

  static final _group = NumberFormat.decimalPattern('en_IN');

  static String _grouped(String digits) {
    final parts = digits.split('.');
    final whole = _group.format(int.parse(parts.first));
    return parts.length == 1 ? whole : '$whole.${parts[1]}';
  }

  Widget _categoryChip(String category) {
    final selected = category == _category;
    return Pressable(
      selected: selected,
      onTap: () => setState(() {
        _category = category;
        _categoryChosen = true;
      }),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(horizontal: 16),
        decoration: BoxDecoration(
          color: selected ? AppColors.field : AppColors.surface,
          borderRadius: BorderRadius.circular(24),
        ),
        child: Row(
          children: [
            Icon(
              categoryIcon(category),
              size: 18,
              color: selected ? AppColors.onField : AppColors.accent,
            ),
            const SizedBox(width: 7),
            Text(
              category,
              style: AppType.bodyStrong.copyWith(
                fontSize: 15.5,
                color: selected ? AppColors.onField : AppColors.textPrimary,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _keypad() {
    const rows = [
      ['1', '2', '3'],
      ['4', '5', '6'],
      ['7', '8', '9'],
      ['.', '0', 'back'],
    ];
    return Column(
      children: [
        for (final row in rows)
          Row(
            children: [
              for (final key in row)
                Expanded(
                  child: Pressable(
                    label: key == 'back' ? 'Delete digit' : key,
                    onTap: () => _press(key),
                    onLongPress: key == 'back'
                        ? () => setState(() => _digits = '')
                        : null,
                    child: Container(
                      height: 56,
                      margin: const EdgeInsets.all(3),
                      decoration: BoxDecoration(
                        color: AppColors.surface,
                        borderRadius: AppShape.controlRadius,
                      ),
                      child: Center(
                        child: key == 'back'
                            ? const Icon(AppIcons.backspace, size: 25)
                            : Text(key, style: AppType.figure(26)),
                      ),
                    ),
                  ),
                ),
            ],
          ),
      ],
    );
  }
}

Future<void> deleteWithUndo(
  BuildContext context,
  AppProvider provider,
  Transaction entry,
) async {
  await provider.deleteTransaction(entry.id);
  if (!context.mounted) return;
  showNote(
    context,
    'Deleted ${entry.partyName}.',
    action: 'Undo',
    onAction: () => provider.restoreTransaction(entry),
  );
}
