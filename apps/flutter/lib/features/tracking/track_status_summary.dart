/// The library's tracker statuses as the Library and the updater read them (iOS `TrackStatusBadge`): one summary per
/// series for the updater's "tracker finished" rule and every status for the smart categories' "Tracker status is".
/// The overrides below connect them; the integrator adds [trackStatusOverrides] to the root scope.
library;

import 'dart:async';

import 'package:flutter_riverpod/misc.dart' show Override;

import '../../data/db/providers.dart';
import '../../data/db/repositories/track_repository.dart';
import '../../data/tracking/tracker_id.dart';
import '../../data/tracking/tracking_manager.dart';
import '../../data/tracking/tracking_options.dart';
import '../recents/library_update/library_updater.dart';
import '../recents/library_update/update_rules.dart';
import '../settings/smart_categories.dart';

/// A tracker's stored status in the common vocabulary, or null for one with no equivalent ("Rewatching").
SmartTrackStatus? smartTrackStatus(int syncId, int status) {
  final tracker = TrackerId.fromId(syncId);
  if (tracker == null) return null;
  if (status == tracker.completedStatus) return SmartTrackStatus.completed;
  if (status == tracker.readingStatus) return SmartTrackStatus.reading;
  if (status == tracker.planningStatus) return SmartTrackStatus.planToRead;
  if (status == tracker.pausedStatus) return SmartTrackStatus.onHold;
  if (tracker.statusTitle(status).toLowerCase().contains('drop')) return SmartTrackStatus.dropped;
  return null;
}

/// Every status a series' trackers report, as [SmartTrackStatus] indexes, by manga id.
Map<int, Set<int>> smartStatusesOf(Map<int, List<LibraryTrack>> tracks) => {
  for (final MapEntry(:key, :value) in tracks.entries)
    key: {
      for (final t in value)
        if (smartTrackStatus(t.syncId, t.status) case final s?) s.index,
    },
};

/// One status per series: the highest ranked (completed over dropped over on hold over reading over planned).
Map<int, TrackStatus> trackSummariesOf(Map<int, List<LibraryTrack>> tracks) {
  final result = <int, TrackStatus>{};
  for (final MapEntry(:key, :value) in tracks.entries) {
    SmartTrackStatus? best;
    for (final t in value) {
      final s = smartTrackStatus(t.syncId, t.status);
      if (s != null && (best == null || s.index > best.index)) best = s;
    }
    result[key] = switch (best) {
      SmartTrackStatus.completed => TrackStatus.completed,
      SmartTrackStatus.dropped => TrackStatus.dropped,
      SmartTrackStatus.reading => TrackStatus.reading,
      _ => TrackStatus.other,
    };
  }
  return result;
}

List<Override> trackStatusOverrides() => [
  smartTrackStatusesProvider.overrideWith(
    (ref) => smartStatusesOf(ref.watch(libraryTracksProvider).value ?? const {}),
  ),
  libraryTrackStatusesProvider.overrideWith((ref) {
    final tracks = ref.watch(trackRepositoryProvider);
    return () => trackSummariesOf(tracks.libraryTracks());
  }),
  // "Refresh on library update": pulls the library's linked entries after each update (iOS `LibraryUpdater`).
  libraryUpdateFinishedProvider.overrideWith(
    (ref) => () {
      if (!(ref.read(refreshOnLibraryUpdateProvider))) return;
      final ids = ref.read(trackRepositoryProvider).libraryTracks().keys.toList();
      if (ids.isEmpty) return;
      unawaited(ref.read(trackingManagerProvider.notifier).refreshLibrary(ids).then((_) {}, onError: (_) {}));
    },
  ),
];
