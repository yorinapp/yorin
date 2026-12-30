/// The episode download queue and what is on disk (port of `MediaDownloadCenter.swift`): prepares items (asks the
/// source for streams, checks them, plans the files), hands them to the [MediaDownloadEngine], follows the network
/// for Wi-Fi only, and keeps everything in `index.json` next to the downloads so the queue survives a restart. The
/// player asks it for a downloaded copy first ([localStream]).
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../../domain/media/media_models.dart';
import '../../domain/media/mirror_health.dart';
import '../../domain/media/stream_ranker.dart';
import 'download_network.dart';
import 'download_settings.dart';
import 'media_download_engine.dart';
import 'media_download_models.dart';
import 'media_download_preparer.dart';
import '../../l10n/l10n.dart';

/// Finds an item's streams (the source's `getVideoSources`, the Stremio add-ons or a media server's).
typedef MediaStreamResolver = Future<List<MediaStream>> Function(MediaDownloadItem item);

/// Space per title.
class TitleUsage {
  const TitleUsage({required this.mediaId, required this.title, required this.kind, required this.bytes});
  final int mediaId;
  final String title;
  final int kind;
  final int bytes;
}

/// A downloaded copy of an episode, as the player opens it.
class LocalMediaStream {
  const LocalMediaStream({required this.stream, required this.subtitles});

  /// A `file:` stream labelled [MediaDownloadCenter.localLabel].
  final MediaStream stream;
  final List<SubtitleRef> subtitles;
}

class MediaDownloadCenter {
  MediaDownloadCenter({
    required this.engine,
    required this.preparer,
    required this.settings,
    DownloadNetwork network = const UnrestrictedNetwork(),
    this.resolver,
    DateTime Function()? now,
    File? indexFile,
    this.rememberedLabel,
    this.downloadSourceLabel,
  }) : now = now ?? DateTime.now,
       _indexFile = indexFile ?? File(p.join(engine.root.path, 'index.json')) {
    _state = network.current;
    _networkSubscription = network.changes.listen(networkChanged);
  }

  /// The label a downloaded copy plays under (never remembered as the title's stream).
  static const localLabel = 'Downloaded';

  final MediaDownloadEngine engine;
  final MediaDownloadPreparer preparer;
  final DownloadSettings Function() settings;
  final DateTime Function() now;
  final File _indexFile;

  /// Finds an item's streams; set once the app's media sources exist.
  MediaStreamResolver? resolver;

  /// The stream label a title last played on (Play and downloads try it first).
  final String? Function(int mediaId)? rememberedLabel;

  /// The source picked in "Download from…" per title: later episodes download from it without asking.
  final String? Function(int mediaId)? downloadSourceLabel;

  /// Called when the device comes back online (the trackers' retry queue listens).
  final onReconnect = <void Function()>[];

  /// Turns a placeholder stream (a debrid offer) into a real link before planning.
  Future<MediaStream> Function(MediaStream stream)? resolveStream;

  MediaDownloadQueue queue = MediaDownloadQueue();
  late NetworkState _state;
  StreamSubscription<NetworkState>? _networkSubscription;
  StreamSubscription<MediaDownloadEvent>? _engineSubscription;
  final _changes = StreamController<void>.broadcast();
  final _preparing = <String>{};
  final _pinned = <String, MediaStream>{};
  Timer? _saveTimer;
  var _version = 0;

  Stream<void> get changes => _changes.stream;

  /// Counts every change, for providers.
  int get version => _version;
  NetworkState get network => _state;

  List<MediaDownloadItem> get items => queue.items;

  /// Unfinished items, in queue order.
  List<MediaDownloadItem> get active => [
    for (final i in queue.items)
      if (i.phase != MediaDownloadPhase.downloaded) i,
  ];
  List<MediaDownloadItem> get downloaded => [
    for (final i in queue.items)
      if (i.phase == MediaDownloadPhase.downloaded) i,
  ];

  MediaDownloadItem? itemForEpisode(int episodeId) => queue.itemForEpisode(episodeId);

  int get totalBytes => downloaded.fold(0, (sum, i) => sum + i.bytes);

  /// Space per title, biggest first.
  List<TitleUsage> get bytesByTitle {
    final groups = <int, List<MediaDownloadItem>>{};
    for (final item in downloaded) {
      groups.putIfAbsent(item.mediaId, () => []).add(item);
    }
    return [
      for (final e in groups.entries)
        TitleUsage(
          mediaId: e.key,
          title: e.value.first.mediaTitle,
          kind: e.value.first.mediaKind,
          bytes: e.value.fold(0, (sum, i) => sum + i.bytes),
        ),
    ]..sort((a, b) => b.bytes.compareTo(a.bytes));
  }

  // MARK: Setup

  /// Reads `index.json` and carries unfinished downloads on. Call once at launch, after [resolver] is set.
  Future<void> start() async {
    _engineSubscription ??= engine.events.listen(_handle);
    try {
      if (await _indexFile.exists()) {
        queue = MediaDownloadQueue.fromJson((jsonDecode(await _indexFile.readAsString()) as Map).cast<String, Object?>());
      }
    } on Object {
      queue = MediaDownloadQueue();
    }
    for (final item in queue.items.toList()) {
      switch (item.phase) {
        case MediaDownloadPhase.downloading:
          item.phase = MediaDownloadPhase.queued;
        case MediaDownloadPhase.preparing:
          _prepare(item.id);
        default:
          break;
      }
    }
    _schedule();
    _changed();
  }

  // MARK: Actions

  /// Queues an episode; nothing happens when it is already queued or downloaded.
  void download(MediaDownloadItem item, {MediaStream? from}) {
    if (from != null) _pinned[item.id] = from;
    if (!queue.enqueue(item)) {
      _pinned.remove(item.id);
      return;
    }
    _changed();
    _prepare(item.id);
  }

  void pause(String id) {
    engine.stop(id);
    queue.pause(id);
    _changedAndSchedule();
  }

  void resume(String id) {
    queue.resume(id);
    if (queue[id]?.phase == MediaDownloadPhase.preparing) _prepare(id);
    _changedAndSchedule();
  }

  void pauseAll() {
    for (final item in queue.items.where((i) => i.phase == MediaDownloadPhase.downloading)) {
      engine.stop(item.id);
    }
    queue.pauseAll();
    _changedAndSchedule();
  }

  void resumeAll() {
    queue.resumeAll();
    for (final item in queue.items.where((i) => i.phase == MediaDownloadPhase.preparing)) {
      _prepare(item.id);
    }
    _changedAndSchedule();
  }

  /// Starts over with fresh stream URLs (they expire).
  void retry(String id) {
    unawaited(engine.remove(id));
    final fresh = queue.retry(id, now().millisecondsSinceEpoch);
    if (fresh == null) return;
    _changed();
    _prepare(fresh);
  }

  /// Adds a download that finished elsewhere (the update from the native Android app, `LegacyMediaDownloadExporter`):
  /// its files are already under [MediaDownloadEngine.folder]. False when the episode has a download that did not fail, or when
  /// the saved index does not list the item afterwards: the caller deletes its own copy only on true.
  Future<bool> adoptFinished(MediaDownloadItem item) async {
    final existing = queue.itemForEpisode(item.episodeId);
    if (existing != null && existing.phase != MediaDownloadPhase.failed) return false;
    queue.items.removeWhere((i) => i.episodeId == item.episodeId);
    item.phase = MediaDownloadPhase.downloaded;
    item.completedAt ??= now().millisecondsSinceEpoch;
    queue.items.add(item);
    _version++;
    if (!_changes.isClosed) _changes.add(null);
    await _save();
    try {
      final saved = (jsonDecode(await _indexFile.readAsString()) as Map).cast<String, Object?>();
      return MediaDownloadQueue.fromJson(saved).itemForEpisode(item.episodeId)?.id == item.id;
    } on Object {
      return false;
    }
  }

  /// Cancels an unfinished download or deletes a finished one.
  Future<void> delete(String id) async {
    await engine.remove(id);
    queue.remove(id);
    _changedAndSchedule();
  }

  Future<void> deleteEpisode(int episodeId) async {
    for (final item in queue.items.where((i) => i.episodeId == episodeId).toList()) {
      await delete(item.id);
    }
  }

  /// Every download of one title.
  Future<void> deleteMedia(int mediaId) async {
    for (final item in queue.items.where((i) => i.mediaId == mediaId).toList()) {
      await engine.remove(item.id);
      queue.remove(item.id);
    }
    _changedAndSchedule();
  }

  Future<void> removeAll() async {
    for (final item in queue.items.toList()) {
      await engine.remove(item.id);
    }
    queue = MediaDownloadQueue();
    _changedAndSchedule();
  }

  /// Delete after watching: the episode reached the watched mark and the player moved on or closed.
  Future<void> watchedAndLeft(int episodeId) async {
    if (!settings().mediaDeleteAfterWatching) return;
    final item = queue.itemForEpisode(episodeId);
    if (item == null || item.phase != MediaDownloadPhase.downloaded) return;
    await delete(item.id);
  }

  /// Wi-Fi only or the number at once changed: running items restart under the new rules.
  void settingsChanged() {
    for (final item in queue.items.where((i) => i.phase == MediaDownloadPhase.downloading)) {
      engine.stop(item.id);
      item.phase = MediaDownloadPhase.queued;
    }
    _changedAndSchedule();
  }

  // MARK: Offline playback

  /// The downloaded copy of an episode as a stream the player opens first, with its saved subtitles.
  LocalMediaStream? localStream(int episodeId) {
    final item = queue.itemForEpisode(episodeId);
    final entry = item?.entryPath;
    if (item == null || item.phase != MediaDownloadPhase.downloaded || entry == null) return null;
    final folder = engine.folder(item.id);
    final file = File(p.join(folder.path, entry));
    if (!file.existsSync()) return null;
    final subtitles = <SubtitleRef>[];
    for (final saved in item.subtitles) {
      final subtitle = File(p.join(folder.path, saved.path));
      if (subtitle.existsSync()) {
        subtitles.add(SubtitleRef(url: subtitle.uri.toString(), label: saved.label, lang: saved.lang, format: saved.format));
      }
    }
    return LocalMediaStream(
      subtitles: subtitles,
      stream: MediaStream(
        url: file.uri.toString(),
        quality: item.quality,
        label: localLabel,
        container: entry.endsWith('.m3u8') ? StreamContainer.hls : StreamContainer.mp4,
        kind: StreamKind.parse(item.category),
        subtitles: subtitles,
      ),
    );
  }

  static bool isLocal(MediaStream stream) => stream.label == localLabel && stream.url.startsWith('file:');

  // MARK: Preparing

  void _prepare(String id) {
    final item = queue[id];
    if (item == null || !_preparing.add(id)) return;
    unawaited(_prepareItem(item));
  }

  Future<void> _prepareItem(MediaDownloadItem item) async {
    final id = item.id;
    try {
      final options = settings();
      final resolve = resolver;
      if (resolve == null) throw MediaDownloadFailure(currentL10n().coreDownloadMediaNotReady);
      final streams = await resolve(item);
      final preferences = StreamPreferences(
        kind: item.category == null ? null : StreamKind.parse(item.category),
        rememberedLabel: rememberedLabel?.call(item.mediaId),
        quality: options.mediaQuality,
        supportsMkv: false,
      );
      final candidates = candidatesFor(
        streams,
        picked: _pinned.remove(id),
        remembered: downloadSourceLabel?.call(item.mediaId),
        preferences: preferences,
      );
      if (candidates.isEmpty) throw MediaDownloadFailure(unavailableReason(streams));
      final plan = await preparer.planFirst(
        candidates,
        quality: options.mediaQuality,
        subtitles: options.mediaSubtitles,
        resolve: resolveStream,
      );
      final folder = engine.folder(id);
      await _writePlaylists(plan.playlists, folder);
      final current = queue[id];
      if (current == null || (current.phase != MediaDownloadPhase.preparing && current.phase != MediaDownloadPhase.paused)) return;
      current
        ..streamLabel = plan.stream.label
        ..quality = plan.stream.quality
        ..container = plan.entryPath.endsWith('.m3u8') ? StreamContainer.hls : StreamContainer.mp4
        ..headers = Map.of(plan.stream.headers)
        ..entryPath = plan.entryPath
        ..resources = plan.resources
        ..subtitles = plan.subtitles
        ..expectedBytes = plan.expectedBytes
        ..done = plan.playlists.keys.toSet();
      queue.prepared(id);
    } on Object catch (error) {
      if (queue[id] != null) queue.fail(id, error is MediaDownloadFailure ? error.message : '$error');
    } finally {
      _preparing.remove(id);
    }
    _changedAndSchedule();
  }

  /// The order streams are tried in: the picked one, the remembered source's, then the rest best first. Torrents
  /// and MKV never download.
  static List<MediaStream> candidatesFor(
    List<MediaStream> streams, {
    MediaStream? picked,
    String? remembered,
    required StreamPreferences preferences,
  }) {
    var ordered = DownloadStreamChoice.candidates(streams, preferences, (s) => MirrorHealth.shared.isDead(s.url));
    if (remembered != null) {
      ordered = [...ordered.where((s) => s.label == remembered), ...ordered.where((s) => s.label != remembered)];
    }
    if (picked != null && DownloadStreamChoice.isDownloadable(picked)) {
      ordered = [picked, ...ordered.where((s) => s.url != picked.url)];
    }
    return ordered;
  }

  /// Why [streams] has nothing to download ("Only torrents were found", "Only MKV streams were found").
  static String unavailableReason(List<MediaStream> streams) {
    final l10n = currentL10n();
    if (streams.isEmpty) return l10n.coreDownloadNoStream;
    if (streams.every((s) => s.url.toLowerCase().startsWith('magnet:'))) return l10n.coreDownloadOnlyTorrents;
    if (streams.every((s) => s.container == StreamContainer.mkv)) return l10n.coreDownloadOnlyMkv;
    return l10n.coreDownloadNoDownloadable;
  }

  static Future<void> _writePlaylists(Map<String, String> playlists, Directory folder) async {
    for (final entry in playlists.entries) {
      final file = File(p.join(folder.path, entry.key));
      await file.parent.create(recursive: true);
      await file.writeAsString(entry.value, flush: true);
    }
  }

  // MARK: Engine events

  void _handle(MediaDownloadEvent event) {
    switch (event) {
      case MediaFileFinished():
        _fileFinished(event);
      case MediaFileFailed():
        _fileFailed(event);
      case MediaFileProgress():
        _progressed(event);
    }
  }

  void _fileFinished(MediaFileFinished event) {
    final item = queue[event.item];
    if (item == null) return;
    if (item.done.add(event.path)) {
      if (item.required.length <= 1 && !item.isOptional(event.path)) {
        item.bytes = item.bytes > event.bytes ? item.bytes : event.bytes;
      } else {
        item.bytes += event.bytes;
      }
    }
    _finishIfComplete(event.item);
  }

  void _fileFailed(MediaFileFailed event) {
    final item = queue[event.item];
    if (item == null || item.phase != MediaDownloadPhase.downloading) return;
    if (item.isOptional(event.path)) {
      item.subtitles.removeWhere((s) => s.path == event.path);
      item.resources.removeWhere((r) => r.path == event.path);
      _finishIfComplete(event.item);
      return;
    }
    engine.stop(event.item, keepResumeData: false);
    queue.fail(event.item, event.message);
    _changedAndSchedule();
  }

  void _progressed(MediaFileProgress event) {
    final item = queue[event.item];
    if (item == null || item.required.length > 1) return;
    item.bytes = event.written;
    if (event.expected > 0) item.expectedBytes = event.expected;
    _changed(save: false);
    _saveSoon();
  }

  void _finishIfComplete(String id) {
    final item = queue[id];
    if (item == null || item.phase != MediaDownloadPhase.downloading) return;
    if (!item.resources.every((r) => item.done.contains(r.path))) {
      _changed(save: false);
      _saveSoon();
      return;
    }
    unawaited(_complete(id));
  }

  Future<void> _complete(String id) async {
    final size = await folderSize(engine.folder(id));
    final item = queue[id];
    if (item == null) return;
    item.bytes = size;
    queue.complete(id, now().millisecondsSinceEpoch);
    _changedAndSchedule();
  }

  static Future<int> folderSize(Directory folder) async {
    var total = 0;
    if (!await folder.exists()) return 0;
    await for (final entity in folder.list(recursive: true, followLinks: false)) {
      if (entity is File && !entity.path.endsWith('.part')) total += await entity.length();
    }
    return total;
  }

  // MARK: Scheduling and saving

  void _changed({bool save = true}) {
    _version++;
    if (!_changes.isClosed) _changes.add(null);
    if (save) unawaited(_save());
  }

  void _changedAndSchedule() {
    _schedule();
    _changed();
  }

  void _schedule() {
    final options = settings();
    final wifiOnly = options.mediaWifiOnly;
    final plan = queue.schedule(limit: options.mediaConcurrent, network: _state, wifiOnly: wifiOnly);
    for (final id in plan.stop) {
      engine.stop(id);
    }
    for (final id in plan.start) {
      final item = queue[id];
      if (item == null) continue;
      engine.start(item, wifiOnly: wifiOnly);
      // Everything may already be on disk (files that finished while paused).
      _finishIfComplete(id);
    }
  }

  Future<void> _save() async {
    _saveTimer?.cancel();
    _saveTimer = null;
    try {
      await _indexFile.parent.create(recursive: true);
      final partial = File('${_indexFile.path}.tmp');
      await partial.writeAsString(jsonEncode(queue.toJson()), flush: true);
      await partial.rename(_indexFile.path);
    } on FileSystemException {
      // The next change saves again.
    }
  }

  /// Progress is saved at most every two seconds.
  void _saveSoon() => _saveTimer ??= Timer(const Duration(seconds: 2), () => unawaited(_save()));

  /// The network changed: waiting items go back in line, running ones stop on a metered network.
  void networkChanged(NetworkState state) {
    if (state == _state) return;
    final cameBack = state.online && !_state.online;
    _state = state;
    _changedAndSchedule();
    if (cameBack) {
      for (final listener in onReconnect) {
        listener();
      }
    }
  }

  Future<void> dispose() async {
    _saveTimer?.cancel();
    await _networkSubscription?.cancel();
    await _engineSubscription?.cancel();
    await _changes.close();
    engine.dispose();
  }
}
