import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// What the phone does under the finger. One place, so that the same act always
/// feels the same, and so that one switch turns it off.
class Feel {
  Feel._();

  static bool enabled = true;

  /// Passing a step: a digit, a day on a chart, a tab.
  static void tick() {
    if (enabled) HapticFeedback.selectionClick();
  }

  /// Taking hold of something.
  static void press() {
    if (enabled) HapticFeedback.lightImpact();
  }

  /// Something was saved. Two beats, so it is told apart from a tap.
  static Future<void> done() async {
    if (!enabled) return;
    await HapticFeedback.mediumImpact();
    await Future<void>.delayed(const Duration(milliseconds: 90));
    await HapticFeedback.lightImpact();
  }

  /// Crossing a limit, or removing something.
  static void warn() {
    if (enabled) HapticFeedback.heavyImpact();
  }
}

class Motion {
  Motion._();

  static const quick = Duration(milliseconds: 160);
  static const settle = Duration(milliseconds: 420);

  static const out = Cubic(0.16, 1, 0.3, 1);
  static const spring = Cubic(0.34, 1.4, 0.5, 1);

  static bool still(BuildContext context) =>
      MediaQuery.disableAnimationsOf(context);
}

/// Lets the sections of a screen arrive one after another, once.
class Arrive extends StatefulWidget {
  const Arrive({super.key, required this.order, required this.child});

  final int order;
  final Widget child;

  @override
  State<Arrive> createState() => _ArriveState();
}

class _ArriveState extends State<Arrive> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: Duration(milliseconds: 520 + widget.order.clamp(0, 6) * 70),
  );
  late final Animation<double> _progress = CurvedAnimation(
    parent: _controller,
    curve: Interval(widget.order.clamp(0, 6) * 0.09, 1, curve: Motion.out),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (Motion.still(context)) {
      _controller.value = 1;
    } else if (_controller.value == 0) {
      _controller.forward();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _progress,
    child: widget.child,
    builder: (_, child) => Opacity(
      opacity: 0.25 + 0.75 * _progress.value,
      child: Transform.translate(
        offset: Offset(0, 26 * (1 - _progress.value)),
        child: child,
      ),
    ),
  );
}
