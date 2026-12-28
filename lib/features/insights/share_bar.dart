import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';

/// A thin bar for one amount, with an optional tick such as a limit. Bars in a
/// list must share one scale, so the tick moves and the bar's meaning does not.
class ShareBar extends StatelessWidget {
  const ShareBar({
    super.key,
    required this.share,
    this.mark,
    this.isOver = false,
  });

  final double share;
  final double? mark;
  final bool isOver;

  @override
  Widget build(BuildContext context) {
    final tick = mark;
    return SizedBox(
      height: 14,
      child: LayoutBuilder(
        builder: (_, box) => Stack(
          alignment: Alignment.centerLeft,
          children: [
            Container(
              height: 8,
              decoration: BoxDecoration(
                color: AppColors.surface2,
                borderRadius: BorderRadius.circular(4),
              ),
            ),
            Container(
              height: 8,
              width: box.maxWidth * share.clamp(0.0, 1.0),
              decoration: BoxDecoration(
                color: isOver ? AppColors.red : AppColors.field,
                borderRadius: BorderRadius.circular(4),
              ),
            ),
            if (tick != null)
              Positioned(
                left: (box.maxWidth - 2) * tick.clamp(0.0, 1.0),
                top: 0,
                bottom: 0,
                child: Container(width: 2, color: AppColors.textPrimary),
              ),
          ],
        ),
      ),
    );
  }
}
