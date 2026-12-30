/// Episode download queue rules (port of `MediaCore/MediaDownloadQueue.swift`), apart from files and network:
/// which items run, wait or pause. `schedule` says what to start and what to stop; the center does the work.
library;

import '../../domain/media/hls_download_plan.dart';
import '../../domain/media/media_models.dart';
import 'chapter_download_logic.dart' show formattedSize;
import 'download_network.dart';
import '../../l10n/l10n.dart';

/// Where an episode download stands (the Android names, so both apps say the same thing).
enum MediaDownloadPhase {
  /// Asking the source for streams and checking them.
  preparing,
  queued,
  downloading,

  /// Wi-Fi only on mobile data, or no connection at all (`waitingForWifi` says which).
  waiting,
  paused,
  failed,
  downloaded;

  /// Still on its way (not finished, failed or paused).
  bool get isActive => this == preparing || this == queued || this == downloading || this == waiting;

  static MediaDownloadPhase parse(String? raw) => values.firstWhere((p) => p.name == raw, orElse: () => MediaDownloadPhase.preparing);
}

/// A subtitle saved next to the video.
class SavedSubtitle {
  const SavedSubtitle({required this.path, required this.label, this.lang, this.format});

  final String path;
  final String label;
  final String? lang;
  final String? format;

  Map<String, Object?> toJson() => {'path': path, 'label': label, if (lang != null) 'lang': lang, if (format != null) 'format': format};

  static SavedSubtitle fromJson(Map<String, Object?> json) => SavedSubtitle(
    path: json['path'] as String? ?? '',
    label: json['label'] as String? ?? '',
    lang: json['lang'] as String?,
    format: json['format'] as String?,
  );
}

/// One episode (or movie) download: what it is, which stream it saves and how far it got. Each attempt has its own id
/// (`media-episode-<episodeId>-<queuedAt>`), so a retry never inherits the failed attempt's URLs.
class MediaDownloadItem {
  MediaDownloadItem({
    required this.episodeId,
    required this.mediaId,
    required this.sourceId,
    required this.mediaTitle,
    required this.mediaKind,
    required this.episodeTitle,
    required this.episodeNumber,
    this.season,
    required this.episodeUrl,
    this.category,
    this.artworkUrl,
    required this.queuedAt,
    this.phase = MediaDownloadPhase.preparing,
    this.waitingForWifi = false,
    this.error,
    this.completedAt,
    this.streamLabel,
    this.quality,
    this.container,
    Map<String, String>? headers,
    this.entryPath,
    List<DownloadResource>? resources,
    List<SavedSubtitle>? subtitles,
    Set<String>? done,
    this.bytes = 0,
    this.expectedBytes,
  }) : id = makeId(episodeId, queuedAt),
       headers = headers ?? {},
       resources = resources ?? [],
       subtitles = subtitles ?? [],
       done = done ?? {};

  final String id;
  final int episodeId;
  final int mediaId;
  final int sourceId;
  final String mediaTitle;

  /// `MediaKind.code` (0 anime, 1 TV, 2 movie).
  final int mediaKind;

  /// "S1·E5 · Title", or the movie's title.
  final String episodeTitle;
  final double episodeNumber;
  final int? season;

  /// The source's episode URL (or the Stremio video ref), resolved again on every attempt.
  final String episodeUrl;

  /// "sub" / "dub", passed to the source.
  final String? category;
  final String? artworkUrl;
  final int queuedAt;

  MediaDownloadPhase phase;
  bool waitingForWifi;
  String? error;
  int? completedAt;

  // The chosen stream.
  String? streamLabel;
  String? quality;
  StreamContainer? container;
  Map<String, String> headers;

  /// The file the player opens, relative to the item's folder (`index.m3u8`, `video.mp4`).
  String? entryPath;
  List<DownloadResource> resources;
  List<SavedSubtitle> subtitles;

  /// Paths already on disk.
  Set<String> done;

  /// Bytes on disk, and the full size when the server said (single files).
  int bytes;
  int? expectedBytes;

  static String makeId(int episodeId, int queuedAt) => 'media-episode-$episodeId-$queuedAt';

  /// Subtitles are optional: one missing file never fails the episode.
  bool isOptional(String path) => subtitles.any((s) => s.path == path);

  /// The files that must arrive before the item is complete.
  List<DownloadResource> get required => resources.where((r) => !isOptional(r.path)).toList();

  /// 0 to 1: bytes for a single file whose size is known, else files done.
  double get progress {
    if (phase == MediaDownloadPhase.downloaded) return 1;
    final need = required;
    final expected = expectedBytes;
    if (expected != null && expected > 0 && need.length <= 1) return (bytes / expected).clamp(0, 1).toDouble();
    if (need.isEmpty) return 0;
    return need.where((r) => done.contains(r.path)).length / need.length;
  }

  bool get isComplete {
    final need = required;
    return need.isNotEmpty && need.every((r) => done.contains(r.path));
  }

  /// A fresh attempt: same episode, new id, nothing chosen yet.
  MediaDownloadItem retried(int now) => MediaDownloadItem(
    episodeId: episodeId,
    mediaId: mediaId,
    sourceId: sourceId,
    mediaTitle: mediaTitle,
    mediaKind: mediaKind,
    episodeTitle: episodeTitle,
    episodeNumber: episodeNumber,
    season: season,
    episodeUrl: episodeUrl,
    category: category,
    artworkUrl: artworkUrl,
    queuedAt: now,
  );

  /// The status line of the Downloads screen (iOS `statusText`).
  String get statusText => switch (phase) {
    MediaDownloadPhase.preparing => currentL10n().coreDownloadPreparing,
    MediaDownloadPhase.queued => currentL10n().coreDownloadQueued,
    MediaDownloadPhase.downloading => '${(progress * 100).floor()}%',
    MediaDownloadPhase.waiting => waitingForWifi ? currentL10n().coreDownloadWaitingWifi : currentL10n().coreDownloadWaitingConnection,
    MediaDownloadPhase.paused => currentL10n().coreDownloadPaused,
    MediaDownloadPhase.failed => error ?? currentL10n().coreDownloadFailed,
    MediaDownloadPhase.downloaded => formattedSize(bytes),
  };

  /// The accessibility label's state.
  String get accessibilityStatus => switch (phase) {
    MediaDownloadPhase.downloading => currentL10n().coreDownloadDownloadingPercent((progress * 100).floor()),
    MediaDownloadPhase.failed => currentL10n().coreDownloadFailed,
    MediaDownloadPhase.downloaded => currentL10n().coreDownloadDownloadedSize(formattedSize(bytes)),
    _ => statusText,
  };

  Map<String, Object?> toJson() => {
    'id': id,
    'episodeID': episodeId,
    'mediaID': mediaId,
    'sourceID': sourceId,
    'mediaTitle': mediaTitle,
    'mediaKind': mediaKind,
    'episodeTitle': episodeTitle,
    'episodeNumber': episodeNumber,
    if (season != null) 'season': season,
    'episodeURL': episodeUrl,
    if (category != null) 'category': category,
    if (artworkUrl != null) 'artworkURL': artworkUrl,
    'queuedAt': queuedAt,
    'phase': phase.name,
    'waitingForWiFi': waitingForWifi,
    if (error != null) 'error': error,
    if (completedAt != null) 'completedAt': completedAt,
    if (streamLabel != null) 'streamLabel': streamLabel,
    if (quality != null) 'quality': quality,
    if (container != null) 'container': container!.rawValue,
    'headers': headers,
    if (entryPath != null) 'entryPath': entryPath,
    'resources': [for (final r in resources) r.toJson()],
    'subtitles': [for (final s in subtitles) s.toJson()],
    'done': done.toList()..sort(),
    'bytes': bytes,
    if (expectedBytes != null) 'expectedBytes': expectedBytes,
  };

  static MediaDownloadItem fromJson(Map<String, Object?> json) {
    final item = MediaDownloadItem(
      episodeId: (json['episodeID'] as num?)?.toInt() ?? 0,
      mediaId: (json['mediaID'] as num?)?.toInt() ?? 0,
      sourceId: (json['sourceID'] as num?)?.toInt() ?? 0,
      mediaTitle: json['mediaTitle'] as String? ?? '',
      mediaKind: (json['mediaKind'] as num?)?.toInt() ?? 0,
      episodeTitle: json['episodeTitle'] as String? ?? '',
      episodeNumber: (json['episodeNumber'] as num?)?.toDouble() ?? -1,
      season: (json['season'] as num?)?.toInt(),
      episodeUrl: json['episodeURL'] as String? ?? '',
      category: json['category'] as String?,
      artworkUrl: json['artworkURL'] as String?,
      queuedAt: (json['queuedAt'] as num?)?.toInt() ?? 0,
      phase: MediaDownloadPhase.parse(json['phase'] as String?),
      waitingForWifi: json['waitingForWiFi'] as bool? ?? false,
      error: json['error'] as String?,
      completedAt: (json['completedAt'] as num?)?.toInt(),
      streamLabel: json['streamLabel'] as String?,
      quality: json['quality'] as String?,
      container: StreamContainer.fromRaw(json['container'] as String?),
      headers: {for (final e in (json['headers'] as Map? ?? const {}).entries) '${e.key}': '${e.value}'},
      entryPath: json['entryPath'] as String?,
      resources: [for (final r in json['resources'] as List? ?? const []) DownloadResource.fromJson((r as Map).cast<String, Object?>())],
      subtitles: [for (final s in json['subtitles'] as List? ?? const []) SavedSubtitle.fromJson((s as Map).cast<String, Object?>())],
      done: {for (final d in json['done'] as List? ?? const []) '$d'},
      bytes: (json['bytes'] as num?)?.toInt() ?? 0,
      expectedBytes: (json['expectedBytes'] as num?)?.toInt(),
    );
    return item;
  }
}

/// What the queue decides to start and stop.
class MediaSchedule {
  MediaSchedule({List<String>? start, List<String>? stop}) : start = start ?? [], stop = stop ?? [];
  final List<String> start;
  final List<String> stop;
}

/// The queue's rules, apart from the network and the files.
class MediaDownloadQueue {
  MediaDownloadQueue({List<MediaDownloadItem>? items, this.pausedAll = false}) : items = items ?? [];

  final List<MediaDownloadItem> items;

  /// Pause all (the Downloads screen's button).
  bool pausedAll;

  MediaDownloadItem? operator [](String id) {
    for (final i in items) {
      if (i.id == id) return i;
    }
    return null;
  }

  /// The download for an episode (the newest attempt).
  MediaDownloadItem? itemForEpisode(int episodeId) {
    for (final i in items.reversed) {
      if (i.episodeId == episodeId) return i;
    }
    return null;
  }

  void update(String id, void Function(MediaDownloadItem item) change) {
    final item = this[id];
    if (item != null) change(item);
  }

  /// Adds a new download unless the episode already has one that isn't failed. Returns whether it was added.
  bool enqueue(MediaDownloadItem item) {
    final existing = itemForEpisode(item.episodeId);
    if (existing != null && existing.phase != MediaDownloadPhase.failed) return false;
    items.removeWhere((i) => i.episodeId == item.episodeId);
    item.phase = MediaDownloadPhase.preparing;
    items.add(item);
    return true;
  }

  /// Preparing is done: the item waits for its turn.
  void prepared(String id) => update(id, (item) {
    if (item.phase == MediaDownloadPhase.preparing) item.phase = MediaDownloadPhase.queued;
  });

  void pause(String id) => update(id, (item) {
    if (item.phase.isActive) {
      item.phase = MediaDownloadPhase.paused;
      item.waitingForWifi = false;
    }
  });

  /// Resuming one item while everything is paused resumes the whole queue.
  void resume(String id) {
    if (pausedAll) resumeAll();
    update(id, (item) {
      if (item.phase == MediaDownloadPhase.paused) {
        item.phase = item.resources.isEmpty ? MediaDownloadPhase.preparing : MediaDownloadPhase.queued;
      }
    });
  }

  void pauseAll() {
    pausedAll = true;
    for (final item in items) {
      if (item.phase.isActive && item.phase != MediaDownloadPhase.preparing) {
        item.phase = MediaDownloadPhase.paused;
        item.waitingForWifi = false;
      }
    }
  }

  void resumeAll() {
    pausedAll = false;
    for (final item in items) {
      if (item.phase == MediaDownloadPhase.paused) {
        item.phase = item.resources.isEmpty ? MediaDownloadPhase.preparing : MediaDownloadPhase.queued;
      }
    }
  }

  void fail(String id, String message) => update(id, (item) {
    item.phase = MediaDownloadPhase.failed;
    item.error = message;
    item.waitingForWifi = false;
  });

  void complete(String id, int now) => update(id, (item) {
    item.phase = MediaDownloadPhase.downloaded;
    item.completedAt = now;
    item.error = null;
    item.waitingForWifi = false;
  });

  /// Replaces a failed (or any unfinished) attempt with a fresh one; returns its id.
  String? retry(String id, int now) {
    final index = items.indexWhere((i) => i.id == id);
    if (index < 0 || items[index].phase == MediaDownloadPhase.downloaded) return null;
    final fresh = items[index].retried(now);
    items[index] = fresh;
    return fresh.id;
  }

  MediaDownloadItem? remove(String id) {
    final index = items.indexWhere((i) => i.id == id);
    return index < 0 ? null : items.removeAt(index);
  }

  /// What to start and what to stop, given how many may run at once and the network. Items that can't run on this
  /// network wait (and running ones stop); waiting ones go back in line once it allows them.
  MediaSchedule schedule({required int limit, required NetworkState network, required bool wifiOnly}) {
    final allowed = network.online && !(wifiOnly && network.expensive);
    final plan = MediaSchedule();
    for (final item in items) {
      final phase = item.phase;
      if (!allowed &&
          (phase == MediaDownloadPhase.downloading || phase == MediaDownloadPhase.queued || phase == MediaDownloadPhase.waiting)) {
        if (phase == MediaDownloadPhase.downloading) plan.stop.add(item.id);
        item.phase = MediaDownloadPhase.waiting;
        item.waitingForWifi = network.online;
      } else if (allowed && phase == MediaDownloadPhase.waiting) {
        item.phase = MediaDownloadPhase.queued;
        item.waitingForWifi = false;
      }
    }
    if (!allowed || pausedAll) return plan;
    var running = items.where((i) => i.phase == MediaDownloadPhase.downloading).length;
    for (final item in items) {
      if (item.phase != MediaDownloadPhase.queued) continue;
      if (running >= (limit < 1 ? 1 : limit)) break;
      item.phase = MediaDownloadPhase.downloading;
      running++;
      plan.start.add(item.id);
    }
    return plan;
  }

  Map<String, Object?> toJson() => {
    'items': [for (final i in items) i.toJson()],
    'pausedAll': pausedAll,
  };

  static MediaDownloadQueue fromJson(Map<String, Object?> json) => MediaDownloadQueue(
    items: [for (final i in json['items'] as List? ?? const []) MediaDownloadItem.fromJson((i as Map).cast<String, Object?>())],
    pausedAll: json['pausedAll'] as bool? ?? false,
  );
}
