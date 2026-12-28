import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../core/icons.dart';
import '../../core/theme/app_theme.dart';
import '../../shared/widgets/ui.dart';
import 'app_shell.dart';

/// Tabs and the add button, floating over the page within reach of a thumb.
class Dock extends StatefulWidget {
  const Dock({
    super.key,
    required this.current,
    required this.onSelect,
    required this.onAdd,
    required this.waiting,
    required this.slide,
    required this.onSlideStart,
    required this.onSlide,
    required this.onSlideEnd,
  });

  final AppTab current;
  final ValueChanged<AppTab> onSelect;
  final VoidCallback onAdd;

  /// Page position while a finger moves between tabs, null at rest.
  final ValueListenable<double?> slide;
  final ValueChanged<DragStartDetails> onSlideStart;

  /// How far the finger moved along the bar, in tabs.
  final ValueChanged<double> onSlide;
  final VoidCallback onSlideEnd;

  /// Payments to review, marked on Khaata.
  final int waiting;

  /// Room a scrolling page leaves so its end can clear the dock.
  static double clearance(BuildContext context) =>
      MediaQuery.paddingOf(context).bottom + 28;

  @override
  State<Dock> createState() => _DockState();
}

class _DockState extends State<Dock> with SingleTickerProviderStateMixin {
  late final AnimationController _move = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 460),
    value: 1,
  );
  late int _from = widget.current.index;

  static const _items = {
    AppTab.home: ('Home', AppIcons.home, AppIcons.homeOn),
    AppTab.khaata: ('Khaata', AppIcons.khaata, AppIcons.khaataOn),
    AppTab.insights: ('Insights', AppIcons.insights, AppIcons.insightsOn),
    AppTab.munshi: ('Munshi', AppIcons.munshi, AppIcons.munshiOn),
    AppTab.tasks: ('Tasks', AppIcons.tasks, AppIcons.tasksOn),
  };

  @override
  void didUpdateWidget(Dock old) {
    super.didUpdateWidget(old);
    if (old.current == widget.current) return;
    if (widget.slide.value != null) {
      // The mark is already under the finger.
      _from = widget.current.index;
      _move.value = 1;
      return;
    }
    _from = old.current.index;
    Motion.still(context) ? _move.value = 1 : _move.forward(from: 0);
  }

  @override
  void dispose() {
    _move.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.now;
    final bar = c.isDark ? c.surface2 : c.ink;
    final lit = c.rang.bright;
    final onBar = c.isDark ? c.quiet : const Color(0xFFB4C2BE);
    return DecoratedBox(
      // Lets the page fade out under the dock instead of being cut by it.
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [c.background.withValues(alpha: 0), c.background],
          stops: const [0, 0.62],
        ),
      ),
      child: SafeArea(
        top: false,
        minimum: const EdgeInsets.only(bottom: 12),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 18, 14, 0),
          child: Row(
            children: [
              Expanded(
                child: LayoutBuilder(
                  builder: (_, box) => GestureDetector(
                    onHorizontalDragStart: widget.onSlideStart,
                    onHorizontalDragUpdate: (d) => widget.onSlide(
                      d.delta.dx / ((box.maxWidth - 16) / _items.length),
                    ),
                    onHorizontalDragEnd: (_) => widget.onSlideEnd(),
                    onHorizontalDragCancel: widget.onSlideEnd,
                    child: Container(
                      height: 66,
                      decoration: ShapeDecoration(
                        color: bar,
                        shape: const StadiumBorder(),
                      ),
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      child: AnimatedBuilder(
                        animation: Listenable.merge([_move, widget.slide]),
                        builder: (_, child) => CustomPaint(
                          painter: _Blob(
                            from: _from,
                            to: widget.current.index,
                            time: _move.value,
                            slide: widget.slide.value,
                            color: lit,
                          ),
                          child: child,
                        ),
                        child: Row(
                          children: [
                            for (final MapEntry(key: tab, value: item)
                                in _items.entries)
                              Expanded(
                                child: _tab(tab, item, c.rang.deep, onBar),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Pressable(
                label: widget.current == AppTab.tasks
                    ? 'Add a task'
                    : 'Add an entry',
                onTap: widget.onAdd,
                child: Container(
                  width: 66,
                  height: 66,
                  decoration: BoxDecoration(
                    color: c.field,
                    borderRadius: AppShape.leaf(33),
                  ),
                  child: const Icon(
                    AppIcons.add,
                    size: 27,
                    color: AppColors.onField,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _tab(
    AppTab tab,
    (String, IconData, IconData) item,
    Color onLit,
    Color onBar,
  ) {
    final (label, icon, iconOn) = item;
    final on = tab == widget.current;
    final waiting = tab == AppTab.khaata ? widget.waiting : 0;
    // One size for all five, small enough for the longest on a narrow phone.
    final slot = (MediaQuery.sizeOf(context).width - 120) / _items.length;
    final size = math.min(
      MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.15).scale(12.5),
      slot / 3.7,
    );
    return Pressable(
      selected: on,
      label: waiting > 0 ? '$label, $waiting to review' : label,
      onTap: () => widget.onSelect(tab),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          SizedBox(
            height: 30,
            child: Badge(
              isLabelVisible: waiting > 0 && !on,
              smallSize: 9,
              backgroundColor: AppColors.now.rang.bright,
              child: Icon(
                on ? iconOn : icon,
                size: 22,
                color: on ? onLit : onBar,
              ),
            ),
          ),
          const SizedBox(height: 3),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 3),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                label,
                maxLines: 1,
                textScaler: TextScaler.noScaling,
                style: AppType.note.copyWith(
                  fontSize: size,
                  height: 1.1,
                  fontWeight: on ? FontWeight.w600 : FontWeight.w500,
                  color: on ? const Color(0xFFFFFFFF) : onBar,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The mark behind the current tab. Its front edge leaves first and its back
/// edge follows, so it stretches towards where it is going.
class _Blob extends CustomPainter {
  const _Blob({
    required this.from,
    required this.to,
    required this.time,
    required this.slide,
    required this.color,
  });

  final int from;
  final int to;
  final double time;
  final double? slide;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final slot = size.width / AppTab.values.length;
    const half = 23.0;
    var lead = Curves.easeOutQuart.transform(time);
    var trail = Curves.easeInOutCubic.transform(time);
    var a = (from + 0.5) * slot;
    var b = (to + 0.5) * slot;
    if (slide case final at?) {
      final part = at - at.floor();
      a = (at.floor() + 0.5) * slot;
      b = a + slot;
      lead = 1 - (1 - part) * (1 - part);
      trail = part * part;
    }
    final front = a + (b - a) * lead;
    final back = a + (b - a) * trail;
    final left = (front < back ? front : back) - half;
    final right = (front < back ? back : front) + half;
    final squash = ((right - left - half * 2) / slot).clamp(0.0, 1.0) * 5;
    canvas.drawRRect(
      RRect.fromLTRBR(
        left,
        8 + squash,
        right,
        40 - squash,
        const Radius.circular(16),
      ),
      Paint()..color = color,
    );
  }

  @override
  bool shouldRepaint(_Blob old) =>
      old.time != time ||
      old.slide != slide ||
      old.to != to ||
      old.color != color;
}
