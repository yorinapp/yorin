/// Riverpod wiring for the media tracking: the clients, the manager and the live views the screens watch.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/db/media_records.dart';
import '../../data/db/providers.dart';
import 'ani_zip.dart';
import 'anime_apis.dart';
import 'anime_tracker_service.dart';
import 'media_track_sync_store.dart';
import 'media_tracking_manager.dart';
import 'simkl_client.dart';
import 'tracker_http.dart';
import 'tracker_logins.dart';
import 'tracker_models.dart';
import 'tracker_storage.dart';
import 'trakt_client.dart';

/// Trakt and Simkl, with their saved logins loaded.
final traktClientProvider = FutureProvider<TraktClient>((ref) async {
  final client = TraktClient(
    transport: ref.watch(trackerTransportProvider),
    values: await ref.watch(trackerValuesProvider.future),
    secrets: ref.watch(trackerSecretsProvider),
  );
  client.onExpired = () => _markTvExpired(ref, MediaTracker.trakt);
  await client.load();
  return client;
});

/// A rejected Trakt or Simkl login: Settings shows "Login expired · log in again" (iOS `tv.onLoginExpired`).
void _markTvExpired(Ref ref, MediaTracker tracker) {
  ref.read(trackerLoginsProvider).markExpired(tracker);
  ref.read(mediaTrackingManagerProvider)?.bump();
}

final simklClientProvider = FutureProvider<SimklClient>((ref) async {
  final client = SimklClient(
    transport: ref.watch(trackerTransportProvider),
    values: await ref.watch(trackerValuesProvider.future),
    secrets: ref.watch(trackerSecretsProvider),
  );
  client.onExpired = () => _markTvExpired(ref, MediaTracker.simkl);
  await client.load();
  return client;
});

/// The live tracker service over the logins, Trakt, Simkl and ani.zip. Tests and previews override it.
final animeTrackerServiceProvider = FutureProvider<AnimeTrackerService>((ref) async {
  final logins = ref.watch(trackerLoginsProvider);
  final trakt = await ref.watch(traktClientProvider.future);
  final simkl = await ref.watch(simklClientProvider.future);
  final aniZip = await ref.watch(aniZipClientProvider.future);
  return LiveAnimeTrackerService(
    logins: logins,
    caller: TrackerCaller(ref.watch(trackerTransportProvider), logins),
    aniZip: aniZip,
    tv: LiveTvTracker(trakt: trakt, simkl: simkl),
  );
});

/// The media tracking manager, ready once the saved logins and bookkeeping are loaded.
final mediaTrackingProvider = FutureProvider<MediaTrackingManager>((ref) async {
  final values = await ref.watch(trackerValuesProvider.future);
  final service = await ref.watch(animeTrackerServiceProvider.future);
  final manager = MediaTrackingManager(
    media: ref.watch(mediaRepositoryProvider),
    service: service,
    store: MediaTrackSyncStore(values),
    values: values,
    readSyncMode: () => switch (values.getString('tracker_read_sync_mode')) {
      'always' => TrackerReadSyncMode.always,
      'never' => TrackerReadSyncMode.never,
      _ => TrackerReadSyncMode.ask,
    },
    scoreSyncEnabled: () => values.getBool('tracker_sync_personal_score') ?? true,
  );
  ref.onDispose(manager.dispose);
  // Anything left in the retry queue from the last run goes out again.
  manager.scheduleRetry();
  return manager;
});

/// The manager once it is ready, null before that.
final mediaTrackingManagerProvider = Provider<MediaTrackingManager?>((ref) => ref.watch(mediaTrackingProvider).value);

/// Goes up whenever a row, a sync state or an offer changes: screens watch it to rebuild their chips and badges.
final mediaTrackingRevisionProvider = NotifierProvider<MediaTrackingRevision, int>(MediaTrackingRevision.new);

class MediaTrackingRevision extends Notifier<int> {
  @override
  int build() {
    final manager = ref.watch(mediaTrackingManagerProvider);
    if (manager == null) return 0;
    void listener() => state = manager.revision;
    manager.addListener(listener);
    ref.onDispose(() => manager.removeListener(listener));
    return manager.revision;
  }
}

/// A media's links in its kind's scope.
final mediaTracksProvider = Provider.family<List<MediaTrackRecord>, int>((ref, mediaId) {
  ref.watch(mediaTrackingRevisionProvider);
  return ref.watch(mediaTrackingManagerProvider)?.tracks(mediaId) ?? const [];
});

/// The media's kind (anime when unknown).
final mediaTrackingKindProvider = Provider.family<MediaKind, int>((ref, mediaId) {
  return ref.watch(mediaTrackingManagerProvider)?.kind(mediaId) ?? MediaKind.anime;
});

/// One link's sync state.
final mediaTrackSyncStateProvider = Provider.family<MediaTrackSyncState, ({int mediaId, int trackerId})>((ref, key) {
  ref.watch(mediaTrackingRevisionProvider);
  return ref.watch(mediaTrackingManagerProvider)?.state(key.mediaId, key.trackerId) ?? const SyncedState();
});

/// The catch-up offer for a media, if there is one.
final mediaCatchUpOfferProvider = Provider.family<CatchUpOffer?, int>((ref, mediaId) {
  ref.watch(mediaTrackingRevisionProvider);
  return ref.watch(mediaTrackingManagerProvider)?.catchUpOffers[mediaId];
});

/// The poster badges for the media library (the library screens read it).
final mediaTrackBadgesProvider = Provider<Map<int, MediaTrackBadge>>((ref) {
  ref.watch(mediaTrackingRevisionProvider);
  return ref.watch(mediaTrackingManagerProvider)?.badges() ?? const {};
});

/// "Update trackers after watching".
final mediaTrackUpdateModeProvider = Provider<MediaTrackUpdateMode>((ref) {
  ref.watch(mediaTrackingRevisionProvider);
  return ref.watch(mediaTrackingManagerProvider)?.updateMode ?? MediaTrackUpdateMode.always;
});

/// Trakt and Simkl as logged-in / out, for settings rows.
final tvTrackerLoggedInProvider = Provider.family<bool, MediaTracker>((ref, tracker) {
  ref.watch(mediaTrackingRevisionProvider);
  return ref.watch(mediaTrackingManagerProvider)?.service.isLoggedIn(tracker) ?? false;
});

/// Whether Trakt or Simkl rejected its saved login ("Login expired · log in again").
final tvTrackerExpiredProvider = Provider.family<bool, MediaTracker>((ref, tracker) {
  ref.watch(mediaTrackingRevisionProvider);
  return ref.watch(trackerLoginsProvider).isExpired(tracker);
});
