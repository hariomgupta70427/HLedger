import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/icons.dart';
import '../../core/format/money.dart';
import '../../core/theme/app_theme.dart';
import '../../services/insights_engine.dart';
import '../widgets/ui.dart';

/// The month as a map: each category's area is its share of what was spent.
class MoneyMap extends StatelessWidget {
  const MoneyMap({
    super.key,
    required this.categories,
    required this.onOpen,
    this.height = 280,
  });

  final List<CategorySpend> categories;
  final ValueChanged<String> onOpen;
  final double height;

  @override
  Widget build(BuildContext context) {
    // Below a few percent a tile cannot hold its own label, so the tail is
    // listed as one tile instead of drawn as slivers.
    final shown = categories.where((c) => c.share >= 0.045).take(7).toList();
    final rest = categories.skip(shown.length).toList();
    final restAmount = rest.fold(0.0, (sum, c) => sum + c.amount);
    final restShare = rest.fold(0.0, (sum, c) => sum + c.share);
    final tiles = [
      ...shown,
      if (restAmount > 0)
        CategorySpend(
          rest.length == 1 ? rest.single.category : '${rest.length} more',
          restAmount,
          math.max(restShare, 0.07),
          0,
        ),
    ];
    if (tiles.isEmpty) return const SizedBox.shrink();

    return SizedBox(
      height: height,
      child: LayoutBuilder(
        builder: (_, box) {
          final rects = layout(
            tiles.map((t) => t.share).toList(),
            Rect.fromLTWH(0, 0, box.maxWidth, height),
          );
          final largest = tiles.first.share;
          return Stack(
            children: [
              for (var i = 0; i < tiles.length; i++)
                Positioned.fromRect(
                  rect: rects[i].deflate(2),
                  child: _Tile(
                    tile: tiles[i],
                    heat: tiles[i].share / largest,
                    onTap: () => onOpen(
                      i < shown.length || rest.length == 1
                          ? tiles[i].category
                          : '',
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }

  /// Squarified treemap: fills rows along the shorter side for as long as that
  /// keeps tiles closer to square, which is what keeps labels readable.
  static List<Rect> layout(List<double> weights, Rect bounds) {
    final total = weights.fold(0.0, (a, b) => a + b);
    final areas = [
      for (final w in weights) w / total * bounds.width * bounds.height,
    ];
    final result = <Rect>[];
    var free = bounds;
    var start = 0;

    double worst(List<double> row, double side) {
      final sum = row.fold(0.0, (a, b) => a + b);
      final thickness = sum / side;
      return row
          .map(
            (a) => math.max(
              thickness * thickness / a,
              a / (thickness * thickness),
            ),
          )
          .reduce(math.max);
    }

    while (start < areas.length) {
      final side = math.min(free.width, free.height);
      final row = [areas[start]];
      var end = start + 1;
      while (end < areas.length &&
          worst([...row, areas[end]], side) <= worst(row, side)) {
        row.add(areas[end++]);
      }
      final thickness = row.fold(0.0, (a, b) => a + b) / side;
      final tall = free.width >= free.height;
      var offset = 0.0;
      for (final area in row) {
        final length = area / thickness;
        result.add(
          tall
              ? Rect.fromLTWH(free.left, free.top + offset, thickness, length)
              : Rect.fromLTWH(free.left + offset, free.top, length, thickness),
        );
        offset += length;
      }
      free = tall
          ? Rect.fromLTRB(
              free.left + thickness,
              free.top,
              free.right,
              free.bottom,
            )
          : Rect.fromLTRB(
              free.left,
              free.top + thickness,
              free.right,
              free.bottom,
            );
      start = end;
    }
    return result;
  }
}

class _Tile extends StatelessWidget {
  const _Tile({required this.tile, required this.heat, required this.onTap});

  final CategorySpend tile;
  final double heat;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    // The ramp skips its middle, where neither ink nor white reads well.
    final level = heat > 0.42 ? 0.72 + 0.28 * heat : heat * 0.8;
    final fill = AppColors.heat(level);
    final ink = AppColors.onHeat(level);

    return Pressable(
      onTap: onTap,
      label:
          '${tile.category}, ${Money.rupees(tile.amount)}, '
          '${(tile.share * 100).round()} percent of this month',
      child: Container(
        decoration: BoxDecoration(color: fill, borderRadius: AppShape.leaf(18)),
        child: LayoutBuilder(
          builder: (_, box) {
            final roomy = box.maxWidth > 104 && box.maxHeight > 88;
            final tight = box.maxHeight < 62 || box.maxWidth < 64;
            return Padding(
              padding: EdgeInsets.all(tight ? 8 : 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (roomy)
                    Icon(categoryIcon(tile.category), size: 24, color: ink),
                  if (roomy) const Spacer(),
                  Text(
                    tile.category,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppType.note.copyWith(
                      fontSize: tight ? 12 : 14.5,
                      height: 1.2,
                      fontWeight: FontWeight.w500,
                      color: ink,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Flexible(
                    child: FittedBox(
                      child: Text(
                        Money.rupees(tile.amount),
                        style: AppType.figure(
                          roomy ? 24 : (tight ? 13 : 17),
                          color: ink,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}
