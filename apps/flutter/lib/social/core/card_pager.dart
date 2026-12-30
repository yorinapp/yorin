/// The card detail's carousel logic (CARD_SPEC section 14; the iPhone app's `CardPager`, `CardCarousel` and the plan of
/// `CardCarouselLoader`): index moves without wrap-around, the window of cards whose full images load ahead, and the
/// carousel's geometry. Pure, so it is tested without a screen.
library;

import 'dart:math' as math;

class CardPager {
  const CardPager(this.ids);

  final List<String> ids;

  /// How far ahead the carousel loads full images: the centred card and two each side.
  static const prefetchRadius = 2;

  int get count => ids.length;

  /// The index of [id], 0 when it isn't in the list.
  int indexOf(String? id) {
    final i = id == null ? -1 : ids.indexOf(id);
    return i < 0 ? 0 : i;
  }

  int next(int index) => ids.isEmpty ? 0 : math.min(index + 1, count - 1);

  int previous(int index) => math.max(index - 1, 0);

  /// "3 of 15"-style label parts (position, count); null for a list of one (no indicator).
  (int, int)? label(int index) => count > 1 ? (index.clamp(0, count - 1) + 1, count) : null;

  /// The indices to have full images for, nearest first: i, i + 1, i - 1, i + 2, i - 2 (inside the list).
  List<int> prefetchWindow(int index, {int radius = prefetchRadius}) {
    if (ids.isEmpty) return const [];
    final center = index.clamp(0, count - 1);
    final window = [center];
    for (var step = 1; step <= math.max(radius, 1) && step <= radius; step++) {
      window.addAll([center + step, center - step].where((i) => i >= 0 && i < count));
    }
    return window;
  }

  /// The card to show after [id] is deleted: the next one, else the previous, else none.
  (CardPager, String?) afterRemoving(String id) {
    final index = ids.indexOf(id);
    if (index < 0) return (this, ids.isEmpty ? null : ids.first);
    final rest = [...ids]..removeAt(index);
    return (CardPager(rest), rest.isEmpty ? null : rest[math.min(index, rest.length - 1)]);
  }
}

/// The carousel's geometry: the centred card at 86 % of the width (420 at most), its neighbours peeking in at the
/// sides, scaled to 0.9, dimmed and pulled 8 toward the centre.
abstract final class CardCarousel {
  static const widthFraction = 0.86;
  static const maxCardWidth = 420.0;
  static const neighbourScale = 0.9;
  static const neighbourOpacity = 0.65;
  static const pull = 8.0;

  /// Room above and below the card, so its edge coming toward you on a tilt isn't clipped.
  static const tiltRoom = 24.0;

  /// The carousel's height: the card (5:7) plus the tilt room above and below.
  static double height(double cardWidth) => cardWidth * 7 / 5 + 8 + tiltRoom * 2;

  static double cardWidth(double width) => math.min(width * widthFraction, maxCardWidth);

  /// 0 for the centred card, 1 for a neighbour (or farther), in between while swiping.
  static double distance({required double midX, required double center, required double cardWidth}) =>
      cardWidth <= 0 ? 0 : math.min((midX - center).abs() / cardWidth, 1);

  static double scale(double distance) => 1 - (1 - neighbourScale) * distance;

  static double opacity(double distance) => 1 - (1 - neighbourOpacity) * distance;
}

/// What the loader starts and cancels for a window (the iPhone app's `CardCarouselLoader.plan`).
({List<String> start, List<String> cancel}) cardCarouselPlan({
  required List<String> window,
  required Set<String> loading,
  required Set<String> loaded,
}) {
  final inside = window.toSet();
  return (
    start: [for (final id in window) if (!loading.contains(id) && !loaded.contains(id)) id],
    cancel: [for (final id in loading) if (!inside.contains(id)) id]..sort(),
  );
}
