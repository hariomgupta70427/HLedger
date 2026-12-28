import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';

import '../../core/format/money.dart';
import '../../core/icons.dart';
import '../../core/theme/app_theme.dart';
import '../widgets/ui.dart';

/// What the tank says while a spend is being tried on it.
typedef TankTrial = ({double left, String caption, String detail});

/// Today's money as a level that falls as it is spent.
///
/// Slide across it to try a spend before making it: the level drops by that
/// much, and the caption says what it would do to tomorrow.
class DayTank extends StatefulWidget {
  const DayTank({
    super.key,
    required this.amount,
    required this.caption,
    required this.level,
    this.isOver = false,
    this.facts = const [],
    this.onTap,
    this.trialLimit = 0,
    this.trial,
    this.showHint = false,
    this.onTried,
    this.figureSize = 74,
  });

  final double amount;
  final String caption;

  /// How full it is, 0 to 1.
  final double level;
  final bool isOver;
  final List<(String, String)> facts;
  final VoidCallback? onTap;

  /// The spend a slide across the whole width stands for. Zero turns it off.
  final double trialLimit;
  final TankTrial Function(double spend)? trial;
  final bool showHint;
  final VoidCallback? onTried;
  final double figureSize;

  @override
  State<DayTank> createState() => _DayTankState();
}

class _DayTankState extends State<DayTank> with TickerProviderStateMixin {
  late final AnimationController _level = AnimationController.unbounded(
    vsync: this,
  );

  /// Runs from 1 to 0 after the level moves, and carries the ripple with it.
  late final AnimationController _ripple = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2600),
  );
  double? _spend;
  final _tank = GlobalKey();
  final _figure = GlobalKey();
  double _dragged = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _settle();
  }

  @override
  void didUpdateWidget(DayTank old) {
    super.didUpdateWidget(old);
    if (old.level != widget.level && _spend == null) _settle();
  }

  @override
  void dispose() {
    _level.dispose();
    _ripple.dispose();
    super.dispose();
  }

  /// [level], moved off the figure if the line would come to rest across it: cut
  /// digits look like a fault. Passing through while moving is fine.
  double _clearOfFigure(double level) {
    final tank = _tank.currentContext?.findRenderObject() as RenderBox?;
    final figure = _figure.currentContext?.findRenderObject() as RenderBox?;
    if (tank == null || figure == null || !tank.hasSize || level >= 0.999) {
      return level;
    }
    final height = tank.size.height;
    final top = figure.localToGlobal(Offset.zero, ancestor: tank).dy;
    final above = 1 - (top + 5) / height;
    final below = 1 - (top + figure.size.height - 1) / height;
    if (level <= below || level >= above) return level;
    return level - below < above - level ? below : above;
  }

  /// The level needs the laid-out figure, so it settles after the frame.
  void _settle() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (mounted && _spend == null) _pour(_clearOfFigure(widget.level));
  });

  void _pour(double to) {
    if (Motion.still(context)) {
      _level.value = to;
      return;
    }
    _level.animateWith(
      SpringSimulation(
        const SpringDescription(mass: 1, stiffness: 46, damping: 9),
        _level.value,
        to,
        0,
      ),
    );
    _ripple.forward(from: 0);
  }

  double get _step => switch (widget.trialLimit) {
    > 20000 => 500,
    > 4000 => 100,
    > 1000 => 50,
    _ => 10,
  };

  void _try(double spend) {
    final before = _spend ?? 0;
    if (spend == before && _spend != null) return;
    final crossed = before <= widget.amount && spend > widget.amount;
    crossed ? Feel.warn() : Feel.tick();
    setState(() => _spend = spend);
    final full = widget.level <= 0 ? 0.0 : widget.amount / widget.level;
    final to = full == 0 ? 0.0 : (widget.amount - spend) / full;
    _level.value = to.clamp(0.0, 1.0);
    if (!_ripple.isAnimating && !Motion.still(context)) {
      _ripple.forward(from: 0.35);
    }
  }

  void _drag(double dx, double width) {
    _dragged = math.max(0, _dragged + dx);
    final raw = _dragged / (width * 0.8) * widget.trialLimit;
    _try((raw / _step).round() * _step);
  }

  void _release() {
    if (_spend == null) return;
    if ((_spend ?? 0) > 0) widget.onTried?.call();
    setState(() => _spend = null);
    _dragged = 0;
    _settle();
  }

  @override
  Widget build(BuildContext context) {
    final spend = _spend;
    final trial = spend != null && spend > 0 ? widget.trial?.call(spend) : null;
    final over = trial == null ? widget.isOver : trial.left < 0;
    final canTry = widget.trialLimit > 0 && widget.trial != null;

    Widget face(Color ink, Color quiet, {Key? figure}) => _Face(
      figureKey: figure,
      amount: trial == null ? widget.amount : trial.left.abs(),
      caption: trial?.caption ?? widget.caption,
      detail: trial?.detail,
      facts: widget.facts,
      hint: canTry && widget.showHint && trial == null,
      rolls: trial == null,
      size: widget.figureSize,
      ink: ink,
      quiet: quiet,
    );

    final c = AppColors.now;
    final overInk = c.red;
    return Semantics(
      container: true,
      button: widget.onTap != null,
      label: '${Money.rupees(widget.amount)} ${widget.caption}',
      value: [for (final (l, v) in widget.facts) '$l $v'].join(', '),
      hint: widget.onTap == null ? null : 'Opens the budget',
      onTap: widget.onTap,
      child: ExcludeSemantics(
        child: LayoutBuilder(
          builder: (context, box) => GestureDetector(
            onTap: widget.onTap == null
                ? null
                : () {
                    Feel.press();
                    widget.onTap!();
                  },
            onHorizontalDragUpdate: canTry
                ? (d) => _drag(d.delta.dx, box.maxWidth)
                : null,
            onHorizontalDragEnd: canTry ? (_) => _release() : null,
            onHorizontalDragCancel: canTry ? _release : null,
            child: ClipRRect(
              borderRadius: AppShape.leaf(38),
              child: ColoredBox(
                key: _tank,
                color: over
                    ? Color.lerp(c.surface, c.red, c.isDark ? 0.18 : 0.1)!
                    : c.drained,
                child: Stack(
                  children: [
                    face(
                      over ? overInk : c.ink,
                      over ? overInk : c.quiet,
                      figure: _figure,
                    ),
                    // The same words again in white, cut to the shape of the
                    // water, so they stay readable wherever the level is.
                    Positioned.fill(
                      child: AnimatedBuilder(
                        animation: Listenable.merge([_level, _ripple]),
                        builder: (_, child) => ClipPath(
                          clipper: _Water(_level.value, _ripple.value),
                          child: child,
                        ),
                        child: ColoredBox(
                          color: c.field,
                          child: face(
                            AppColors.onField,
                            AppColors.onField.withValues(alpha: 0.86),
                          ),
                        ),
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

class _Face extends StatelessWidget {
  const _Face({
    required this.figureKey,
    required this.amount,
    required this.caption,
    required this.detail,
    required this.facts,
    required this.hint,
    required this.rolls,
    required this.size,
    required this.ink,
    required this.quiet,
  });

  final Key? figureKey;
  final double amount;
  final String caption;
  final String? detail;
  final List<(String, String)> facts;
  final bool hint;
  final bool rolls;
  final double size;
  final Color ink;
  final Color quiet;

  @override
  Widget build(BuildContext context) {
    final style = AppType.figure(size, color: ink);
    final large = MediaQuery.textScalerOf(context).scale(1) > 1.3;
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 26, 24, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(caption, style: AppType.title.copyWith(color: ink)),
          const SizedBox(height: 6),
          Align(
            key: figureKey,
            alignment: Alignment.centerLeft,
            child: rolls
                ? RollingAmount(amount, style: style)
                : FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(Money.rupees(amount), style: style),
                  ),
          ),
          ConstrainedBox(
            constraints: BoxConstraints(minHeight: facts.isEmpty ? 40 : 66),
            child: detail != null
                ? Text(detail!, style: AppType.note.copyWith(color: quiet))
                : hint
                ? Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(AppIcons.slide, size: 19, color: quiet),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Slide across to try a spend first',
                          style: AppType.note.copyWith(color: quiet),
                        ),
                      ),
                    ],
                  )
                : null,
          ),
          if (large)
            for (final (label, value) in facts)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        label,
                        style: AppType.note.copyWith(color: quiet),
                      ),
                    ),
                    Text(value, style: AppType.figure(15, color: ink)),
                  ],
                ),
              )
          else
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final (index, (label, value)) in facts.indexed) ...[
                  if (index > 0) const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        FittedBox(
                          child: Text(
                            value,
                            style: AppType.figure(19, color: ink),
                          ),
                        ),
                        Text(
                          label,
                          style: AppType.note.copyWith(
                            fontSize: 13.5,
                            height: 1.2,
                            color: quiet,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
        ],
      ),
    );
  }
}

class _Water extends CustomClipper<Path> {
  const _Water(this.level, this.time);

  final double level;
  final double time;

  @override
  Path getClip(Size size) {
    if (level <= 0.001) return Path();
    final surface = size.height * (1 - level.clamp(0.0, 1.0));
    // Flat when full or still: a lasting wave would only cost battery.
    final height = level >= 0.999 ? 0.0 : 2.5 + 13 * math.pow(1 - time, 2);
    final path = Path()..moveTo(0, size.height);
    for (var x = 0.0; x <= size.width + 4; x += 4) {
      final along = x / size.width * 2 * math.pi;
      path.lineTo(
        x,
        surface +
            height *
                (math.sin(along * 1.15 + time * 13) * 0.7 +
                    math.sin(along * 2.1 - time * 9) * 0.3),
      );
    }
    return path
      ..lineTo(size.width, size.height)
      ..close();
  }

  @override
  bool shouldReclip(_Water old) => old.level != level || old.time != time;
}
