import 'package:flutter/material.dart';
import 'package:intl/intl.dart' hide TextDirection;

import '../../core/format/money.dart';
import '../../core/theme/app_theme.dart';
import '../../services/insights_engine.dart';
import '../widgets/ui.dart';

/// Every day of the last few months, shaded by what it cost. Drag across it to
/// read a day.
class SpendCalendar extends StatefulWidget {
  const SpendCalendar({super.key, required this.insights, this.weeks = 17});

  final LedgerInsights insights;
  final int weeks;

  @override
  State<SpendCalendar> createState() => _SpendCalendarState();
}

class _SpendCalendarState extends State<SpendCalendar> {
  DateTime? _selected;

  /// Room for the weekday letters.
  static const _gutter = 16.0;

  late DateTime _today;
  late DateTime _origin;

  @override
  Widget build(BuildContext context) {
    final i = widget.insights;
    _today = LedgerInsights.dayOf(i.now);
    final monday = _today.subtract(Duration(days: _today.weekday - 1));
    _origin = monday.subtract(Duration(days: 7 * (widget.weeks - 1)));

    final first = i.firstEntry == null
        ? _today
        : LedgerInsights.dayOf(i.firstEntry!);
    var quiet = 0;
    for (
      var d = _origin;
      !d.isAfter(_today);
      d = d.add(const Duration(days: 1))
    ) {
      if (!d.isBefore(first) && (i.byDay[d] ?? 0) == 0) quiet++;
    }

    final steps = _quartiles(i.byDay);
    final selected = _selected;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6),
          child: SectionHeading(
            'Every day',
            note: selected == null
                ? '${quiet == 0 ? '' : '$quiet ${quiet == 1 ? 'day' : 'days'} '
                                'with nothing spent. '}'
                      'Touch a day to read it.'
                : _describe(selected, i),
          ),
        ),
        const SizedBox(height: 12),
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              LayoutBuilder(
                builder: (_, box) {
                  final pitch = (box.maxWidth - _gutter) / widget.weeks;
                  void pick(Offset at) {
                    final day = _origin.add(
                      Duration(
                        days:
                            ((at.dx - _gutter) / pitch).floor().clamp(
                                  0,
                                  widget.weeks - 1,
                                ) *
                                7 +
                            (at.dy / pitch).floor().clamp(0, 6),
                      ),
                    );
                    if (day == _selected || day.isAfter(_today)) return;
                    Feel.tick();
                    setState(() => _selected = day);
                  }

                  return Semantics(
                    label: 'Daily spending, last ${widget.weeks} weeks',
                    value: _describe(_selected ?? _today, i),
                    increasedValue: _describe(_step(1), i),
                    decreasedValue: _describe(_step(-1), i),
                    onIncrease: () => setState(() => _selected = _step(1)),
                    onDecrease: () => setState(() => _selected = _step(-1)),
                    child: GestureDetector(
                      onTapDown: (d) => pick(d.localPosition),
                      onHorizontalDragUpdate: (d) => pick(d.localPosition),
                      child: CustomPaint(
                        size: Size(box.maxWidth, pitch * 7 + 20),
                        painter: _CalendarPainter(
                          i.byDay,
                          _origin,
                          _today,
                          first,
                          widget.weeks,
                          _selected,
                          steps,
                        ),
                      ),
                    ),
                  );
                },
              ),
              if (steps.isNotEmpty) ...[
                const SizedBox(height: 10),
                Wrap(
                  spacing: 14,
                  runSpacing: 6,
                  children: [
                    _key(null, 'None'),
                    for (var n = 0; n < 3; n++)
                      if (n == 0 || steps[n] > steps[n - 1])
                        _key(n, 'to ${Money.rupees(steps[n])}'),
                    _key(3, 'more'),
                  ],
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  /// The day next to the selected one, for a screen reader's swipe up or down.
  DateTime _step(int by) {
    final day = (_selected ?? _today).add(Duration(days: by));
    if (day.isAfter(_today)) return _today;
    return day.isBefore(_origin) ? _origin : day;
  }

  static String _describe(DateTime day, LedgerInsights i) {
    final amount = i.byDay[day] ?? 0;
    return '${DateFormat('EEEE, d MMMM').format(day)}: '
        '${amount == 0 ? 'nothing spent' : Money.rupees(amount)}';
  }

  Widget _key(int? level, String text) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: 10,
        height: 10,
        decoration: BoxDecoration(
          color: level == null ? null : AppColors.heat(_shades[level]),
          border: level == null ? Border.all(color: AppColors.border) : null,
          borderRadius: BorderRadius.circular(2),
        ),
      ),
      const SizedBox(width: 5),
      Text(text, style: AppType.note.copyWith(fontSize: 13)),
    ],
  );

  /// Quartiles, not the maximum: scaling to one rent day would leave every
  /// ordinary day the same shade.
  List<double> _quartiles(Map<DateTime, double> byDay) {
    final spent = [
      for (final e in byDay.entries)
        if (!e.key.isBefore(_origin) && e.value > 0) e.value,
    ]..sort();
    return [
      if (spent.isNotEmpty)
        for (final q in [0.25, 0.5, 0.75])
          spent[((spent.length - 1) * q).floor()],
    ];
  }
}

const _shades = [0.14, 0.4, 0.7, 1.0];

class _CalendarPainter extends CustomPainter {
  final Palette colors = AppColors.now;

  _CalendarPainter(
    this.byDay,
    this.origin,
    this.today,
    this.first,
    this.weeks,
    this.selected,
    this.steps,
  );

  final Map<DateTime, double> byDay;
  final DateTime origin;
  final DateTime today;
  final DateTime first;
  final int weeks;
  final DateTime? selected;
  final List<double> steps;

  @override
  void paint(Canvas canvas, Size size) {
    const left = _SpendCalendarState._gutter;
    final pitch = (size.width - left) / weeks;
    final cell = pitch - 3;
    var labelled = -1;

    void write(String text, Offset at) => (TextPainter(
      text: TextSpan(
        text: text,
        style: AppType.note.copyWith(fontSize: 12.5, height: 1),
      ),
      textDirection: TextDirection.ltr,
    )..layout()).paint(canvas, at);

    for (final (row, letter) in const [(0, 'M'), (2, 'W'), (4, 'F')]) {
      write(letter, Offset(0, row * pitch + cell / 2 - 5.5));
    }

    for (var w = 0; w < weeks; w++) {
      for (var d = 0; d < 7; d++) {
        final day = origin.add(Duration(days: w * 7 + d));
        if (day.isAfter(today)) continue;
        final box = RRect.fromRectAndRadius(
          Rect.fromLTWH(left + w * pitch, d * pitch, cell, cell),
          const Radius.circular(6),
        );
        final amount = byDay[day] ?? 0;
        if (day.isBefore(first)) {
          canvas.drawRRect(box, Paint()..color = AppColors.background);
        } else if (amount == 0) {
          canvas.drawRRect(
            box.deflate(0.5),
            Paint()
              ..style = PaintingStyle.stroke
              ..color = AppColors.border,
          );
        } else {
          final level = steps.where((s) => amount > s).length;
          canvas.drawRRect(
            box,
            Paint()..color = AppColors.heat(_shades[level]),
          );
        }
        if (day == selected || (selected == null && day == today)) {
          canvas.drawRRect(
            box.inflate(1.5),
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1.5
              ..color = AppColors.textPrimary,
          );
        }
      }

      final month = origin.add(Duration(days: w * 7 + 6));
      if (month.month != labelled && w < weeks - 1) {
        if (labelled != -1 || month.day > 6) {
          write(
            DateFormat('MMM').format(month),
            Offset(left + w * pitch, pitch * 7 + 7),
          );
        }
        labelled = month.month;
      }
    }
  }

  @override
  bool shouldRepaint(_CalendarPainter old) =>
      old.byDay != byDay ||
      old.colors != colors ||
      old.selected != selected ||
      old.today != today;
}
