import 'dart:ui' show Offset, Rect, Size;

import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/social/core/card_frame_animation.dart';
import 'package:yorin/social/core/card_pager.dart';

void main() {
  const pager = CardPager(['a', 'b', 'c', 'd', 'e', 'f']);

  test('pager moves without wrapping and reports its position', () {
    expect(pager.next(5), 5);
    expect(pager.previous(0), 0);
    expect(pager.indexOf('c'), 2);
    expect(pager.indexOf('zz'), 0);
    expect(pager.label(2), (3, 6));
    expect(const CardPager(['a']).label(0), isNull);
  });

  test('prefetch window is nearest first inside the list', () {
    expect(pager.prefetchWindow(2), [2, 3, 1, 4, 0]);
    expect(pager.prefetchWindow(0), [0, 1, 2]);
    expect(pager.prefetchWindow(99), [5, 4, 3]);
    expect(const CardPager([]).prefetchWindow(0), isEmpty);
  });

  test('removing a card shows the next, else the previous, else none', () {
    expect(pager.afterRemoving('c').$2, 'd');
    expect(pager.afterRemoving('f').$2, 'e');
    expect(const CardPager(['a']).afterRemoving('a').$2, isNull);
  });

  test('loader plan starts what is missing and cancels what left the window', () {
    final plan = cardCarouselPlan(window: ['c', 'd', 'b'], loading: {'d', 'z', 'y'}, loaded: {'b'});
    expect(plan.start, ['c']);
    expect(plan.cancel, ['y', 'z']);
  });

  test('carousel geometry', () {
    expect(CardCarousel.cardWidth(400), closeTo(344, 0.001));
    expect(CardCarousel.cardWidth(1000), 420);
    expect(CardCarousel.height(100), 140 + 8 + 48);
    expect(CardCarousel.scale(1), 0.9);
    expect(CardCarousel.opacity(1), closeTo(0.65, 1e-9));
    expect(CardCarousel.distance(midX: 300, center: 200, cardWidth: 100), 1);
  });

  test('frame timeline: short delays read as 100 ms and the loop wraps', () {
    final t = CardFrameTimeline([0.01, 0.5, 0.2]);
    expect(t.delays, [0.1, 0.5, 0.2]);
    expect(t.duration, closeTo(0.8, 1e-9));
    expect(t.indexAt(0.05), 0);
    expect(t.indexAt(0.3), 1);
    expect(t.indexAt(0.7), 2);
    expect(t.indexAt(0.85), 0);
    expect(t.indexAt(-0.05), 2);
    expect(CardFrameTimeline([1]).indexAt(5), 0);
  });

  test('backdrop only for images that are not 5:7', () {
    expect(cardIsCardShaped(const Size(1500, 2100)), isTrue);
    expect(cardNeedsBackdrop(const Size(1024, 1536)), isTrue);
    expect(cardNeedsBackdrop(const Size(0, 0)), isFalse);
    final fit = cardFitRect(const Size(1024, 1536), const Size(500, 700));
    expect(fit.height, 700);
    expect(fit.width, closeTo(466.67, 0.01));
    final cover = cardCoverRect(const Size(1024, 1536), const Rect.fromLTWH(0, 0, 500, 700));
    expect(cover.width, 500);
    expect(cover.height, closeTo(750, 0.01));
  });

  test('drag tilt is the travel over half the card, clamped', () {
    expect(cardTiltFromDrag(const Offset(50, -200), const Size(200, 280)), const Offset(0.5, -1));
  });
}
