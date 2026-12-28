import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/format/money.dart';
import '../../core/theme/app_theme.dart';
import '../../services/insights_engine.dart';

/// Where the month's money came from and where it went, as streams whose width
/// is the amount. Touch a stream to follow it.
class MoneyFlow extends StatefulWidget {
  const MoneyFlow({
    super.key,
    required this.received,
    required this.categories,
    required this.onOpen,
  });

  final double received;
  final List<CategorySpend> categories;
  final ValueChanged<String> onOpen;

  @override
  State<MoneyFlow> createState() => _MoneyFlowState();
}

class FlowEnd {
  const FlowEnd(this.label, this.amount, {this.isKept = false});

  final String label;
  final double amount;
  final bool isKept;
}

/// The streams' ends, largest spend first and what was kept last. At most five
/// categories: a sixth would be too thin to follow.
List<FlowEnd> flowEnds(double received, List<CategorySpend> categories) {
  final spent = categories.fold(0.0, (sum, c) => sum + c.amount);
  final total = math.max(received, spent);
  if (total <= 0) return const [];
  final shown = categories
      .where((c) => c.amount / total >= 0.03)
      .take(categories.length == 6 ? 6 : 5)
      .toList();
  final rest = spent - shown.fold(0.0, (sum, c) => sum + c.amount);
  return [
    for (final c in shown) FlowEnd(c.category, c.amount),
    if (rest > 0.5) FlowEnd('Everything else', rest),
    if (received > spent)
      FlowEnd('Still with you', received - spent, isKept: true),
  ];
}

/// Top edge of each stream where it ends, beside its own label where it can. A
/// wide one takes the room it needs and moves its neighbours along.
List<double> _streamTops(List<FlowEnd> ends, double total, double height) {
  final slot = height / ends.length;
  final scale = height * _flowShare / total;
  final tops = <double>[];
  var floor = 0.0;
  for (final (index, end) in ends.indexed) {
    final width = end.amount * scale;
    tops.add(math.max(floor, slot * (index + 0.5) - width / 2));
    floor = tops.last + width + 2;
  }
  var ceiling = height;
  for (var index = ends.length - 1; index >= 0; index--) {
    tops[index] = math.min(tops[index], ceiling - ends[index].amount * scale);
    ceiling = tops[index] - 2;
  }
  return tops;
}

/// Middle of each label: its stream's middle, or as near as its neighbours let
/// it be, each [row] apart.
List<double> _labelMiddles(
  List<FlowEnd> ends,
  double total,
  double height,
  double row,
) {
  final tops = _streamTops(ends, total, height);
  final scale = height * _flowShare / total;
  final middles = [
    for (final (index, end) in ends.indexed)
      tops[index] + end.amount * scale / 2,
  ];
  var least = row / 2;
  for (var index = 0; index < middles.length; index++) {
    middles[index] = math.max(middles[index], least);
    least = middles[index] + row;
  }
  var most = height - row / 2;
  for (var index = middles.length - 1; index >= 0; index--) {
    middles[index] = math.min(middles[index], most);
    most = middles[index] - row;
  }
  return middles;
}

/// Part of the height that is money; the rest is the space between streams.
const _flowShare = 0.7;

class _MoneyFlowState extends State<MoneyFlow>
    with SingleTickerProviderStateMixin {
  late final AnimationController _run = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1300),
  );
  int? _picked;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (Motion.still(context)) {
      _run.value = 1;
    } else if (_run.value == 0) {
      _run.forward();
    }
  }

  @override
  void dispose() {
    _run.dispose();
    super.dispose();
  }

  void _pick(int index) {
    Feel.tick();
    setState(() => _picked = _picked == index ? null : index);
  }

  @override
  Widget build(BuildContext context) {
    final ends = flowEnds(widget.received, widget.categories);
    if (ends.isEmpty) return const SizedBox.shrink();
    final spent = widget.categories.fold(0.0, (sum, c) => sum + c.amount);
    final short = math.max(0.0, spent - widget.received);
    final total = math.max(widget.received, spent);
    final rowHeight =
        50.0 * MediaQuery.textScalerOf(context).scale(1).clamp(1, 1.5);
    final height = math.max(ends.length * rowHeight, 210.0);
    final middles = _labelMiddles(ends, total, height, rowHeight);
    final picked = _picked != null && _picked! < ends.length ? _picked : null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 18,
          runSpacing: 4,
          children: [
            if (widget.received > 0)
              _source('Came in', widget.received, AppColors.field),
            if (short > 0)
              _source(
                widget.received > 0 ? 'From before' : 'From what you had',
                short,
                AppColors.red,
              ),
          ],
        ),
        const SizedBox(height: 14),
        SizedBox(
          height: height,
          child: Row(
            children: [
              Expanded(
                flex: 9,
                child: ExcludeSemantics(
                  child: AnimatedBuilder(
                    animation: _run,
                    builder: (_, __) => CustomPaint(
                      size: Size.infinite,
                      painter: _FlowPainter(
                        ends: ends,
                        middles: middles,
                        total: total,
                        received: widget.received,
                        picked: picked,
                        time: Curves.easeInOutCubic.transform(_run.value),
                        colors: AppColors.now,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 4),
              Expanded(
                flex: 10,
                child: Stack(
                  children: [
                    for (final (index, end) in ends.indexed)
                      Positioned(
                        left: 0,
                        right: 0,
                        top: middles[index] - rowHeight / 2,
                        height: rowHeight,
                        child: _label(index, end, total, picked),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _source(String label, double amount, Color color) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: 11,
        height: 15,
        decoration: BoxDecoration(color: color, borderRadius: AppShape.leaf(5)),
      ),
      const SizedBox(width: 7),
      Text('$label ', style: AppType.note),
      Text(Money.rupees(amount), style: AppType.figure(15)),
    ],
  );

  Widget _label(int index, FlowEnd end, double total, int? picked) {
    final dim = picked != null && picked != index;
    final share = (end.amount / total * 100).round();
    final canOpen = !end.isKept && end.label != 'Everything else';
    return Semantics(
      button: true,
      selected: picked == index,
      label: '${end.label}, ${Money.rupees(end.amount)}, $share percent',
      excludeSemantics: true,
      onTap: () => _pick(index),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => picked == index && canOpen
            ? widget.onOpen(end.label)
            : _pick(index),
        child: AnimatedOpacity(
          opacity: dim ? 0.4 : 1,
          duration: Motion.quick,
          child: Align(
            alignment: Alignment.centerLeft,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    Money.rupees(end.amount),
                    style: AppType.figure(
                      16.5,
                      color: end.isKept ? AppColors.green : null,
                    ),
                  ),
                  Text(
                    picked == index && canOpen
                        ? '$share%, tap to open'
                        : end.label,
                    style: AppType.note.copyWith(height: 1.15),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _FlowPainter extends CustomPainter {
  const _FlowPainter({
    required this.ends,
    required this.middles,
    required this.total,
    required this.received,
    required this.picked,
    required this.time,
    required this.colors,
  });

  final List<FlowEnd> ends;
  final List<double> middles;
  final double total;
  final double received;
  final int? picked;
  final double time;
  final Palette colors;

  static const _trunk = 12.0;
  static const _gap = 3.0;

  @override
  void paint(Canvas canvas, Size size) {
    // Streams keep their true widths, so the trunk is as tall as its streams.
    final scale = size.height * _flowShare / total;
    final trunkHeight = total * scale;
    final trunkTop = (size.height - trunkHeight) / 2;
    final fromIncome = math.min(received, total) * scale;

    void trunk(double top, double height, Color color) {
      if (height <= 0.5) return;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(0, top, _trunk, height),
          const Radius.circular(5),
        ),
        Paint()..color = color,
      );
    }

    trunk(trunkTop, fromIncome, colors.field);
    trunk(
      trunkTop + fromIncome + _gap,
      trunkHeight - fromIncome - _gap,
      colors.red,
    );

    canvas.save();
    canvas.clipRect(Rect.fromLTWH(0, 0, size.width * time, size.height));
    final rights = _streamTops(ends, total, size.height);
    var left = trunkTop;
    for (final (index, end) in ends.indexed) {
      final width = end.amount * scale;
      final right = rights[index];
      final x0 = _trunk + _gap;
      final x1 = size.width - 16;
      final mid = x0 + (x1 - x0) * 0.52;
      final stream = Path()
        ..moveTo(x0, left)
        ..cubicTo(mid, left, mid, right, x1, right)
        ..lineTo(x1, right + math.max(width, 1.5))
        ..cubicTo(
          mid,
          right + width,
          mid,
          left + width,
          x0,
          left + math.max(width, 1.5),
        )
        ..close();
      final base = end.isKept
          ? colors.green
          : Color.lerp(colors.field, colors.accent, colors.isDark ? 0.35 : 0)!;
      final strength = picked == index
          ? 0.95
          : picked != null
          ? 0.16
          : end.isKept
          ? 0.5
          : 0.74 - 0.42 * index / math.max(1, ends.length - 1);
      canvas.drawPath(
        stream,
        Paint()..color = base.withValues(alpha: strength),
      );
      final label = middles[index];
      final near = label.clamp(right + 1, right + math.max(width - 1, 1));
      canvas.drawLine(
        Offset(x1 + 2, near.toDouble()),
        Offset(size.width, label),
        Paint()
          ..color = colors.quiet.withValues(alpha: 0.6)
          ..strokeWidth = 1.4
          ..strokeCap = StrokeCap.round,
      );
      left += width;
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_FlowPainter old) =>
      old.time != time ||
      old.picked != picked ||
      old.colors != colors ||
      old.ends != ends;
}
