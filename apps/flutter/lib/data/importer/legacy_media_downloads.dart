/// The native Android app's downloaded episodes and films, carried into the Flutter download store.
///
/// Native saved them with Media3 (`MediaDownloads.kt`): one `SimpleCache` in `<external files>/media-downloads/cache`,
/// a download index in `databases/exoplayer_internal.db`, every file under the key `<download id>|<url>`, and the
/// subtitles as plain files in `media-downloads/subtitles/<episode id>/`. Flutter keeps one folder per download,
/// `<downloads root>/media-episode-<episode id>-<queued at>/`, with the playlist or video the player opens, the segments,
/// `subs/` and an entry in `index.json` ([MediaDownloadCenter]).
///
/// The Kotlin side (`LegacyMediaDownloads.kt`, channel `app.yorin/legacy_import`) lists the index and writes out
/// every cached resource of one download as a plain file, saying whether its spans are whole. This file does the rest:
/// it finds the new ids, rewrites HLS playlists to local files with the same planner the downloader uses
/// ([HlsDownloadPlan]), places the files, adds the item to the live queue and, only when the new copy is saved and
/// whole, asks Kotlin to delete the old one. Whatever cannot be converted is named in a [MigrationIssue] (downloads),
/// never dropped. Run one download at a time in the background ([LegacyMediaDownloadExporter.run]).
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';

import '../../domain/media/hls_download_plan.dart';
import '../../domain/media/hls_master_parser.dart';
import '../../domain/media/media_models.dart' show StreamContainer;
import '../../l10n/l10n.dart';
import '../downloads/media_download_models.dart';
import '../downloads/media_download_preparer.dart' show MediaDownloadPreparer;
import 'android_importer.dart';
import 'migration_issue.dart';

/// Media3's `Download.STATE_COMPLETED`.
const _stateCompleted = 3;

/// What `DownloadInfo` (`MediaDownloadModels.kt`) remembers, as stored in each download's request data.
class LegacyDownloadInfo {
  const LegacyDownloadInfo({
    required this.mediaId,
    required this.episodeId,
    required this.title,
    required this.episodeNumber,
    this.season = -1,
    this.episodeName,
    this.label,
    this.quality,
    this.streamKind,
    this.container = 'unknown',
    this.headers = const {},
    this.subtitles = const [],
    this.addedAt = 0,
  });

  final int mediaId;
  final int episodeId;
  final String title;
  final double episodeNumber;
  final double season;
  final String? episodeName;
  final String? label;
  final String? quality;
  final String? streamKind;
  final String container;
  final Map<String, String> headers;
  final List<SavedSubtitle> subtitles;
  final int addedAt;

  static LegacyDownloadInfo? parse(String? json) {
    if (json == null) return null;
    try {
      final m = jsonDecode(json);
      if (m is! Map || m['episodeId'] is! num || m['mediaId'] is! num) return null;
      return LegacyDownloadInfo(
        mediaId: (m['mediaId'] as num).toInt(),
        episodeId: (m['episodeId'] as num).toInt(),
        title: m['title'] as String? ?? '',
        episodeNumber: (m['episodeNumber'] as num?)?.toDouble() ?? -1,
        season: (m['season'] as num?)?.toDouble() ?? -1,
        episodeName: m['episodeName'] as String?,
        label: m['label'] as String?,
        quality: m['quality'] as String?,
        streamKind: m['streamKind'] as String?,
        container: m['container'] as String? ?? 'unknown',
        headers: {for (final e in (m['headers'] as Map? ?? const {}).entries) '${e.key}': '${e.value}'},
        subtitles: [
          for (final s in m['subtitles'] as List? ?? const [])
            if (s is Map && s['path'] is String)
              SavedSubtitle(path: s['path'] as String, label: s['label'] as String? ?? '', lang: s['lang'] as String?),
        ],
        addedAt: (m['addedAt'] as num?)?.toInt() ?? 0,
      );
    } on Object {
      return null;
    }
  }

  /// "Title · E5 · Name": what the issue list shows.
  String get displayName {
    final n = episodeNumber == episodeNumber.roundToDouble() ? '${episodeNumber.toInt()}' : '$episodeNumber';
    final number = episodeNumber < 0 ? '' : (season > 0 ? 'S${season.toInt()} E$n' : 'E$n');
    final name = (episodeName ?? '').isEmpty ? '' : ' · $episodeName';
    return [title, if (number.isNotEmpty) number + name else if (name.isNotEmpty) name.substring(3)].join(' · ');
  }
}

/// One entry of Media3's download index.
class LegacyDownload {
  const LegacyDownload({required this.id, required this.uri, required this.state, this.mimeType, this.bytes = 0, this.info});

  final String id;
  final String uri;
  final int state;
  final String? mimeType;
  final int bytes;
  final LegacyDownloadInfo? info;

  bool get completed => state == _stateCompleted;
}

/// One cached resource written out by Kotlin: the URL it was downloaded from, the file, its size, and whether every
/// byte of it was in the cache.
class CachedResource {
  const CachedResource({required this.url, required this.file, required this.bytes, required this.complete});

  final String url;
  final String file;
  final int bytes;
  final bool complete;
}

/// What the export needs from the platform (the `app.yorin/legacy_import` channel on Android).
abstract interface class LegacyDownloadsPort {
  /// Every download in the old index; null when the index cannot be read; empty when there is none.
  Future<List<LegacyDownload>?> list();

  /// Writes every cached resource of download [id] into [outDir] (one plain file each).
  Future<List<CachedResource>> export(String id, String outDir);

  /// Deletes the old download: its cached resources and its index entry.
  Future<void> remove(String id);

  /// Free bytes on the volume of [path]; null when unknown.
  Future<int?> freeBytes(String path);
}

class ChannelLegacyDownloadsPort implements LegacyDownloadsPort {
  const ChannelLegacyDownloadsPort([this.channel = const MethodChannel('app.yorin/legacy_import')]);

  final MethodChannel channel;

  @override
  Future<List<LegacyDownload>?> list() async {
    try {
      final rows = await channel.invokeListMethod<Map<Object?, Object?>>('mediaDownloadsList');
      if (rows == null) return null;
      return [
        for (final r in rows)
          LegacyDownload(
            id: r['id'] as String,
            uri: r['uri'] as String,
            state: (r['state'] as num).toInt(),
            mimeType: r['mimeType'] as String?,
            bytes: (r['bytes'] as num?)?.toInt() ?? 0,
            info: LegacyDownloadInfo.parse(r['data'] as String?),
          ),
      ];
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  @override
  Future<List<CachedResource>> export(String id, String outDir) async {
    final rows = await channel.invokeListMethod<Map<Object?, Object?>>('mediaDownloadsExport', {'id': id, 'outDir': outDir});
    return [
      for (final r in rows ?? const <Map<Object?, Object?>>[])
        CachedResource(
          url: r['url'] as String,
          file: r['file'] as String,
          bytes: (r['bytes'] as num).toInt(),
          complete: r['complete'] as bool? ?? false,
        ),
    ];
  }

  @override
  Future<void> remove(String id) async {
    await channel.invokeMethod<void>('mediaDownloadsRemove', {'id': id});
  }

  @override
  Future<int?> freeBytes(String path) async {
    try {
      return (await channel.invokeMethod<num>('freeBytes', {'path': path}))?.toInt();
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }
}

/// Why a download could not be converted.
class DownloadConversionFailure implements Exception {
  const DownloadConversionFailure(this.message);
  final String message;

  @override
  String toString() => message;
}

/// A download laid out as Flutter keeps it, before any file is placed.
class ConvertedDownload {
  const ConvertedDownload({required this.entryPath, required this.files, required this.playlists, required this.resources});

  /// The file the player opens, relative to the item's folder.
  final String entryPath;

  /// Relative path to the exported file that becomes it.
  final Map<String, CachedResource> files;

  /// Relative path to the text of a rewritten playlist.
  final Map<String, String> playlists;
  final List<DownloadResource> resources;
}

/// Pure conversion of one download's cached resources to Flutter's layout.
abstract final class LegacyDownloadConverter {
  static ConvertedDownload convert({required LegacyDownload download, required List<CachedResource> resources}) {
    final whole = {for (final r in resources) if (r.complete) r.url: r};
    final main = whole[download.uri];
    if (main == null) {
      throw DownloadConversionFailure(resources.any((r) => r.url == download.uri) ? 'The saved video is not whole' : 'The saved video is missing');
    }
    final hls =
        download.mimeType == 'application/x-mpegURL' || download.info?.container == 'hls' || _isPlaylist(File(main.file));
    return hls ? _hls(download, main, whole) : _single(download, main);
  }

  static ConvertedDownload _single(LegacyDownload download, CachedResource main) {
    final ext = switch (HlsDownloadPlan.fileExtension(download.uri)) {
      final e when const ['mp4', 'm4v', 'mov', 'mkv', 'webm'].contains(e) => e,
      _ => download.info?.container == 'mkv' || download.mimeType == 'video/x-matroska' ? 'mkv' : 'mp4',
    };
    final path = 'video.$ext';
    return ConvertedDownload(
      entryPath: path,
      files: {path: main},
      playlists: const {},
      resources: [DownloadResource(url: download.uri, path: path)],
    );
  }

  static ConvertedDownload _hls(LegacyDownload download, CachedResource main, Map<String, CachedResource> whole) {
    final files = <String, CachedResource>{};
    final playlists = <String, String>{};
    final resources = <DownloadResource>[];
    try {
      final text = MediaDownloadPreparer.playlistString(File(main.file).readAsBytesSync());
      final master = HlsMasterParser.parse(text, baseUrl: download.uri);

      void media(String folder, String url) {
        final cached = whole[url];
        if (cached == null) throw DownloadConversionFailure('A playlist is missing: $url');
        final local = HlsDownloadPlan.localize(
          MediaDownloadPreparer.playlistString(File(cached.file).readAsBytesSync()),
          baseUrl: url,
          folder: folder,
        );
        playlists[folder.isEmpty ? 'index.m3u8' : '$folder/index.m3u8'] = local.text;
        for (final r in local.resources) {
          final source = whole[r.url];
          if (source == null) throw DownloadConversionFailure('${p.basename(r.path)} is missing from the saved video');
          files[r.path] = source;
          resources.add(r);
        }
      }

      if (!master.isMaster) {
        media('', download.uri);
      } else {
        // Media3 saved one variant (the others were never fetched), with the renditions that variant uses.
        final variant = master.variants.where((v) => whole.containsKey(v.url)).firstOrNull;
        if (variant == null) throw const DownloadConversionFailure('The saved video has no playlist');
        final renditions = [
          for (final r in HlsDownloadPlan.renditions(master, variant))
            if (whole.containsKey(r.rendition.url)) r,
        ];
        playlists['index.m3u8'] = HlsDownloadPlan.localMaster(text, baseUrl: download.uri, variant: variant, renditions: renditions);
        media('v', variant.url);
        for (final (:rendition, :folder) in renditions) {
          media(folder, rendition.url!);
        }
      }
    } on HlsDownloadError catch (error) {
      throw DownloadConversionFailure(error.name);
    } on FileSystemException catch (error) {
      throw DownloadConversionFailure(error.message);
    }
    return ConvertedDownload(entryPath: 'index.m3u8', files: files, playlists: playlists, resources: resources);
  }

  static bool _isPlaylist(File file) {
    try {
      final raf = file.openSync();
      try {
        return MediaDownloadPreparer.isPlaylist(raf.readSync(64));
      } finally {
        raf.closeSync();
      }
    } on FileSystemException {
      return false;
    }
  }
}

/// The new ids and names behind an old episode, found by (source, media URL, episode URL).
class DownloadTarget {
  const DownloadTarget({
    required this.mediaId,
    required this.episodeId,
    required this.sourceId,
    required this.mediaTitle,
    required this.mediaKind,
    required this.episodeUrl,
    required this.episodeName,
    required this.episodeNumber,
    required this.season,
    this.thumbnailUrl,
  });

  final int mediaId;
  final int episodeId;
  final int sourceId;
  final String mediaTitle;
  final int mediaKind;
  final String episodeUrl;
  final String episodeName;
  final double episodeNumber;
  final double season;
  final String? thumbnailUrl;

  /// As the episode list's Download button names it ("E5 · Name"; `MediaPlayback.episodeNumberText`).
  String get episodeTitle {
    final n = episodeNumber == episodeNumber.roundToDouble() ? '${episodeNumber.toInt()}' : '$episodeNumber';
    final number = season > 0 ? 'S${season.toInt()} E$n' : 'E$n';
    return number + (episodeName.isEmpty ? '' : ' · $episodeName');
  }
}

/// Finds a [DownloadTarget] for an old episode id: the old `media.db` says which (source, media, episode URL) it was,
/// the new library which rows those became.
class LegacyDownloadIds {
  LegacyDownloadIds({required this.paths, required this.library});

  final AndroidImportPaths paths;

  /// The imported library (the open database's connection).
  final Database library;

  Database? _old;

  Database? get _legacy {
    if (_old != null) return _old;
    final file = File(paths.legacyDb(AndroidImportPaths.mediaDb));
    if (!file.existsSync()) return null;
    try {
      return _old = sqlite3.open(file.path, mode: OpenMode.readOnly);
    } on SqliteException {
      return null;
    }
  }

  DownloadTarget? target(int oldEpisodeId) {
    final old = _legacy;
    if (old == null) return null;
    final row = old
        .select(
          'SELECT m.source_id AS source, m.url AS media_url, e.url AS episode_url '
          'FROM media_episode e JOIN media m ON m.id = e.media_id WHERE e.id = ?',
          [oldEpisodeId],
        )
        .firstOrNull;
    if (row == null) return null;
    final found = library
        .select(
          'SELECT m._id AS media_id, m.title, m.kind, m.thumbnail_url, e._id AS episode_id, e.name, e.episode_number, e.season_number '
          'FROM media m JOIN media_episode e ON e.media_id = m._id '
          'WHERE m.source_id = ? AND m.url = ? AND e.url = ?',
          [row['source'], row['media_url'], row['episode_url']],
        )
        .firstOrNull;
    if (found == null) return null;
    return DownloadTarget(
      mediaId: found['media_id'] as int,
      episodeId: found['episode_id'] as int,
      sourceId: row['source'] as int,
      mediaTitle: '${found['title']}',
      mediaKind: (found['kind'] as num).toInt(),
      episodeUrl: '${row['episode_url']}',
      episodeName: '${found['name']}',
      episodeNumber: (found['episode_number'] as num).toDouble(),
      season: (found['season_number'] as num).toDouble(),
      thumbnailUrl: found['thumbnail_url'] as String?,
    );
  }

  /// Old episode id to "Title · Episode", for the translated subtitles of episodes that have no download.
  String? nameOf(int oldEpisodeId) {
    final old = _legacy;
    if (old == null) return null;
    final row = old
        .select('SELECT m.title, e.name, e.episode_number FROM media_episode e JOIN media m ON m.id = e.media_id WHERE e.id = ?', [oldEpisodeId])
        .firstOrNull;
    if (row == null) return null;
    final number = (row['episode_number'] as num).toDouble();
    final n = number == number.roundToDouble() ? '${number.toInt()}' : '$number';
    final name = '${row['name']}';
    return '${row['title']} · E$n${name.isEmpty ? '' : ' · $name'}';
  }

  /// Every old episode id, for matching the hashed folder names of `translated_subtitles`.
  List<int> episodeIds() {
    final old = _legacy;
    if (old == null) return const [];
    return [for (final r in old.select('SELECT id FROM media_episode')) r['id'] as int];
  }

  void close() {
    _old?.close();
    _old = null;
  }
}

/// The live queue the exporter adds finished downloads to ([MediaDownloadCenter] in the app).
abstract interface class LegacyDownloadSink {
  /// The folder of one download's files.
  Directory folderOf(String itemId);

  /// The queue's item for an episode, if any.
  MediaDownloadItem? itemForEpisode(int episodeId);

  /// Adds a finished download whose files are in place, and saves the index. True only when the saved index lists it.
  Future<bool> adopt(MediaDownloadItem item);
}

/// `SubtitleTranslations.dir`: the first 24 hex characters of the SHA-256 of the episode id's text, the folder name
/// under `files/translated_subtitles`. Computed by the caller with `crypto`.
typedef EpisodeKeyHash = String Function(int oldEpisodeId);

/// What a run of the exporter found, for tests and the issue list.
class LegacyExportResult {
  const LegacyExportResult({this.converted = 0, this.lost = const [], this.waiting = const [], this.unfinished = const [], this.untranslated = const []});

  final int converted;

  /// Completed downloads that could not be converted ("Title · E5 · Name"), with why in [issues] details.
  final List<String> lost;

  /// Left for the next start: not enough space.
  final List<String> waiting;

  /// Downloads that had not finished in the old app.
  final List<String> unfinished;

  /// Episodes with a saved subtitle translation that has no download to sit beside.
  final List<String> untranslated;

  bool get settled => waiting.isEmpty;
}

class LegacyMediaDownloadExporter {
  LegacyMediaDownloadExporter({
    required this.port,
    required this.paths,
    required this.ids,
    required this.sink,
    required this.keyHash,
    this.externalDownloadsRoot,
    DateTime Function()? now,
    this.reserveBytes = 64 * 1024 * 1024,
  }) : _now = now ?? DateTime.now;

  final LegacyDownloadsPort port;
  final AndroidImportPaths paths;
  final LegacyDownloadIds ids;
  final LegacyDownloadSink sink;
  final EpisodeKeyHash keyHash;
  final DateTime Function() _now;

  /// Free space kept back on top of what a download needs.
  final int reserveBytes;

  /// Marks the issues this run wrote, so the next run replaces them instead of adding a second set.
  static const issueTag = 'legacy-media-downloads';

  String get _staging => p.join(paths.supportDir, 'legacy-media-export');
  String get translatedRoot => p.join(paths.supportDir, 'translated_subtitles');

  Future<LegacyExportResult> run() async {
    final list = await port.list();
    if (list == null || list.isEmpty) return const LegacyExportResult();
    final lost = <String>[];
    final waiting = <String>[];
    final unfinished = <String>[];
    final placed = <int>{}; // old episode ids with a converted download
    var converted = 0;
    for (final download in list) {
      final info = download.info;
      final name = info?.displayName ?? download.id;
      if (!download.completed) {
        unfinished.add(name);
        continue;
      }
      if (info == null) {
        lost.add(name);
        continue;
      }
      final target = ids.target(info.episodeId);
      if (target == null) {
        lost.add(name);
        continue;
      }
      final outcome = await _convertOne(download, info, target);
      switch (outcome) {
        case _Outcome.done:
          converted++;
          placed.add(info.episodeId);
        case _Outcome.noSpace:
          waiting.add(name);
        case _Outcome.failed:
          lost.add(name);
      }
    }
    final waitingEpisodes = {
      for (final d in list)
        if (d.completed && d.info != null && waiting.contains(d.info!.displayName)) d.info!.episodeId,
    };
    final untranslated = _untranslated(placed, waitingEpisodes);
    final dir = Directory(_staging);
    if (dir.existsSync() && dir.listSync().isEmpty) dir.deleteSync();
    return LegacyExportResult(converted: converted, lost: lost, waiting: waiting, unfinished: unfinished, untranslated: untranslated);
  }

  Future<_Outcome> _convertOne(LegacyDownload download, LegacyDownloadInfo info, DownloadTarget target) async {
    final queuedAt = info.addedAt > 0 ? info.addedAt : _now().millisecondsSinceEpoch;
    final itemId = MediaDownloadItem.makeId(target.episodeId, queuedAt);
    final existing = sink.itemForEpisode(target.episodeId);
    if (existing != null && existing.phase == MediaDownloadPhase.downloaded && _entryExists(existing)) {
      // An earlier run finished this one but stopped before deleting the old copy.
      await _finish(download, info, existing);
      return _Outcome.done;
    }
    final free = await port.freeBytes(paths.supportDir);
    if (free != null && free < download.bytes * 1.1 + reserveBytes) return _Outcome.noSpace;

    final work = Directory(p.join(_staging, download.id));
    final folder = sink.folderOf(itemId);
    final partial = Directory('${folder.path}.partial');
    var placed = false;
    MediaDownloadItem? item;
    try {
      if (work.existsSync()) work.deleteSync(recursive: true);
      if (partial.existsSync()) partial.deleteSync(recursive: true);
      work.createSync(recursive: true);
      final resources = await port.export(download.id, work.path);
      final plan = LegacyDownloadConverter.convert(download: download, resources: resources);
      partial.createSync(recursive: true);
      final bytes = _place(plan, partial);
      final subtitles = _copySubtitles(info, partial);
      _verify(plan, partial);
      if (folder.existsSync()) folder.deleteSync(recursive: true);
      partial.renameSync(folder.path);
      placed = true;
      final subtitleBytes = subtitles.fold(0, (sum, s) => sum + _length(p.join(folder.path, s.path)));
      final candidate = _item(target, info, plan, subtitles, queuedAt, bytes + subtitleBytes);
      if (!await sink.adopt(candidate)) throw const DownloadConversionFailure('The download list could not be saved');
      item = candidate;
    } on Object {
      for (final d in [partial, work, if (placed) folder]) {
        try {
          if (d.existsSync()) d.deleteSync(recursive: true);
        } on FileSystemException {
          // Left for the next run to clear.
        }
      }
      return _Outcome.failed;
    }
    // The new copy is saved. If removing the old one fails now, the next run finds this item and removes it again.
    try {
      await _finish(download, info, item);
    } on Object {
      // Nothing is lost: both copies exist.
    }
    return _Outcome.done;
  }

  /// The new copy is saved and whole: sidecar translations, then the old copy goes.
  Future<void> _finish(LegacyDownload download, LegacyDownloadInfo info, MediaDownloadItem item) async {
    _placeTranslations(info.episodeId, item);
    await port.remove(download.id);
    for (final d in [Directory(p.join(_staging, download.id)), Directory(p.join(_legacySubtitleRoot, '${info.episodeId}'))]) {
      try {
        if (d.existsSync()) d.deleteSync(recursive: true);
      } on FileSystemException {
        // Small files; the next run (or the user) clears them.
      }
    }
  }

  /// `<external files>/media-downloads` (`getExternalStorageDirectory()` + `media-downloads`); the internal folder when
  /// there is no card. Where native kept each episode's subtitle files, in `subtitles/<episode id>/`.
  final String? externalDownloadsRoot;

  String get _legacySubtitleRoot => p.join(externalDownloadsRoot ?? p.join(paths.supportDir, 'media-downloads'), 'subtitles');

  bool _entryExists(MediaDownloadItem item) {
    final entry = item.entryPath;
    return entry != null && File(p.join(sink.folderOf(item.id).path, entry)).existsSync();
  }

  /// Moves (or copies) the exported files and writes the playlists; returns the bytes of the files.
  int _place(ConvertedDownload plan, Directory folder) {
    var bytes = 0;
    final moved = <String>{};
    for (final MapEntry(key: path, value: resource) in plan.files.entries) {
      final target = File(p.join(folder.path, path));
      target.parent.createSync(recursive: true);
      final source = File(resource.file);
      if (moved.contains(resource.file)) {
        source.copySync(target.path);
      } else {
        try {
          source.renameSync(target.path);
        } on FileSystemException {
          source.copySync(target.path);
        }
        moved.add(resource.file);
      }
      bytes += resource.bytes;
    }
    for (final MapEntry(key: path, value: text) in plan.playlists.entries) {
      final target = File(p.join(folder.path, path));
      target.parent.createSync(recursive: true);
      target.writeAsStringSync(text, flush: true);
      bytes += utf8.encode(text).length;
    }
    return bytes;
  }

  /// The subtitles the old download kept as plain files, copied to `subs/`. A missing one is skipped, as native does.
  List<SavedSubtitle> _copySubtitles(LegacyDownloadInfo info, Directory folder) {
    final saved = <SavedSubtitle>[];
    for (final (index, s) in info.subtitles.indexed) {
      final from = File(s.path);
      if (!from.existsSync()) continue;
      final ext = p.extension(s.path).replaceFirst('.', '').toLowerCase();
      final format = const ['vtt', 'srt', 'ass', 'ssa'].contains(ext) ? ext : 'vtt';
      final path = 'subs/$index.$format';
      try {
        final to = File(p.join(folder.path, path))..parent.createSync(recursive: true);
        from.copySync(to.path);
        saved.add(SavedSubtitle(path: path, label: s.label, lang: s.lang, format: format));
      } on FileSystemException {
        continue;
      }
    }
    return saved;
  }

  /// Every file the plan names is there at the size Kotlin reported; every playlist is written.
  void _verify(ConvertedDownload plan, Directory folder) {
    for (final MapEntry(key: path, value: resource) in plan.files.entries) {
      final file = File(p.join(folder.path, path));
      if (!file.existsSync() || file.lengthSync() != resource.bytes) {
        throw DownloadConversionFailure('$path was not copied whole');
      }
    }
    for (final path in plan.playlists.keys) {
      if (!File(p.join(folder.path, path)).existsSync()) throw DownloadConversionFailure('$path was not written');
    }
    if (!File(p.join(folder.path, plan.entryPath)).existsSync()) throw const DownloadConversionFailure('The video file is missing');
  }

  MediaDownloadItem _item(
    DownloadTarget target,
    LegacyDownloadInfo info,
    ConvertedDownload plan,
    List<SavedSubtitle> subtitles,
    int queuedAt,
    int bytes,
  ) {
    final category = info.streamKind == 'sub' || info.streamKind == 'dub' ? info.streamKind : null;
    return MediaDownloadItem(
      episodeId: target.episodeId,
      mediaId: target.mediaId,
      sourceId: target.sourceId,
      mediaTitle: target.mediaTitle,
      mediaKind: target.mediaKind,
      episodeTitle: target.episodeTitle,
      episodeNumber: target.episodeNumber,
      season: target.season > 0 ? target.season.toInt() : null,
      episodeUrl: target.episodeUrl,
      category: category,
      artworkUrl: target.thumbnailUrl,
      queuedAt: queuedAt,
      phase: MediaDownloadPhase.downloaded,
      completedAt: _now().millisecondsSinceEpoch,
      streamLabel: info.label,
      quality: info.quality,
      container: plan.entryPath.endsWith('.m3u8') ? StreamContainer.hls : StreamContainer.fromRaw(info.container) ?? StreamContainer.mp4,
      headers: info.headers,
      entryPath: plan.entryPath,
      resources: [...plan.resources, for (final s in subtitles) DownloadResource(url: '', path: s.path)],
      subtitles: subtitles,
      done: {for (final r in plan.resources) r.path, for (final s in subtitles) s.path},
      bytes: bytes,
    );
  }

  static int _length(String path) {
    try {
      return File(path).lengthSync();
    } on FileSystemException {
      return 0;
    }
  }

  // MARK: Translated subtitles

  /// The old app's translated subtitles of this episode (`translated_subtitles/<hash>/<target>.<format>`) copied beside
  /// the downloaded video as `<name>.<target>.translated.<format>`, where the player lists them as tracks.
  void _placeTranslations(int oldEpisodeId, MediaDownloadItem item) {
    final folder = Directory(p.join(translatedRoot, keyHash(oldEpisodeId)));
    final entry = item.entryPath;
    if (!folder.existsSync() || entry == null) return;
    final base = p.join(sink.folderOf(item.id).path, p.withoutExtension(entry));
    for (final file in folder.listSync().whereType<File>()) {
      final name = p.basename(file.path);
      final dot = name.lastIndexOf('.');
      if (dot <= 0) continue;
      final format = name.substring(dot + 1).toLowerCase();
      if (!const ['srt', 'vtt', 'ass'].contains(format)) continue;
      try {
        file.copySync('$base.${name.substring(0, dot)}.translated.$format');
      } on FileSystemException {
        continue;
      }
    }
  }

  /// "Title · Episode" of every translated-subtitle folder that has no converted download beside it (and is not waiting
  /// for one), found by hashing every old episode id.
  List<String> _untranslated(Set<int> placed, Set<int> waiting) {
    final root = Directory(translatedRoot);
    if (!root.existsSync()) return const [];
    final folders = {for (final d in root.listSync().whereType<Directory>()) p.basename(d.path)};
    if (folders.isEmpty) return const [];
    final names = <String>[];
    for (final id in ids.episodeIds()) {
      if (!folders.contains(keyHash(id)) || placed.contains(id) || waiting.contains(id)) continue;
      if (ids.nameOf(id) case final name?) names.add(name);
    }
    return names;
  }
}

enum _Outcome { done, noSpace, failed }

/// This run's findings as issues, tagged so the next run replaces them.
List<MigrationIssue> legacyExportIssues(LegacyExportResult result) {
  final l10n = currentL10n();
  MigrationIssue issue(String message, List<String> items) =>
      MigrationIssue(message, area: MigrationArea.downloads, items: items, detail: LegacyMediaDownloadExporter.issueTag);
  return [
    if (result.lost.isNotEmpty) issue(l10n.coreImportEpisodeDownloadsLost, result.lost),
    if (result.unfinished.isNotEmpty) issue(l10n.coreImportEpisodeDownloadsUnfinished, result.unfinished),
    if (result.waiting.isNotEmpty) issue(l10n.coreImportEpisodeDownloadsWaiting, result.waiting),
    if (result.untranslated.isNotEmpty)
      MigrationIssue(l10n.coreImportSubtitleTranslationsLost, area: MigrationArea.translation, items: result.untranslated, detail: LegacyMediaDownloadExporter.issueTag),
  ];
}

/// [saved] without an earlier run's issues, then [fresh].
List<MigrationIssue> replaceExportIssues(List<MigrationIssue> saved, List<MigrationIssue> fresh) => [
  for (final i in saved)
    if (i.detail != LegacyMediaDownloadExporter.issueTag) i,
  ...fresh,
];
