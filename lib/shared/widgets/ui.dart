import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/format/money.dart';
import '../../core/icons.dart';
import '../../core/theme/app_theme.dart';

/// Anything tappable that is not a Material button. It gives under the finger
/// and is announced to screen readers as a button.
class Pressable extends StatefulWidget {
  const Pressable({
    super.key,
    required this.child,
    required this.onTap,
    this.onLongPress,
    this.label,
    this.selected,
  });

  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  /// Spoken in place of the contents, for icon-only targets.
  final String? label;
  final bool? selected;

  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> {
  bool _down = false;

  void _set(bool down) {
    if (widget.onTap != null && _down != down) setState(() => _down = down);
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      enabled: widget.onTap != null,
      selected: widget.selected,
      label: widget.label,
      excludeSemantics: widget.label != null,
      onTap: widget.label == null ? null : widget.onTap,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => _set(true),
        onTapUp: (_) => _set(false),
        onTapCancel: () => _set(false),
        onTap: widget.onTap == null
            ? null
            : () {
                Feel.tick();
                widget.onTap!();
              },
        onLongPress: widget.onLongPress,
        child: AnimatedScale(
          scale: _down ? 0.96 : 1,
          duration: Duration(milliseconds: _down ? 80 : 340),
          curve: _down ? Curves.easeOut : Motion.spring,
          child: AnimatedOpacity(
            opacity: _down ? 0.82 : 1,
            duration: const Duration(milliseconds: 90),
            child: widget.child,
          ),
        ),
      ),
    );
  }
}

/// A figure whose digits roll into place like an odometer when it changes.
class RollingAmount extends StatelessWidget {
  const RollingAmount(
    this.amount, {
    super.key,
    required this.style,
    this.format = Money.rupees,
  });

  final num amount;
  final TextStyle style;
  final String Function(num) format;

  @override
  Widget build(BuildContext context) {
    final text = format(amount);
    final still = MediaQuery.disableAnimationsOf(context);
    return Semantics(
      label: text,
      excludeSemantics: true,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Keyed from the right, so units stay units when a digit is added.
            for (var i = 0; i < text.length; i++)
              _RollingGlyph(
                text[i],
                key: ValueKey(text.length - i),
                style: style,
                still: still,
                delay: (text.length - i) * 28,
              ),
          ],
        ),
      ),
    );
  }
}

class _RollingGlyph extends StatelessWidget {
  const _RollingGlyph(
    this.glyph, {
    super.key,
    required this.style,
    required this.still,
    required this.delay,
  });

  final String glyph;
  final TextStyle style;
  final bool still;
  final int delay;

  @override
  Widget build(BuildContext context) {
    final digit = int.tryParse(glyph);
    if (digit == null || still) return Text(glyph, style: style);

    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: digit.toDouble()),
      duration: Duration(milliseconds: 620 + delay),
      curve: Curves.easeOutQuart,
      builder: (_, value, __) {
        final whole = value.floor();
        final part = value - whole;
        return ClipRect(
          child: Stack(
            alignment: Alignment.center,
            children: [
              FractionalTranslation(
                translation: Offset(0, -part),
                child: Text('$whole', style: style),
              ),
              if (part > 0)
                FractionalTranslation(
                  translation: Offset(0, 1 - part),
                  child: Text('${(whole + 1) % 10}', style: style),
                ),
            ],
          ),
        );
      },
    );
  }
}

/// A group of related things, lifted off the page.
class Panel extends StatelessWidget {
  const Panel({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(18),
  });

  final Widget child;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) => Container(
    padding: padding,
    decoration: BoxDecoration(
      color: AppColors.surface,
      borderRadius: AppShape.surfaceRadius,
    ),
    child: child,
  );
}

/// An icon on the leaf of the mark.
class LeafIcon extends StatelessWidget {
  const LeafIcon(this.icon, {super.key, this.size = 46, this.isLit = false});

  final IconData icon;
  final double size;
  final bool isLit;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      color: isLit ? AppColors.field : AppColors.drained,
      borderRadius: AppShape.leaf(size * 0.36),
    ),
    child: Icon(
      icon,
      size: size * 0.48,
      color: isLit ? AppColors.onField : AppColors.accent,
    ),
  );
}

/// The title of a tab, with room for what belongs beside it.
class PageTitle extends StatelessWidget {
  const PageTitle(this.title, {super.key, this.note, this.trailing});

  final String title;
  final String? note;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.end,
    children: [
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(
              header: true,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(title, style: AppType.display),
              ),
            ),
            if (note != null) Text(note!, style: AppType.note),
          ],
        ),
      ),
      if (trailing != null) ...[const SizedBox(width: 12), trailing!],
    ],
  );
}

/// A heading with its supporting line, and optionally one action beside it.
class SectionHeading extends StatelessWidget {
  const SectionHeading(
    this.title, {
    super.key,
    this.note,
    this.action,
    this.onAction,
  });

  final String title;
  final String? note;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Semantics(header: true, child: Text(title, style: AppType.title)),
              if (note != null) ...[
                const SizedBox(height: 3),
                Text(note!, style: AppType.note),
              ],
            ],
          ),
        ),
        if (action != null)
          Transform.translate(
            offset: const Offset(12, -11),
            child: TextButton(onPressed: onAction, child: Text(action!)),
          ),
      ],
    );
  }
}

/// A single choice among a few, drawn as one control.
class SegmentedChoice<T> extends StatelessWidget {
  const SegmentedChoice({
    super.key,
    required this.options,
    required this.value,
    required this.onChanged,
  });

  final Map<T, String> options;
  final T value;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    final keys = options.keys.toList();
    final index = keys.indexOf(value);
    return LayoutBuilder(
      builder: (context, box) => _build(context, keys, index, box.maxWidth),
    );
  }

  /// One size for every label, small enough for the longest, so that no option
  /// looks less important than another.
  double _labelSize(BuildContext context, List<T> keys, double width) {
    final scaler = MediaQuery.textScalerOf(context);
    final room = (width - 8) / keys.length - 12;
    final longest = keys
        .map((key) {
          final text = TextPainter(
            text: TextSpan(
              text: options[key],
              style: AppType.button.copyWith(fontSize: 15.5),
            ),
            textScaler: scaler,
            textDirection: TextDirection.ltr,
          )..layout();
          return text.width;
        })
        .reduce(math.max);
    return longest > room ? 15.5 * room / longest : 15.5;
  }

  Widget _build(BuildContext context, List<T> keys, int index, double width) {
    final labelSize = _labelSize(context, keys, width);
    return Container(
      height: 52,
      padding: const EdgeInsets.all(5),
      decoration: BoxDecoration(
        color: AppColors.surface2,
        borderRadius: BorderRadius.circular(26),
      ),
      child: Stack(
        children: [
          AnimatedAlign(
            duration: Motion.settle,
            curve: Motion.out,
            alignment: Alignment(
              keys.length == 1 ? 0 : -1 + 2 * index / (keys.length - 1),
              0,
            ),
            child: FractionallySizedBox(
              widthFactor: 1 / keys.length,
              heightFactor: 1,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: AppColors.now.isDark
                      ? AppColors.accent
                      : AppColors.surface,
                  borderRadius: BorderRadius.circular(21),
                ),
              ),
            ),
          ),
          Row(
            children: [
              for (final key in keys)
                Expanded(
                  child: Semantics(
                    button: true,
                    selected: key == value,
                    inMutuallyExclusiveGroup: true,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () {
                        Feel.tick();
                        onChanged(key);
                      },
                      child: Container(
                        alignment: Alignment.center,
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                        child: AnimatedDefaultTextStyle(
                          duration: const Duration(milliseconds: 200),
                          style: AppType.button.copyWith(
                            fontSize: labelSize,
                            color: key == value
                                ? (AppColors.now.isDark
                                      ? AppColors.onAccent
                                      : AppColors.accent)
                                : AppColors.textSecondary,
                          ),
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(options[key]!, maxLines: 1),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// What a screen shows before it has anything: what will be here, and the one
/// thing to do about it.
class EmptyNote extends StatelessWidget {
  const EmptyNote({
    super.key,
    required this.title,
    required this.body,
    this.action,
    this.onAction,
  });

  final String title;
  final String body;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 48, 20, 48),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          const _BlankPages(),
          const SizedBox(height: 26),
          Text(title, style: AppType.headline),
          const SizedBox(height: 8),
          Text(
            body,
            style: AppType.body.copyWith(color: AppColors.textSecondary),
          ),
          if (action != null) ...[
            const SizedBox(height: 24),
            FilledButton(onPressed: onAction, child: Text(action!)),
          ],
        ],
      ),
    );
  }
}

/// Two empty leaves of the ledger, drawn from the mark.
class _BlankPages extends StatelessWidget {
  const _BlankPages();

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final right in [false, true])
          Container(
            width: 58,
            height: 74,
            margin: const EdgeInsets.only(right: 5),
            padding: const EdgeInsets.fromLTRB(13, 20, 13, 0),
            decoration: BoxDecoration(
              color: right ? AppColors.field : AppColors.drained,
              borderRadius: right ? AppShape.leaf(20) : AppShape.leafRight(20),
            ),
            child: Column(
              children: [
                for (var line = 0; line < 3; line++)
                  Container(
                    height: 4,
                    margin: const EdgeInsets.only(bottom: 9),
                    decoration: BoxDecoration(
                      color: right
                          ? AppColors.onField.withValues(alpha: 0.5)
                          : AppColors.accent.withValues(alpha: 0.35),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
              ],
            ),
          ),
      ],
    ),
  );
}

/// Bottom sheet frame: a grip, safe areas, and room for the keyboard.
Future<T?> showAppSheet<T>(BuildContext context, WidgetBuilder builder) {
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (sheet) => Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(sheet).bottom),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 44,
              height: 5,
              margin: const EdgeInsets.only(top: 10, bottom: 6),
              decoration: BoxDecoration(
                color: AppColors.border,
                borderRadius: BorderRadius.circular(3),
              ),
            ),
            Flexible(child: builder(sheet)),
          ],
        ),
      ),
    ),
  );
}

void showNote(
  BuildContext context,
  String message, {
  String? action,
  VoidCallback? onAction,
  bool isError = false,
}) {
  if (isError) Feel.warn();
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Row(
          children: [
            if (isError) ...[
              const Icon(AppIcons.warning, size: 21, color: Color(0xFFFF8A80)),
              const SizedBox(width: 10),
            ],
            Expanded(child: Text(message)),
          ],
        ),
        duration: Duration(seconds: action != null || isError ? 6 : 3),
        action: action == null
            ? null
            : SnackBarAction(label: action, onPressed: onAction ?? () {}),
      ),
    );
}

/// An error shown inside a sheet, where a snack bar would be hidden behind it.
class ProblemLine extends StatelessWidget {
  const ProblemLine(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Text(text, style: AppType.note.copyWith(color: AppColors.red)),
    ),
  );
}

Future<bool> confirmDialog(
  BuildContext context, {
  required String title,
  required String body,
  required String confirm,
  String cancel = 'Cancel',
}) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (dialog) => AlertDialog(
      title: Text(title),
      content: Text(body),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialog, false),
          style: TextButton.styleFrom(foregroundColor: AppColors.textPrimary),
          child: Text(cancel),
        ),
        TextButton(
          onPressed: () => Navigator.pop(dialog, true),
          style: TextButton.styleFrom(foregroundColor: AppColors.red),
          child: Text(confirm),
        ),
      ],
    ),
  );
  return result ?? false;
}

/// Fades the bottom of a scrolling area, so text cut by a button below reads as
/// more to scroll and not as a fault.
class SoftEdge extends StatelessWidget {
  const SoftEdge({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => ShaderMask(
    shaderCallback: (bounds) => LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: const [Color(0xFF000000), Color(0x00000000)],
      stops: [1 - 28 / math.max(bounds.height, 29), 1],
    ).createShader(bounds),
    blendMode: BlendMode.dstIn,
    child: child,
  );
}
