/// The tablet manga page's chapter scrubber: where the shown chapters sit in the scroll view and which chapter a
/// scroll offset or a drag lands on. Pure, so the arithmetic is tested without widgets.
library;

import 'dart:math' as math;

class ChapterScrubberMath {
  const ChapterScrubberMath({
    required this.count,
    required this.columns,
    required this.rowExtent,
    required this.listTop,
    required this.viewport,
  });

  /// The chapters shown.
  final int count;
  final int columns;

  /// One row of cards with the gap under it.
  final double rowExtent;

  /// Where the first row starts in the scroll view.
  final double listTop;

  /// The height of the visible part under the pinned bar.
  final double viewport;

  int get rows => (count + columns - 1) ~/ columns;
  double get listHeight => rows * rowExtent;

  /// The largest offset the list scrolls to.
  double get maxOffset => math.max(0, listTop + listHeight - viewport);

  /// The index of the chapter in the first visible row at [offset] (0 above the list).
  int indexAt(double offset) {
    if (count == 0) return 0;
    final row = ((offset - listTop) / rowExtent).floor().clamp(0, rows - 1);
    return math.min(count - 1, row * columns);
  }

  /// The scroll offset that puts chapter [index]'s row at the top.
  double offsetOf(int index) => (listTop + (index ~/ columns) * rowExtent).clamp(0, math.max(maxOffset, 0)).toDouble();

  /// The index a drag at [fraction] (0 top, 1 bottom) of the track lands on.
  int indexForFraction(double fraction) => count == 0 ? 0 : ((count - 1) * fraction.clamp(0, 1)).round();

  /// Where chapter [index] sits on the track, 0 to 1.
  double fractionOf(int index) => count <= 1 ? 0 : index / (count - 1);

  /// The chapter indexes the track labels: the first, the last and a few between, [steps] apart at most.
  List<int> labelIndexes(int steps) {
    if (count == 0) return const [];
    if (count <= steps) return [for (var i = 0; i < count; i++) i];
    return {for (var i = 0; i <= steps; i++) ((count - 1) * i / steps).round()}.toList();
  }
}
