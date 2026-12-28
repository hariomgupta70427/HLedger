import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/format/money.dart';
import '../../core/theme/app_theme.dart';
import '../../services/insights_engine.dart';

/// Everyday spending so far against last month, with where it is heading.
///
/// Drag across it to read any day. The two lines share one axis, so the gap
/// between them is money, not decoration.
class PaceChart extends StatefulWidget {
  const PaceChart({super.key, required this.insights, this.height = 210});

  final LedgerInsights insights;
  final double height;

  @override
  State<PaceChart> createState() => _PaceChartState();
}

class _PaceChartState extends State<PaceChart>
    with SingleTickerProviderStateMixin {
  late final AnimationController _reveal = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1200),
  );
  int? _day;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _reveal.value = 1;
    } else if (!_reveal.isAnimating && _reveal.value == 0) {
      _reveal.forward();
    }
  }

  @override
  void dispose() {
    _reveal.dispose();
    super.dispose();
  }

  void _scrub(double dx, double width) {
    final days = widget.insights.daysInMonth;
    final day = (dx / width * (days - 1)).round().clamp(0, days - 1) + 1;
    if (day == _day) return;
    Feel.tick();
    setState(() => _day = day);
  }

  @override
  Widget build(BuildContext context) {
    final i = widget.insights;
    final day = _day ?? i.now.day;
    final e = i.everyday;
    final current = day <= e.pace.length ? e.pace[day - 1] : null;
    final before = e.lastPace.isEmpty
        ? null
        : e.lastPace[math.min(day, e.lastPace.length) - 1];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: _Reading(
                label: _day == null ? 'So far' : 'By day $day',
                amount: current,
                color: AppColors.accent,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: e.lastPace.isEmpty
                  ? const SizedBox.shrink()
                  : _Reading(
                      label: 'Last month',
                      amount: before,
                      color: AppColors.textSecondary,
                    ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: e.projected == null || _day != null
                  ? const SizedBox.shrink()
                  : _Reading(
                      label: 'Heading for',
                      amount: e.projected,
                      color: AppColors.textPrimary,
                      dashed: true,
                    ),
            ),
          ],
        ),
        const SizedBox(height: 18),
        Semantics(
          label:
              'Everyday spending this month: ${Money.rupees(e.total)} so far'
              '${before == null ? '' : ', against ${Money.rupees(e.lastByNow!)} by this day last month'}'
              '${e.projected == null ? '' : '. Heading for ${Money.rupees(e.projected!)}'}.',
          child: LayoutBuilder(
            builder: (_, box) => GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapDown: (d) => _scrub(d.localPosition.dx, box.maxWidth),
              onTapUp: (_) => setState(() => _day = null),
              onHorizontalDragUpdate: (d) =>
                  _scrub(d.localPosition.dx, box.maxWidth),
              onHorizontalDragEnd: (_) => setState(() => _day = null),
              onHorizontalDragCancel: () => setState(() => _day = null),
              child: AnimatedBuilder(
                animation: _reveal,
                builder: (_, __) => CustomPaint(
                  size: Size(box.maxWidth, widget.height),
                  painter: _PacePainter(
                    i,
                    _day,
                    Curves.easeInOutCubic.transform(_reveal.value),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _Reading extends StatelessWidget {
  const _Reading({
    required this.label,
    required this.amount,
    required this.color,
    this.dashed = false,
  });

  final String label;
  final double? amount;
  final Color color;
  final bool dashed;

  @override
  Widget build(BuildContext context) {
    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.bottomLeft,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              for (var i = 0; i < (dashed ? 2 : 1); i++)
                Container(
                  width: dashed ? 5 : 13,
                  height: 4,
                  margin: const EdgeInsets.only(right: 3),
                  color: dashed ? AppColors.accent : color,
                ),
              const SizedBox(width: 3),
              Text(label, style: AppType.note.copyWith(fontSize: 13.5)),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            amount == null ? 'Not yet' : Money.rupees(amount!),
            style: AppType.figure(19),
          ),
        ],
      ),
    );
  }
}

class _PacePainter extends CustomPainter {
  _PacePainter(this.i, this.day, this.reveal);

  final LedgerInsights i;
  late final e = i.everyday;
  final int? day;
  final double reveal;
  final Palette colors = AppColors.now;

  static const _axis = 24.0;

  @override
  void paint(Canvas canvas, Size size) {
    final plot = Size(size.width, size.height - _axis);
    final budget = e.budget;
    final top = [
      e.total,
      e.projected ?? 0,
      if (e.lastPace.isNotEmpty) e.lastPace.last,
      // A budget far above the lines would flatten them, so it only sets the
      // scale when it is close enough to matter.
      if (budget != null && budget < math.max(e.total, e.projected ?? 0) * 2)
        budget,
    ].reduce(math.max);
    if (top <= 0) return;
    final ceiling = top * 1.1;

    Offset at(int dayOfMonth, double amount) => Offset(
      (dayOfMonth - 1) / (i.daysInMonth - 1) * plot.width,
      plot.height - amount / ceiling * plot.height,
    );

    canvas.drawLine(
      Offset(0, plot.height),
      Offset(plot.width, plot.height),
      Paint()..color = AppColors.border,
    );

    if (budget != null && budget <= ceiling) {
      final y = at(1, budget).dy;
      canvas.drawLine(
        Offset(0, y),
        Offset(plot.width, y),
        Paint()..color = AppColors.textSecondary.withValues(alpha: 0.35),
      );
      _text(
        canvas,
        'Budget after bills ${Money.rupees(budget)}',
        Offset(0, y - 17),
      );
    }

    canvas.save();
    canvas.clipRect(
      Rect.fromLTWH(-6, -6, (plot.width + 12) * reveal, size.height + 12),
    );
    final points = [
      for (var d = 1; d <= e.pace.length; d++) at(d, e.pace[d - 1]),
    ];
    if (points.length > 1) {
      final under = Path()..moveTo(points.first.dx, plot.height);
      for (final p in points) {
        under.lineTo(p.dx, p.dy);
      }
      under
        ..lineTo(points.last.dx, plot.height)
        ..close();
      canvas.drawPath(under, Paint()..color = AppColors.drained);
    }
    if (e.lastPace.isNotEmpty) {
      _line(
        canvas,
        [
          for (var d = 1; d <= math.min(e.lastPace.length, i.daysInMonth); d++)
            at(d, e.lastPace[d - 1]),
        ],
        AppColors.textSecondary.withValues(alpha: 0.7),
        2,
      );
    }
    _line(canvas, points, AppColors.accent, 3.6);

    final projected = e.projected;
    if (projected != null && i.now.day < i.daysInMonth) {
      _dashes(canvas, points.last, at(i.daysInMonth, projected));
    }
    if (day == null) _marker(canvas, points.last, AppColors.accent);
    canvas.restore();

    if (day != null) {
      final x = at(day!, 0).dx;
      canvas.drawLine(
        Offset(x, 0),
        Offset(x, plot.height),
        Paint()..color = AppColors.textSecondary.withValues(alpha: 0.5),
      );
      if (e.lastPace.isNotEmpty) {
        final d = math.min(day!, e.lastPace.length);
        _marker(
          canvas,
          Offset(x, at(d, e.lastPace[d - 1]).dy),
          AppColors.textSecondary,
        );
      }
      if (day! <= e.pace.length) {
        _marker(canvas, points[day! - 1], AppColors.accent);
      }
    }

    for (final d in [1, 10, 20, i.daysInMonth]) {
      _text(
        canvas,
        '$d',
        Offset(at(d, 0).dx, plot.height + 7),
        align: d == 1 ? 0 : (d == i.daysInMonth ? 1 : 0.5),
      );
    }
  }

  void _line(Canvas canvas, List<Offset> points, Color color, double width) {
    if (points.length < 2) return;
    // Straight segments: a smoothed running total can dip, and money that has
    // been spent never comes back down.
    final path = Path()..moveTo(points.first.dx, points.first.dy);
    for (final p in points.skip(1)) {
      path.lineTo(p.dx, p.dy);
    }
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = width
        ..strokeJoin = StrokeJoin.round
        ..strokeCap = StrokeCap.round
        ..color = color,
    );
  }

  void _dashes(Canvas canvas, Offset from, Offset to) {
    final length = (to - from).distance;
    if (length <= 0) return;
    final step = (to - from) / length;
    final paint = Paint()
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round
      ..color = AppColors.accent.withValues(alpha: 0.65);
    for (var d = 9.0; d < length; d += 9) {
      canvas.drawLine(
        from + step * d,
        from + step * math.min(d + 4, length),
        paint,
      );
    }
  }

  void _marker(Canvas canvas, Offset at, Color color) {
    canvas.drawCircle(at, 10, Paint()..color = AppColors.surface);
    canvas.drawCircle(at, 6.5, Paint()..color = color);
  }

  void _text(Canvas canvas, String text, Offset at, {double align = 0}) {
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: AppType.figure(13, color: AppColors.textSecondary),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    painter.paint(canvas, at - Offset(painter.width * align, 0));
  }

  @override
  bool shouldRepaint(_PacePainter old) =>
      old.i != i ||
      old.colors != colors ||
      old.day != day ||
      old.reveal != reveal;
}
