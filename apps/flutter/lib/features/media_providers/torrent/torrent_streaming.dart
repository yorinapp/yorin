import 'dart:async';

import '../../../domain/media/media.dart';
import '../core/torrent_models.dart';
import 'torrent_engine.dart';
import 'torrent_probes.dart';
import 'torrent_settings.dart';
import '../../../l10n/l10n.dart';

/// Why a torrent can't start.
sealed class TorrentStreamingError implements Exception {
  const TorrentStreamingError();

  String get message;

  @override
  String toString() => message;
}

class TorrentOff extends TorrentStreamingError {
  const TorrentOff();
  @override
  String get message => currentL10n().mediaTorrentOff;
}

class TorrentNeedsVpn extends TorrentStreamingError {
  const TorrentNeedsVpn();
  @override
  String get message => currentL10n().mediaTorrentNeedsVpn;
}

/// The one-time explanation hasn't been accepted yet (the picker shows it first).
class TorrentNotAcknowledged extends TorrentStreamingError {
  const TorrentNotAcknowledged();
  @override
  String get message => currentL10n().mediaTorrentNotAcknowledged;
}

class TorrentFailed extends TorrentStreamingError {
  const TorrentFailed(this.message);
  @override
  final String message;
}

/// The episode a torrent is played for (a season pack picks its file by it).
typedef SeasonEpisode = ({int season, int number});

/// Torrent streaming (port of `TorrentStreaming`, the desktop's `TorrentService`, on the shared Rust engine).
///
/// - **Gate**: a torrent starts only with the setting on and, when "Only with a VPN" is on, a VPN detected. The picker
///   checks it before listing torrents and [start] checks it again, along with the one-time explanation having been
///   accepted.
/// - **Playback**: the engine serves the chosen file on `http://127.0.0.1:<port>/t/<token>/<name>` with ranges; the
///   player opens that like any stream (libmpv plays MKV and MP4).
/// - **No seeding**: the session never listens, upload is off unless a small cap is chosen, and when the player closes
///   (or moves to another stream) the torrent is removed with its data. The engine stops a minute later.
/// - **VPN watchdog**: while a torrent is open the VPN is checked every few seconds; when it goes away every torrent
///   pauses, and resumes when it is back.
/// - **Cache**: a folder in the temporary directory, emptied at launch, capped (older torrents' data goes first).
class TorrentStreaming {
  TorrentStreaming({
    required this.engine,
    required this.vpnProbe,
    required this.freeSpaceProbe,
    required this.settings,
    required this.cacheDirectory,
    this.watchInterval = const Duration(seconds: 4),
    this.unclaimedAfter = const Duration(seconds: 30),
  });

  final TorrentEngine engine;
  final VpnProbe vpnProbe;
  final FreeSpaceProbe freeSpaceProbe;

  /// The current settings (read on every use).
  final TorrentSettings Function() settings;

  /// Where torrents download (a folder under the cache or temporary directory).
  final Future<String> Function() cacheDirectory;
  final Duration watchInterval;

  /// A started torrent no player loaded in this long is closed (the playback never opened).
  final Duration unclaimedAfter;

  static const offerScheme = 'yorin-torrent';

  /// Open streams: loopback URL → engine id.
  final open = <String, int>{};
  final _unclaimed = <String, DateTime>{};
  final _startedTorrents = <String, StremioTorrent>{};
  final _offered = <String, ({StremioTorrent torrent, SeasonEpisode? episode})>{};
  final _changes = StreamController<void>.broadcast();
  Timer? _watchdog;
  Future<void>? _launching;
  var _launched = false;

  /// Paused because the VPN went away.
  bool vpnPaused = false;

  /// The last VPN check (Settings shows it).
  VpnCheck vpn = const VpnCheck(active: false);

  Stream<void> get changes => _changes.stream;

  bool get isAvailable => engine.isAvailable;

  // MARK: Gate

  /// A torrent the player lists (after every web and debrid stream) but hasn't started: it starts when it plays.
  static bool isOffer(String? url) => url?.startsWith('$offerScheme://') ?? false;

  Future<VpnCheck> refreshVpn() async {
    vpn = await vpnProbe.check();
    _changes.add(null);
    return vpn;
  }

  /// Whether torrents may be offered and started now.
  Future<TorrentAvailability> availability() async {
    // A build without the engine offers no torrent rows and starts no offers (native always bundles it).
    if (!engine.isAvailable) return TorrentAvailability.off;
    final s = settings();
    final active = s.enabled && s.requireVpn ? (await refreshVpn()).active : vpn.active;
    return TorrentAvailability.gate(enabled: s.enabled, requireVpn: s.requireVpn, vpnActive: active);
  }

  /// Why [torrent] can't play here before anything starts: its video (whole file, downloaded while it plays) doesn't
  /// fit with the engine's margin. Null when it fits or its size is unknown.
  Future<String?> spaceProblem(StremioTorrent torrent) async {
    final size = TorrentSpace.sizeOf(torrent);
    if (size == null) return null;
    final free = await freeSpaceProbe.freeBytes();
    lastFreeBytes = free;
    return TorrentSpace.fits(size, free: free) ? null : TorrentSpace.message(size: size, free: free);
  }

  /// The last free-space reading (the player's failover decides synchronously, as iOS reads it).
  int? lastFreeBytes;

  /// Reads free space again for [spaceProblemNow].
  Future<void> refreshFreeSpace() async {
    lastFreeBytes = await freeSpaceProbe.freeBytes();
  }

  /// A listed torrent's space problem from the last reading; null when it fits or is unknown.
  String? spaceProblemNow(String offerUrl) {
    final offer = _offered[offerUrl];
    if (offer == null) return null;
    final size = TorrentSpace.sizeOf(offer.torrent);
    if (size == null) return null;
    final free = lastFreeBytes;
    return TorrentSpace.fits(size, free: free) ? null : TorrentSpace.message(size: size, free: free);
  }

  /// The same for a listed torrent (`yorin-torrent://…`).
  Future<String?> spaceProblemForOffer(String url) async {
    final offer = _offered[url];
    return offer == null ? null : spaceProblem(offer.torrent);
  }

  // MARK: Engine

  /// At launch: the cache folder is emptied (whatever a killed run left). Nothing else starts.
  Future<void> launch() => _launching ??= () async {
    if (_launched) return;
    _launched = true;
    final s = settings();
    await engine.init(await cacheDirectory());
    await engine.configure(uploadKbps: s.uploadKbps, cacheGb: s.cacheGb);
  }();

  /// Starts [torrent] (after the gate) and returns the stream the player opens. Returns as soon as the engine has the
  /// torrent; the player then waits for peers.
  Future<MediaStream> start(StremioTorrent torrent, {SeasonEpisode? episode}) async {
    switch (await availability()) {
      case TorrentAvailability.off:
        throw const TorrentOff();
      case TorrentAvailability.needsVpn:
        throw const TorrentNeedsVpn();
      case TorrentAvailability.allowed:
        break;
    }
    if (!settings().acknowledged) throw const TorrentNotAcknowledged();
    final problem = await spaceProblem(torrent);
    if (problem != null) throw TorrentFailed(problem);
    await launch();
    final TorrentOpened opened;
    try {
      opened = await engine.open(
        infoHash: torrent.infoHash,
        fileIdx: torrent.fileIdx,
        sources: torrent.sources,
        filename: torrent.filename,
        season: episode == null ? 0 : (episode.season < 0 ? 0 : episode.season),
        episode: episode == null ? 0 : (episode.number < 0 ? 0 : episode.number),
        name: torrent.name,
      );
    } on TorrentEngineException catch (e) {
      throw TorrentFailed(e.message);
    }
    open[opened.url] = opened.id;
    _unclaimed[opened.url] = DateTime.now();
    _startedTorrents[opened.url] = torrent;
    _startWatchdog();
    _changes.add(null);
    return MediaStream(
      url: opened.url,
      quality: torrent.quality,
      label: torrent.addonName,
      container: torrent.container,
    );
  }

  bool isTorrent(String? url) => url != null && open.containsKey(url);

  // MARK: Torrents in the player's list

  /// The torrents for the player's list (Play, failover, Sources), none while torrent streaming is off. Nothing starts
  /// here. Free space is read before the list returns, so Play's first pick and failover skip a torrent that doesn't
  /// fit (iOS reads it synchronously each time; an unread value must never count as "fits").
  Future<List<MediaStream>> offers(List<StremioTorrent> torrents, {SeasonEpisode? episode}) async {
    // Native offers only what its (always bundled) engine can start: a build without it lists none, or every offer
    // would end in TorrentOff and the episode at "None of the streams would play".
    if (!engine.isAvailable || !settings().enabled) return const [];
    if (torrents.isEmpty) return const [];
    try {
      await refreshFreeSpace();
    } catch (_) {
      // Unknown free space never blocks; the engine checks again when the torrent starts.
    }
    return [
      for (final torrent in torrents)
        () {
          final url = '$offerScheme://${torrent.key}';
          _offered[url] = (torrent: torrent, episode: episode);
          return MediaStream(
            url: url,
            quality: torrent.quality,
            label: '${torrent.addonName}${StreamProvider.p2pSuffix}',
            container: torrent.container,
          );
        }(),
    ];
  }

  /// The torrent a listed or started stream is, for its row in the player's Sources list.
  StremioTorrent? torrentFor(String url) => _offered[url]?.torrent ?? _startedTorrents[url];

  /// Starts a listed torrent (the gate applies as for a picked one).
  Future<MediaStream> startOffer(String url) {
    final offer = _offered[url];
    if (offer == null) return Future.error(TorrentFailed(currentL10n().mediaTorrentNoLongerListed));
    return start(offer.torrent, episode: offer.episode);
  }

  /// The player now plays [url]: every other torrent closes (removed with its data).
  Future<void> keepOnly(String? url) async {
    if (url != null) _unclaimed.remove(url);
    final others = {...open}..remove(url);
    if (others.isEmpty) return;
    for (final key in others.keys) {
      open.remove(key);
      _unclaimed.remove(key);
    }
    if (open.isEmpty) _stopWatchdog();
    _changes.add(null);
    for (final id in others.values) {
      await engine.close(id);
    }
  }

  /// The player closed: every torrent is removed with its data; the engine stops a minute later.
  Future<void> playerClosed() async {
    if (open.isEmpty) return;
    open.clear();
    _unclaimed.clear();
    _stopWatchdog();
    _changes.add(null);
    await engine.closeAll();
  }

  /// The player's chip, a second or so behind.
  Future<TorrentStreamStatus?> status(String url) async {
    final id = open[url];
    if (id == null) return null;
    final lost = vpnPaused;
    final status = await engine.status(id);
    if (status == null) return null;
    return status.withVpnLost(lost && status.phase == TorrentPhase.paused);
  }

  /// Settings changed: off stops everything now (and empties the cache); the caps apply from the next start.
  Future<void> settingsChanged() async {
    if (!_launched) return;
    final s = settings();
    if (!s.enabled) {
      open.clear();
      _unclaimed.clear();
      vpnPaused = false;
      _stopWatchdog();
      _changes.add(null);
      await engine.stop();
      return;
    }
    await engine.configure(uploadKbps: s.uploadKbps, cacheGb: s.cacheGb);
    if (open.isNotEmpty) await watchTick();
  }

  Future<int> cacheBytes() => engine.cacheBytes();

  /// Deletes the cache (everything but what plays); the bytes freed.
  Future<int> clearCache() async {
    await launch();
    return engine.clearCache();
  }

  // MARK: VPN watchdog

  void _startWatchdog() {
    _watchdog ??= Timer.periodic(watchInterval, (_) => watchTick());
  }

  void _stopWatchdog() {
    _watchdog?.cancel();
    _watchdog = null;
  }

  void dispose() {
    _stopWatchdog();
    _changes.close();
  }

  /// One pass: torrents no player took are closed; the VPN went away → pause every torrent; it came back → resume them.
  Future<void> watchTick() async {
    final now = DateTime.now();
    final orphans = [
      for (final e in _unclaimed.entries)
        if (now.difference(e.value) > unclaimedAfter) e.key,
    ];
    for (final url in orphans) {
      _unclaimed.remove(url);
      final id = open.remove(url);
      if (id != null) await engine.close(id);
    }
    if (open.isEmpty) {
      _stopWatchdog();
      return;
    }
    final active = settings().requireVpn ? (await refreshVpn()).active : true;
    if (!active && !vpnPaused) {
      vpnPaused = true;
      await engine.pauseAll();
    } else if (active && vpnPaused) {
      vpnPaused = false;
      await engine.resumeAll();
    }
  }
}
