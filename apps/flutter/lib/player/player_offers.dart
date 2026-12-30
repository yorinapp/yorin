/// The player's offer path (iOS `StreamOffers` + `TorrentStreaming.shared` as the player uses them): listed streams
/// that start only when they play (a P2P torrent `yorin-torrent://…`, a TorBox placeholder `yorin-torbox://…`), the
/// torrents a load started, and their status for the loading line. The app installs the live one in `PlayerDeps`;
/// null (tests, a bare "play this URL") plays only plain streams.
library;

import '../domain/media/media.dart';
import '../features/media_providers/core/torrent_models.dart';
import '../features/media_providers/torrent/torrent_engine.dart' show TorrentPhase, TorrentStreamStatus;
import '../l10n/l10n.dart';

abstract class PlayerOffers {
  /// A listed stream that starts only when it plays: a P2P torrent or a TorBox placeholder.
  bool isOffer(String? url);

  /// A listed P2P torrent (`yorin-torrent://…`), not started yet.
  bool isTorrentOffer(String? url);

  /// A torrent the engine serves now (its loopback URL).
  bool isTorrent(String? url);

  /// A stream an offer started (a torrent's loopback URL, a TorBox link).
  bool isStarted(String? url);

  /// The torrent behind any listed or started offer.
  StremioTorrent? torrentFor(String url);

  /// Why a listed torrent can't fit on the device (from the last free-space reading); null when it fits or is
  /// unknown.
  String? spaceProblem(String offerUrl);

  /// The one-time torrent explanation was accepted.
  bool get acknowledged;
  Future<void> acknowledge();

  /// Starts a listed offer; throws with the reason.
  Future<MediaStream> start(String url);

  /// The player now plays [url] (null: nothing yet): every other torrent closes, removed with its data.
  void keepOnly(String? url);

  /// The player closed: every torrent is removed with its data.
  void playerClosed();

  /// The open torrent's status (the loading line, the P2P chip); null when [url] isn't an open torrent.
  Future<TorrentStreamStatus?> status(String url);
}

/// What a torrent that hasn't started playing is doing (iOS `TorrentStreamStatus.loadingLine`).
abstract final class TorrentLoadingLine {
  static String get gettingInfo => currentL10n().mediaGettingTorrentInfo;

  /// "Getting torrent info…" (resolving the magnet), "Finding peers (2)… · 1.9 GB", "Buffering 4% of 1.9 GB · 12
  /// peers", or why it failed.
  static String of(TorrentStreamStatus? status) {
    if (status == null) return gettingInfo;
    if (status.vpnLost) return currentL10n().mediaVpnLostPaused;
    final size = byteCount(status.length);
    switch (status.phase) {
      case TorrentPhase.failed:
        return status.error ?? currentL10n().mediaTorrentFailed;
      case TorrentPhase.paused:
        return currentL10n().mediaPaused;
      case TorrentPhase.findingPeers:
        return status.length > 0 ? currentL10n().mediaFindingPeersSize(status.peers, size) : gettingInfo;
      case TorrentPhase.streaming:
      case TorrentPhase.complete:
        final percent = status.length > 0 ? (status.have / status.length * 100).floor() : 0;
        return currentL10n().mediaBufferingOf(percent, size, status.peers);
    }
  }

  /// `ByteCountFormatter` with the file style (decimal units): "1.9 GB", "700 MB", "12 KB".
  static String byteCount(int bytes) {
    if (bytes <= 0) return 'Zero KB';
    if (bytes < 1000) return '$bytes bytes';
    const units = ['KB', 'MB', 'GB', 'TB'];
    var value = bytes / 1000;
    var unit = 0;
    while (value >= 1000 && unit < units.length - 1) {
      value /= 1000;
      unit += 1;
    }
    // Foundation shows whole KB and MB, one decimal from GB up.
    final text = unit < 2 ? value.round().toString() : value.toStringAsFixed(value >= 100 ? 0 : 1);
    return '$text ${units[unit]}';
  }
}
