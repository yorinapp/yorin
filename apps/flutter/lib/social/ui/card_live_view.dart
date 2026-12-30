/// A card as it lives on screen (the iPhone app's `CardLiveView` and `CardCarouselLoader`): the face with its shine
/// moving with time and with a drag, tilted up to 8 degrees each way. With Reduce Motion (or `animated` off) it is one
/// still. The loader keeps the images of the cards around the one in the centre of the carousel.
library;

import 'dart:math' as math;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/scheduler.dart';

import '../core/card_frame_animation.dart';
import '../core/card_pager.dart';
import '../core/cards.dart';
import 'card_edit_frame.dart';
import 'card_shine.dart';
import 'cards_ui.dart' show CardFace, cardAspect;

class CardLiveView extends StatefulWidget {
  const CardLiveView({
    super.key,
    required this.card,
    required this.width,
    this.animation,
    this.animated = true,
    this.draggable = true,
  });

  final YorinCard card;
  final double width;

  /// The animated edit's decoded frames, when the loader has them.
  final CardFrameAnimation? animation;

  /// Off: one still with the neighbour's shine.
  final bool animated;

  /// Drag to tilt; off inside the detail pager, where a drag swipes to the next card.
  final bool draggable;

  @override
  State<CardLiveView> createState() => _CardLiveViewState();
}

class _CardLiveViewState extends State<CardLiveView> with SingleTickerProviderStateMixin {
  late final Ticker _ticker = createTicker((d) {
    _time = d.inMicroseconds / 1e6;
    // The tilt eases toward the finger (or back to rest), like the iPhone app's interactive spring.
    final target = _drag ?? Offset.zero;
    _tilt = Offset.lerp(_tilt, target, 0.25)!;
    setState(() {});
  });
  double _time = 0;
  Offset _tilt = Offset.zero;
  Offset? _drag;
  Offset? _from;

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final moving = widget.animated && !MediaQuery.disableAnimationsOf(context);
    if (moving && !_ticker.isActive) _ticker.start();
    if (!moving && _ticker.isActive) _ticker.stop();
    final height = widget.width / cardAspect;
    final face = CardFace(card: widget.card, width: widget.width, animation: widget.animation, animated: moving);
    final shine = CardShineLayer(
      grade: widget.card.grade,
      tilt: moving ? _tilt : Offset.zero,
      time: moving ? _time : null,
      shineContext: widget.animated ? CardShineContext.detail : CardShineContext.neighbour,
      radiusFraction: 0.05,
    );
    Widget card = SizedBox(
      width: widget.width,
      height: height,
      child: Stack(fit: StackFit.expand, children: [face, shine]),
    );
    if (moving) {
      card = Transform(
        alignment: Alignment.center,
        transform: Matrix4.identity()
          ..setEntry(3, 2, 0.0008)
          ..rotateY(_tilt.dx * 8 * math.pi / 180)
          ..rotateX(-_tilt.dy * 8 * math.pi / 180),
        child: card,
      );
      if (widget.draggable) {
        final size = Size(widget.width, height);
        card = GestureDetector(
          onPanStart: (d) {
            _from = d.localPosition;
            _drag = Offset.zero;
          },
          onPanUpdate: (d) => _drag = cardTiltFromDrag(d.localPosition - (_from ?? d.localPosition), size),
          onPanEnd: (_) => _drag = null,
          onPanCancel: () => _drag = null,
          child: card,
        );
      }
    }
    return card;
  }
}

/// What a card needs to draw in the carousel: its animated edit's decoded frames, when it has one.
class CardImages {
  const CardImages({this.animation});

  final CardFrameAnimation? animation;
}

/// The carousel's full card images (CARD_SPEC section 14): the centred card and its two neighbours each side load
/// ahead, a few stay in memory (LRU) and loads for cards that left the window are cancelled. Until a card's images are
/// here, the carousel shows its still.
class CardCarouselLoader extends ChangeNotifier {
  CardCarouselLoader({required this.fetch, required this.lookup});

  final Future<CardImages> Function(YorinCard card, bool animated) fetch;
  final YorinCard? Function(String id) lookup;

  /// Cards whose full images are kept (the window of 5 plus a little slack).
  static const memoryLimit = 7;

  final Map<String, CardImages> images = {};
  final List<String> _order = [];
  final Map<String, Object> _tasks = {};

  /// Cards loaded with their GIF (only the centred one plays it).
  final Set<String> _animated = {};
  String? _currentId;
  bool _disposed = false;

  Set<String> get loading => _tasks.keys.toSet();

  /// Moves the window to [index] of [ids].
  void update(List<String> ids, int index) {
    final window = [for (final i in CardPager(ids).prefetchWindow(index)) ids[i]];
    final current = window.isEmpty ? null : window.first;
    // The centred card plays its GIF: reload it with the animation when it came in still (the still stays on screen
    // meanwhile).
    final loaded = images.keys.toSet();
    if (current != null && !_animated.contains(current) && lookup(current)?.frameAnimationPath != null) {
      loaded.remove(current);
    }
    final plan = cardCarouselPlan(window: window, loading: loading, loaded: loaded);
    for (final id in plan.cancel) {
      _tasks.remove(id);
    }
    _currentId = current;
    for (final id in plan.start) {
      _start(id, animated: id == current);
    }
  }

  void _start(String id, {required bool animated}) {
    final card = lookup(id);
    if (card == null) return;
    final token = Object();
    _tasks[id] = token;
    fetch(card, animated).then((loaded) {
      if (_disposed || _tasks[id] != token) {
        loaded.animation?.dispose();
        return;
      }
      _finish(id, loaded, animated: animated);
    }, onError: (Object _) {
      if (_tasks[id] == token) _tasks.remove(id);
    });
  }

  /// Loads [id] again (its custom frame landed); what is on screen stays until then.
  void refresh(String id) {
    _tasks.remove(id);
    _start(id, animated: id == _currentId);
  }

  void cancelAll() => _tasks.clear();

  void _finish(String id, CardImages loaded, {required bool animated}) {
    _tasks.remove(id);
    final old = images[id];
    images[id] = loaded;
    if (old?.animation != null && old!.animation != loaded.animation) _disposeLater(old.animation!);
    if (animated) _animated.add(id);
    _order
      ..remove(id)
      ..add(id);
    while (_order.length > memoryLimit) {
      _forget(_order.removeAt(0));
    }
    notifyListeners();
    // Came in still as a neighbour but is centred now: fetch it again with its GIF.
    if (id == _currentId && !animated && lookup(id)?.frameAnimationPath != null) _start(id, animated: true);
  }

  void _forget(String id) {
    final gone = images.remove(id);
    if (gone?.animation != null) _disposeLater(gone!.animation!);
    _animated.remove(id);
    _order.remove(id);
  }

  /// After the frame that stops drawing it, so no painter holds a freed picture.
  void _disposeLater(CardFrameAnimation a) => SchedulerBinding.instance.addPostFrameCallback((_) => a.dispose());

  @override
  void dispose() {
    _disposed = true;
    _tasks.clear();
    for (final i in images.values) {
      i.animation?.dispose();
    }
    images.clear();
    super.dispose();
  }
}
