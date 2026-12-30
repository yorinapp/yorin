/// Yorin Cards' state: the album, the pull feed, today's pulls, the pull in progress and custom frames being forged
/// (iOS `Cards/CardStore.swift`).
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/l10n.dart';
import '../core/cards.dart';
import '../core/friends_client.dart';
import '../core/friends_json.dart' show inParallel;
import '../core/league_zone.dart';
import 'friends_store.dart';
import 'social_providers.dart';

sealed class CardPullPhase {
  const CardPullPhase();
}

class CardPullIdle extends CardPullPhase {
  const CardPullIdle();
}

class CardPullUploading extends CardPullPhase {
  const CardPullUploading();
}

class CardPullSummoning extends CardPullPhase {
  const CardPullSummoning();
}

class CardPullRevealed extends CardPullPhase {
  const CardPullRevealed(this.card);
  final YorinCard card;
}

class CardPullFailed extends CardPullPhase {
  const CardPullFailed(this.message);
  final String message;
}

@immutable
class CardState {
  const CardState({
    this.album = const [],
    this.feed = const [],
    this.pulledToday = const {},
    this.loaded = false,
    this.pull = const CardPullIdle(),
    this.forged = const {},
    this.errorMessage,
  });

  final List<YorinCard> album;
  final List<YorinCard> feed;
  final Map<String, int> pulledToday;
  final bool loaded;
  final CardPullPhase pull;

  /// Cards whose custom frame arrived this session (the detail view plays the forge).
  final Set<String> forged;
  final String? errorMessage;

  YorinCard? card(String id) => album.where((c) => c.id == id).firstOrNull ?? feed.where((c) => c.id == id).firstOrNull;

  List<YorinCard> mine(String? me) => album.where((c) => c.owner == me).toList();

  CardState copyWith({
    List<YorinCard>? album,
    List<YorinCard>? feed,
    Map<String, int>? pulledToday,
    bool? loaded,
    CardPullPhase? pull,
    Set<String>? forged,
    String? errorMessage,
    bool clearError = false,
  }) =>
      CardState(
        album: album ?? this.album,
        feed: feed ?? this.feed,
        pulledToday: pulledToday ?? this.pulledToday,
        loaded: loaded ?? this.loaded,
        pull: pull ?? this.pull,
        forged: forged ?? this.forged,
        errorMessage: clearError ? null : errorMessage ?? this.errorMessage,
      );
}

final cardStoreProvider = NotifierProvider<CardStore, CardState>(CardStore.new);

/// Card images by bucket and path, kept for the session (iOS `CardImageCache`).
final cardImageProvider = FutureProvider.family<Uint8List?, (String, String)>((ref, key) async {
  final service = ref.watch(friendsServiceProvider);
  if (service == null) return null;
  final cached = ref.read(cardStoreProvider.notifier).cachedImage(key.$1, key.$2);
  if (cached != null) return cached;
  try {
    final bytes = await service.cardImage(key.$1, key.$2);
    return bytes.isEmpty ? null : bytes;
  } on Object {
    return null;
  }
});

class CardStore extends Notifier<CardState> {
  static const pollInterval = Duration(seconds: 5);
  static const pollLimit = Duration(minutes: 5);
  static const stuckFrameAfter = Duration(minutes: 5);
  static const albumLimit = 500;
  static const feedLimit = 50;

  final Map<String, Timer> _polling = {};
  final Map<String, Uint8List> _uploaded = {};

  @override
  CardState build() {
    ref.onDispose(() {
      for (final t in _polling.values) {
        t.cancel();
      }
    });
    return const CardState();
  }

  FriendsService? get _service => ref.read(friendsServiceProvider);
  String? get me => ref.read(friendsStoreProvider).profile?.id;
  LeagueZone get zone => ref.read(friendsStoreProvider).league?.zone ?? LeagueZone.named('Europe/Belgrade');

  bool get isAvailable => _service != null && ref.read(friendsStoreProvider).isPlaying;

  Uint8List? cachedImage(String bucket, String path) => _uploaded['$bucket/$path'];

  static bool frameLooksStuck(DateTime createdAt, DateTime now) => now.difference(createdAt) >= stuckFrameAfter;

  int pullsLeft() => (CardRules.dailyLimit - (state.pulledToday[me] ?? 0)).clamp(0, CardRules.dailyLimit);

  Future<void> load({bool force = false}) async {
    final service = _service;
    if (service == null || (!force && state.loaded)) return;
    try {
      final all = inParallel(service.cards(limit: albumLimit));
      final feed = inParallel(service.cardFeed(feedLimit));
      state = state.copyWith(album: await all, feed: await feed, loaded: true, clearError: true);
      final me = this.me;
      if (me != null) await loadPulledToday(me);
      resumeWatching();
    } on Object catch (error) {
      debugPrint('Cards load failed: $error');
      state = state.copyWith(errorMessage: _friendly(error));
    }
  }

  Future<void> loadPulledToday(String user) async {
    final service = _service;
    if (service == null) return;
    try {
      final count = await service.pullsToday(user, CardAlbum.day(DateTime.now(), zone));
      state = state.copyWith(pulledToday: {...state.pulledToday, user: count});
    } on Object {
      // Keeps the last count.
    }
  }

  /// Uploads the crop and pulls a card from it, named [name] when given (else the AI names it). [artFill]: the grey
  /// bars in [jpeg] (zoomed out past aspect-fill).
  Future<void> pull(Uint8List jpeg, CardSeriesContext context, {String? name, CardArtFill? artFill}) async {
    final service = _service;
    if (service == null) {
      state = state.copyWith(pull: CardPullFailed(currentL10n().socialCardJoinArena));
      return;
    }
    state = state.copyWith(pull: const CardPullUploading());
    try {
      final path = await service.uploadCardArt(jpeg);
      _uploaded['${CardBucket.art}/$path'] = jpeg;
      state = state.copyWith(pull: const CardPullSummoning());
      final result = await service.pullCard(context, artPath: path, cardName: name, artFill: artFill);
      final me = this.me;
      switch (result) {
        case CardPulled(:final card, :final pullsToday, :final startFrame):
          state = state.copyWith(
            album: [card, ...state.album],
            feed: card.grade.isFeedWorthy ? [card, ...state.feed] : null,
            pulledToday: me == null ? null : {...state.pulledToday, me: pullsToday},
            pull: CardPullRevealed(card),
          );
          if (startFrame) unawaited(service.startCardFrame(card.id).catchError((Object _) {}));
          watchFrame(card);
        case CardInvalid(:final reason, :final pullsToday):
          state = state.copyWith(
            pulledToday: me == null ? null : {...state.pulledToday, me: pullsToday},
            pull: CardPullFailed(reason),
          );
      }
    } on CardPullError catch (error) {
      state = state.copyWith(pull: CardPullFailed(error.message));
    } on Object catch (error) {
      state = state.copyWith(pull: CardPullFailed(_friendly(error)));
    }
  }

  void resetPull() => state = state.copyWith(pull: const CardPullIdle());

  static String _friendly(Object error) {
    if (error is FriendsError) return error.message;
    if (error is TimeoutException || '$error'.toLowerCase().contains('timeout')) {
      return currentL10n().socialCardSummonTimeout;
    }
    return currentL10n().socialCardSummonFailed;
  }

  /// Polls a pending card every 5 s for up to 5 minutes until its frame is ready or failed; the fresh row replaces the
  /// whole card, so the namer's final name arrives with the frame.
  void watchFrame(YorinCard card) {
    final service = _service;
    if (!card.frameStatus.isWaiting || _polling.containsKey(card.id) || service == null) return;
    final started = DateTime.now();
    // A frame still pending long after the pull lost its background job: ask for it again.
    if (card.owner == me && frameLooksStuck(card.createdAt, started)) {
      unawaited(service.startCardFrame(card.id).catchError((Object _) {}));
    }
    var busy = false;
    _polling[card.id] = Timer.periodic(pollInterval, (timer) async {
      if (DateTime.now().difference(started) >= pollLimit) {
        timer.cancel();
        _polling.remove(card.id);
        return;
      }
      if (busy) return;
      busy = true;
      try {
        final fresh = await service.card(card.id);
        if (fresh != null && fresh.frameStatus != CardFrameStatus.pending) {
          timer.cancel();
          _polling.remove(card.id);
          _update(fresh);
        }
      } on Object {
        // Try again on the next tick.
      } finally {
        busy = false;
      }
    });
  }

  /// Back in the foreground: look at the pending cards again.
  void resumeWatching() {
    for (final card in state.album) {
      if (card.owner == me && card.frameStatus.isWaiting) watchFrame(card);
    }
  }

  void _update(YorinCard card) {
    final pull = state.pull;
    state = state.copyWith(
      album: [for (final c in state.album) c.id == card.id ? card : c],
      feed: [for (final c in state.feed) c.id == card.id ? card : c],
      pull: pull is CardPullRevealed && pull.card.id == card.id ? CardPullRevealed(card) : null,
      forged: card.frameStatus == CardFrameStatus.ready ? {...state.forged, card.id} : null,
    );
  }

  Future<void> toggleFavorite(YorinCard card) async {
    final service = _service;
    if (service == null || card.owner != me) return;
    final flipped = card.withFavorite(!card.favorite);
    state = state.copyWith(album: [for (final c in state.album) c.id == card.id ? flipped : c]);
    try {
      await service.setCardFavorite(card.id, flipped.favorite);
    } on Object catch (error) {
      state = state.copyWith(album: [for (final c in state.album) c.id == card.id ? card : c], errorMessage: _friendly(error));
    }
  }

  Future<bool> delete(YorinCard card) async {
    final service = _service;
    if (service == null || card.owner != me) return false;
    try {
      await service.deleteCard(card);
      state = state.copyWith(
        album: [for (final c in state.album) if (c.id != card.id) c],
        feed: [for (final c in state.feed) if (c.id != card.id) c],
      );
      return true;
    } on Object catch (error) {
      state = state.copyWith(errorMessage: _friendly(error));
      return false;
    }
  }

  void clearError() => state = state.copyWith(clearError: true);
}
