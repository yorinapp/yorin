import 'dart:async';

import '../../../domain/media/media.dart';
import '../../../sources/media/media_settings_store.dart';
import '../core/torbox.dart';
import '../core/torrent_models.dart';
import '../torrent/torrent_streaming.dart';
import '../../../l10n/l10n.dart';

class TorBoxServiceError implements Exception {
  const TorBoxServiceError(this.message);

  static TorBoxServiceError get notAKey => TorBoxServiceError(currentL10n().mediaTorBoxPasteKey);
  static TorBoxServiceError get notConnected => TorBoxServiceError(currentL10n().mediaTorBoxNotConnected);
  static TorBoxServiceError get notListed => TorBoxServiceError(currentL10n().mediaTorBoxNotListed);

  final String message;

  @override
  String toString() => message;
}

/// TorBox, a debrid service (`docs/TORBOX.md`; the desktop's `media/torbox.rs`): the API key in secure storage,
/// Settings › Watching › TorBox, the cache check over the add-ons' torrents, and the HTTPS link a TorBox stream plays.
///
/// The key never leaves secure storage except into TorBox requests: never logged, never in settings, a backup or sync.
/// With a key, the add-ons' torrents TorBox has cached become [TorBoxStreams] placeholders (one `checkcached` call per
/// lookup), resolved only when one plays.
class TorBoxService {
  TorBoxService({required this.http, required this.secrets});

  /// The secure-storage account (as the tracker and Jellyfin tokens).
  static const keychainKey = 'torbox.apiKey';

  /// The cache check runs while the stream list waits.
  static const checkSeconds = 8;

  final MediaHttp http;
  final MediaSecretStore secrets;

  TorBoxClient? _client;
  final _changes = StreamController<void>.broadcast();

  /// A key is stored.
  bool connected = false;

  /// The plan behind it, once asked (Settings).
  TorBoxAccount? account;

  /// Placeholders listed: URL → the torrent and its episode.
  final _offered = <String, ({StremioTorrent torrent, SeasonEpisode? episode})>{};

  /// Links resolved: CDN URL → the torrent, for the player's Sources rows.
  final _started = <String, StremioTorrent>{};

  Stream<void> get changes => _changes.stream;

  /// Reads the stored key; call once at start.
  Future<void> load() async {
    final key = (await secrets.secret(keychainKey))?.trim();
    if (key != null && key.isNotEmpty) {
      _client = TorBoxClient(http: http, key: key);
      connected = true;
      _changes.add(null);
    }
  }

  void dispose() => _changes.close();

  // MARK: Settings

  /// Checks [raw] with TorBox (`/user/me`) and stores it when TorBox accepts it.
  Future<void> connect(String raw) async {
    final key = raw.trim();
    if (key.isEmpty || key.contains(RegExp(r'\s'))) throw TorBoxServiceError.notAKey;
    final candidate = TorBoxClient(http: http, key: key);
    final checked = await candidate.account();
    await secrets.setSecret(keychainKey, key);
    _client = candidate;
    connected = true;
    account = checked;
    _changes.add(null);
  }

  /// Asks TorBox for the plan behind the stored key.
  Future<void> refreshAccount() async {
    final client = _client;
    if (client == null) return;
    account = await client.account();
    _changes.add(null);
  }

  Future<void> disconnect() async {
    await secrets.setSecret(keychainKey, null);
    _client = null;
    connected = false;
    account = null;
    _changes.add(null);
  }

  // MARK: Streams

  /// The info hashes among [torrents] TorBox has cached; empty without a key, or when TorBox doesn't answer in time
  /// (the list is then the one without TorBox).
  Future<Set<String>> cached(List<StremioTorrent> torrents) async {
    final client = _client;
    if (client == null || torrents.isEmpty) return {};
    try {
      return await client.cached([for (final t in torrents) t.infoHash]).timeout(const Duration(seconds: checkSeconds));
    } catch (_) {
      return {};
    }
  }

  /// The player's placeholders for the torrents TorBox has cached, and the torrents left for P2P. Nothing is resolved
  /// here.
  Future<({List<MediaStream> streams, List<StremioTorrent> rest})> offers(
    List<StremioTorrent> torrents, {
    SeasonEpisode? episode,
  }) async {
    final cachedHashes = await cached(torrents);
    if (cachedHashes.isEmpty) return (streams: const <MediaStream>[], rest: torrents);
    final streams = <MediaStream>[];
    final rest = <StremioTorrent>[];
    for (final torrent in torrents) {
      if (!cachedHashes.contains(torrent.infoHash)) {
        rest.add(torrent);
        continue;
      }
      final stream = TorBoxStreams.stream(torrent);
      _offered[stream.url] = (torrent: torrent, episode: episode);
      streams.add(stream);
    }
    return (streams: streams, rest: rest);
  }

  /// A placeholder for a torrent picked in the stream picker (already known to be cached).
  MediaStream offer(StremioTorrent torrent, {SeasonEpisode? episode}) {
    final stream = TorBoxStreams.stream(torrent);
    _offered[stream.url] = (torrent: torrent, episode: episode);
    return stream;
  }

  /// The torrent behind a listed placeholder or a resolved link.
  StremioTorrent? torrentFor(String url) => _offered[url]?.torrent ?? _started[url];

  bool isStarted(String? url) => url != null && _started.containsKey(url);

  /// Resolves a listed placeholder to TorBox's HTTPS link (adding the torrent to the account when needed).
  Future<MediaStream> startOffer(String url) async {
    final offer = _offered[url] ?? (throw TorBoxServiceError.notListed);
    final client = _client ?? (throw TorBoxServiceError.notConnected);
    final torrent = offer.torrent;
    final episode = offer.episode;
    final link = await client.link(
      hash: torrent.infoHash,
      fileIdx: torrent.fileIdx,
      filename: torrent.filename,
      episode: episode == null ? null : (episode.season, episode.number),
    );
    _started[link] = torrent;
    return MediaStream(
      url: link,
      quality: torrent.quality,
      label: TorBoxStreams.label(torrent.addonName),
      container: torrent.container,
    );
  }
}

/// The add-ons' torrents in the player's list (Play, failover, Sources), whichever way each plays: a TorBox stream when
/// TorBox has it cached (a key set), else a P2P offer (torrent streaming on). Nothing starts here; the player's offer
/// path starts the one that plays.
class StreamOffers {
  const StreamOffers({required this.torbox, required this.torrents});

  final TorBoxService torbox;
  final TorrentStreaming torrents;

  Future<List<MediaStream>> offers(List<StremioTorrent> list, {SeasonEpisode? episode}) async {
    final split = await torbox.offers(list, episode: episode);
    return [...split.streams, ...await torrents.offers(split.rest, episode: episode)];
  }

  /// A listed stream that starts only when it plays: a P2P torrent or a TorBox placeholder.
  static bool isOffer(String? url) => TorrentStreaming.isOffer(url) || TorBoxStreams.isPlaceholder(url);

  /// The torrent behind any listed or started offer.
  StremioTorrent? torrentFor(String url) => torrents.torrentFor(url) ?? torbox.torrentFor(url);

  /// A stream an offer started (a torrent's loopback URL, a TorBox link).
  bool isStarted(String? url) => torrents.isTorrent(url) || torbox.isStarted(url);

  Future<MediaStream> start(String url) =>
      TorBoxStreams.isPlaceholder(url) ? torbox.startOffer(url) : torrents.startOffer(url);
}
