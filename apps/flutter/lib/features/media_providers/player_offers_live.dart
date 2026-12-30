/// The player's live offer path: torrent streaming and TorBox (iOS `StreamOffers` + `TorrentStreaming.shared`).
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/media/media.dart';
import '../../player/player_offers.dart';
import 'core/torbox.dart';
import 'core/torrent_models.dart';
import 'providers.dart';
import 'torbox/torbox_service.dart';
import 'torrent/torrent_engine.dart';
import 'torrent/torrent_settings.dart';
import 'torrent/torrent_streaming.dart';

/// Reads its services lazily, so a player that never sees a torrent never opens the engine.
class LivePlayerOffers implements PlayerOffers {
  LivePlayerOffers(this._ref);

  final Ref _ref;

  TorrentStreaming get _torrents => _ref.read(torrentStreamingProvider);

  /// Torrent streaming has been used this run (nothing to close or look up otherwise).
  // ignore: deprecated_member_use
  bool get _torrentsLive => _ref.exists(torrentStreamingProvider);
  TorBoxService? get _torbox => _ref.read(torBoxServiceProvider).value;

  @override
  bool isOffer(String? url) => StreamOffers.isOffer(url);

  @override
  bool isTorrentOffer(String? url) => TorrentStreaming.isOffer(url);

  @override
  bool isTorrent(String? url) =>
      url != null && url.startsWith('http://127.0.0.1') && _torrentsLive && _torrents.isTorrent(url);

  @override
  bool isStarted(String? url) => isTorrent(url) || (_torbox?.isStarted(url) ?? false);

  @override
  StremioTorrent? torrentFor(String url) =>
      (_torrentsLive ? _torrents.torrentFor(url) : null) ?? _torbox?.torrentFor(url);

  /// A listed torrent offer only exists once torrent streaming listed it, so reading the service here never opens the
  /// engine for nothing.
  @override
  String? spaceProblem(String offerUrl) => TorrentStreaming.isOffer(offerUrl) ? _torrents.spaceProblemNow(offerUrl) : null;

  @override
  bool get acknowledged => _ref.read(torrentSettingsProvider).acknowledged;

  @override
  Future<void> acknowledge() => _ref.read(torrentSettingsProvider.notifier).setAcknowledged(true);

  @override
  Future<MediaStream> start(String url) async {
    if (TorBoxStreams.isPlaceholder(url)) {
      final torbox = await _ref.read(torBoxServiceProvider.future);
      return torbox.startOffer(url);
    }
    return _torrents.startOffer(url);
  }

  @override
  void keepOnly(String? url) {
    if (!_torrentsLive) return;
    final torrents = _torrents;
    if (torrents.open.isEmpty) return;
    unawaited(torrents.keepOnly(url));
  }

  @override
  void playerClosed() {
    if (!_torrentsLive) return;
    final torrents = _torrents;
    if (torrents.open.isEmpty) return;
    unawaited(torrents.playerClosed());
  }

  @override
  Future<TorrentStreamStatus?> status(String url) async => _torrentsLive ? _torrents.status(url) : null;
}

/// The live offer path for the player (`PlayerDeps.offers`).
final playerOffersProvider = Provider<PlayerOffers>(LivePlayerOffers.new);
