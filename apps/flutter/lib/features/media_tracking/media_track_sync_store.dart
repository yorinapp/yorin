/// What the anime tracking remembers per linked entry beyond `media_track` (whose columns match Aniyomi's and
/// Android's): when each side last changed, the last failure, whether the show still airs, and the retry queue.
/// Kept as one small JSON value in the preferences so it survives restarts (port of `MediaTrackSyncStore.swift`).
library;

import '../../data/db/records.dart';
import 'media_track_rules.dart';
import 'tracker_http.dart';
import 'tracker_storage.dart';

class TrackSyncMeta {
  TrackSyncMeta({
    this.localUpdatedAt = 0,
    this.remoteUpdatedAt = 0,
    this.lastSyncedAt = 0,
    this.failure,
    this.needsLogin = false,
    this.airing,
  });

  factory TrackSyncMeta.fromJson(Map<String, Object?> json) => TrackSyncMeta(
        localUpdatedAt: jsonInt(json['localUpdatedAt']) ?? 0,
        remoteUpdatedAt: jsonInt(json['remoteUpdatedAt']) ?? 0,
        lastSyncedAt: jsonInt(json['lastSyncedAt']) ?? 0,
        failure: jsonString(json['failure']),
        needsLogin: jsonBool(json['needsLogin']) ?? false,
        airing: jsonBool(json['airing']),
      );

  /// When the local row last changed here.
  Millis localUpdatedAt;

  /// The tracker's `updatedAt` when last seen.
  Millis remoteUpdatedAt;

  /// When the two sides last agreed.
  Millis lastSyncedAt;

  /// The last push's failure, null once one succeeds.
  String? failure;
  bool needsLogin;

  /// Whether the show still airs (from the tracker), null when unknown.
  bool? airing;

  Map<String, Object?> toJson() => {
        'localUpdatedAt': localUpdatedAt,
        'remoteUpdatedAt': remoteUpdatedAt,
        'lastSyncedAt': lastSyncedAt,
        'failure': failure,
        'needsLogin': needsLogin,
        'airing': airing,
      };
}

class MediaTrackSyncData {
  MediaTrackSyncData({
    Map<String, TrackSyncMeta>? meta,
    MediaTrackRetryQueue? queue,
    Set<int>? promptDismissed,
    Map<String, int>? catchUpDismissed,
  })  : meta = meta ?? {},
        queue = queue ?? MediaTrackRetryQueue(),
        promptDismissed = promptDismissed ?? {},
        catchUpDismissed = catchUpDismissed ?? {};

  factory MediaTrackSyncData.fromJson(Map<String, Object?> json) => MediaTrackSyncData(
        meta: {
          for (final e in (jsonMap(json['meta']) ?? const {}).entries)
            if (jsonMap(e.value) case final value?) e.key: TrackSyncMeta.fromJson(value),
        },
        queue: MediaTrackRetryQueue.fromJson(json['queue']),
        promptDismissed: {
          if (json['promptDismissed'] is List)
            for (final id in json['promptDismissed']! as List) ?jsonInt(id),
        },
        catchUpDismissed: {
          for (final e in (jsonMap(json['catchUpDismissed']) ?? const {}).entries)
            e.key: ?jsonInt(e.value),
        },
      );

  final Map<String, TrackSyncMeta> meta;
  final MediaTrackRetryQueue queue;

  /// Media the first-play "Track on ...?" prompt was dismissed for.
  final Set<int> promptDismissed;

  /// The tracker progress a catch-up offer was dismissed at, per media.
  final Map<String, int> catchUpDismissed;

  static String key(int mediaId, int trackerId) => '$mediaId:$trackerId';

  Map<String, Object?> toJson() => {
        'meta': {for (final e in meta.entries) e.key: e.value.toJson()},
        'queue': queue.toJson(),
        'promptDismissed': promptDismissed.toList(),
        'catchUpDismissed': catchUpDismissed,
      };
}

/// Loads and saves [MediaTrackSyncData] in the preferences (not backed up, as Android); a [MemoryTrackerValues]
/// keeps it in memory (tests).
class MediaTrackSyncStore {
  MediaTrackSyncStore(this._values) : data = MediaTrackSyncData.fromJson(readJsonMap(_values, storageKey));

  static const storageKey = 'media_tracking_sync';

  final TrackerValues _values;
  final MediaTrackSyncData data;

  TrackSyncMeta meta(int mediaId, int trackerId) => data.meta[MediaTrackSyncData.key(mediaId, trackerId)] ?? TrackSyncMeta();

  void update(int mediaId, int trackerId, void Function(TrackSyncMeta meta) change) {
    final key = MediaTrackSyncData.key(mediaId, trackerId);
    final meta = data.meta[key] ?? TrackSyncMeta();
    change(meta);
    data.meta[key] = meta;
    _save();
  }

  void removeMeta(int mediaId, int trackerId) {
    data.meta.remove(MediaTrackSyncData.key(mediaId, trackerId));
    data.queue.remove(mediaId, trackerId);
    _save();
  }

  void changeQueue(void Function(MediaTrackRetryQueue queue) change) {
    change(data.queue);
    _save();
  }

  void dismissPrompt(int mediaId) {
    data.promptDismissed.add(mediaId);
    _save();
  }

  void dismissCatchUp(int mediaId, int progress) {
    data.catchUpDismissed['$mediaId'] = progress;
    _save();
  }

  int? catchUpDismissed(int mediaId) => data.catchUpDismissed['$mediaId'];

  void _save() => writeJson(_values, storageKey, data.toJson());
}
