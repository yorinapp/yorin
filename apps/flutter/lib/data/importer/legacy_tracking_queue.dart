/// The native Android app's queue of tracker updates that could not be sent yet (`DelayedTrackingStore.kt`,
/// `shared_prefs/tracking_queue.xml`): one `<float name="<track id>" value="<last chapter read>" />` per tracked
/// manga, the track id being the old database's `manga_track.id`.
///
/// This only reads the queue; the importer finds each entry's title and puts it on `PendingTrackUpdates`.
library;

import 'shared_prefs_xml.dart';

/// One tracker update still waiting in the old app: set the tracked entry [trackId] to [lastChapterRead].
class NativeQueuedTrackUpdate {
  const NativeQueuedTrackUpdate({required this.trackId, required this.lastChapterRead});

  /// The old `manga_track.id`.
  final int trackId;
  final double lastChapterRead;

  @override
  bool operator ==(Object other) =>
      other is NativeQueuedTrackUpdate && other.trackId == trackId && other.lastChapterRead == lastChapterRead;

  @override
  int get hashCode => Object.hash(trackId, lastChapterRead);

  @override
  String toString() => 'NativeQueuedTrackUpdate($trackId, $lastChapterRead)';
}

/// The queue in [prefs] (the parsed `tracking_queue.xml`), by track id. Entries whose key is not a number or whose
/// value is not a finite, non-negative number are skipped, as native would never have written them. A Kotlin `Float`
/// reads back with its binary noise (12.1 as 12.100000381469727), so values are rounded to three decimals, finer than
/// any chapter number.
List<NativeQueuedTrackUpdate> parseNativeTrackingQueue(SharedPrefsFile prefs) {
  final updates = <NativeQueuedTrackUpdate>[];
  for (final MapEntry(:key, :value) in prefs.values.entries) {
    final id = int.tryParse(key);
    final chapter = switch (value) {
      final double v => v,
      final int v => v.toDouble(),
      _ => null,
    };
    if (id == null || chapter == null || !chapter.isFinite || chapter < 0) continue;
    updates.add(NativeQueuedTrackUpdate(trackId: id, lastChapterRead: (chapter * 1000).roundToDouble() / 1000));
  }
  return updates..sort((a, b) => a.trackId.compareTo(b.trackId));
}

/// [parseNativeTrackingQueue] over `<sharedPrefsDir>/tracking_queue.xml`; empty when the file is absent or unreadable.
List<NativeQueuedTrackUpdate> readNativeTrackingQueue(String sharedPrefsDir) =>
    parseNativeTrackingQueue(SharedPrefsFile.read(sharedPrefsDir, 'tracking_queue'));
