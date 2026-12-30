/// Cards one by one in a carousel over the album's order (CARD_SPEC section 14; the iPhone app's `CardDetailView`
/// carousel): the centred card big, the previous and next peeking in, one card per swipe. Only the centred card runs
/// the live shine; a double tap flips a card in place, a tap on the centred card opens the 3D viewer, a tap on a
/// neighbour brings it to the centre.
library;

import 'dart:math' as math;

import 'package:cupertino_ui/cupertino_ui.dart';

import '../core/card_pager.dart';
import '../core/cards.dart';
import 'card_back_painter.dart';
import 'card_live_view.dart';
import 'card_shine.dart';
import 'cards_ui.dart' show cardAspect;

class CardCarouselView extends StatefulWidget {
  const CardCarouselView({
    super.key,
    required this.cards,
    required this.current,
    required this.flipped,
    required this.loader,
    required this.onChanged,
    required this.onOpen,
    required this.onFlip,
  });

  /// The cards in album order.
  final List<YorinCard> cards;
  final String? current;
  final Set<String> flipped;
  final CardCarouselLoader loader;
  final ValueChanged<String> onChanged;
  final ValueChanged<String> onOpen;
  final ValueChanged<String> onFlip;

  @override
  State<CardCarouselView> createState() => _CardCarouselViewState();
}

class _CardCarouselViewState extends State<CardCarouselView> {
  PageController? _controller;
  double _fraction = 0;

  int get _index => math.max(0, widget.cards.indexWhere((c) => c.id == widget.current));

  PageController _controllerFor(double fraction) {
    if (_controller == null || (_fraction - fraction).abs() > 0.0005) {
      _controller?.dispose();
      _fraction = fraction;
      _controller = PageController(viewportFraction: fraction, initialPage: _index);
    }
    return _controller!;
  }

  @override
  void didUpdateWidget(CardCarouselView old) {
    super.didUpdateWidget(old);
    final c = _controller;
    if (c != null && c.hasClients && c.page != null && c.page!.round() != _index && widget.cards.isNotEmpty) {
      // The current card changed from outside (one was deleted): jump to it.
      if (!c.position.isScrollingNotifier.value) c.jumpToPage(_index);
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
    final width = box.maxWidth;
    final cardWidth = CardCarousel.cardWidth(width);
    final controller = _controllerFor(cardWidth / width);
    return SizedBox(
      height: CardCarousel.height(cardWidth),
      child: PageView.builder(
        controller: controller,
        clipBehavior: Clip.none,
        itemCount: widget.cards.length,
        onPageChanged: (i) => widget.onChanged(widget.cards[i].id),
        itemBuilder: (context, i) {
          final card = widget.cards[i];
          return AnimatedBuilder(
            animation: Listenable.merge([controller, widget.loader]),
            builder: (context, _) {
              final page = controller.hasClients && controller.position.haveDimensions ? controller.page! : _index.toDouble();
              final distance = math.min((page - i).abs(), 1.0);
              final side = i < page ? 1.0 : -1.0;
              final active = card.id == widget.current;
              return Transform.translate(
                offset: Offset(side * CardCarousel.pull * distance, 0),
                child: Transform.scale(
                  scale: CardCarousel.scale(distance),
                  child: Opacity(
                    opacity: CardCarousel.opacity(distance),
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onDoubleTap: () => widget.onFlip(card.id),
                      onTap: () {
                        if (active) {
                          widget.onOpen(card.id);
                        } else {
                          controller.animateToPage(i, duration: const Duration(milliseconds: 300), curve: Curves.easeOutCubic);
                        }
                      },
                      child: Padding(
                        padding: const EdgeInsets.only(top: CardCarousel.tiltRoom),
                        child: Align(
                          alignment: Alignment.topCenter,
                          child: _FlipCard(
                            flipped: widget.flipped.contains(card.id),
                            front: CardLiveView(
                              card: card,
                              width: cardWidth,
                              animation: widget.loader.images[card.id]?.animation,
                              animated: active,
                              draggable: false,
                            ),
                            back: SizedBox(
                              width: cardWidth,
                              height: cardWidth / cardAspect,
                              child: Stack(fit: StackFit.expand, children: [
                                CardBackView(content: CardBackContent.of(card)),
                                CardShineLayer(grade: card.grade, shineContext: active ? CardShineContext.detail : CardShineContext.neighbour),
                              ]),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  });
}

/// A card turned over about its vertical axis with a spring (the iPhone app's `rotation3DEffect`, response 0.5,
/// damping 0.8).
class _FlipCard extends StatelessWidget {
  const _FlipCard({required this.flipped, required this.front, required this.back});

  final bool flipped;
  final Widget front;
  final Widget back;

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    return TweenAnimationBuilder<double>(
      tween: Tween(end: flipped ? 1 : 0),
      duration: still ? Duration.zero : const Duration(milliseconds: 500),
      curve: Curves.easeOutBack,
      builder: (context, t, _) {
        final angle = t * math.pi;
        final showBack = t > 0.5;
        return Transform(
          alignment: Alignment.center,
          transform: Matrix4.identity()
            ..setEntry(3, 2, 0.0008)
            ..rotateY(angle),
          child: showBack ? Transform(alignment: Alignment.center, transform: Matrix4.rotationY(math.pi), child: back) : front,
        );
      },
    );
  }
}
