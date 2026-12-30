/// Checks the media library for new episodes (iOS `MediaUpdateService`): every library title asks its source for the
/// detail and episode list, stored as the title page stores them (`MediaStore`); titles of one source go one at a
/// time, the sources side by side. AniList-backed titles ask AniList and ani.zip instead. A run already going is
/// joined instead of starting another. Runs at launch and on returning to the foreground at most every
/// [MediaUpdateService.minimumInterval], in the background refresh task, and on pull to refresh (which ignores the
/// interval); automatic runs announce new episodes with a notification.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/db/media_records.dart';
import '../../data/db/providers.dart';
import '../../data/db/records.dart' show Millis, nowMillis;
import '../../data/settings/setting_keys.dart';
import '../../data/settings/setting_value.dart';
import '../../data/settings/settings_providers.dart';
import '../../sources/media/media_models.dart';
import '../../sources/media/media_providers.dart';
import '../../l10n/l10n.dart' show currentL10n;
import '../library/library_modes.dart' show ModeSettingKeys;
import '../media_show/catalog/catalog_providers.dart' show aniListClientProvider;
import '../media_show/catalog/media_store.dart';
import '../media_show/detail/anilist_title.dart';
import '../media_show/media_target.dart';
import '../media_show/show/episode_extras.dart' show AniZipClient;
import '../media_show/show/tmdb_client.dart' show showHttpProvider;
import '../notifications/media_update_notifier.dart';
import '../update_errors/update_errors_store.dart' show updateErrorsProvider;
import '../update_errors/update_failures.dart';
import '../notifications/notification_providers.dart' show mediaUpdateNotifierProvider;
import '../settings/settings_keys.dart' show AppSettingKeys;

/// What started a run (iOS `MediaUpdateService.Trigger`).
enum MediaUpdateTrigger {
  launch,
  foreground,
  background,
  manual;

  /// Automatic runs announce new episodes with a notification; a pull to refresh shows them on screen.
  bool get isAutomatic => this != manual;
}

/// iOS `MediaUpdateDiff`.
abstract final class MediaUpdateDiff {
  /// Due when it never ran or [interval] seconds have passed since [last] (Unix seconds).
  static bool isDue({required double last, required double interval, DateTime? now}) {
    final seconds = (now ?? DateTime.now()).millisecondsSinceEpoch / 1000;
    return last <= 0 || seconds - last >= interval;
  }

  /// The episodes a refresh stored at [fetchedAt], newest first.
  static List<UpdatedEpisode> added(List<MediaEpisodeRecord> episodes, Millis fetchedAt) {
    final fresh = [for (final e in episodes) if (e.dateFetch == fetchedAt && e.id != null) e]
      ..sort((a, b) => b.episodeNumber.compareTo(a.episodeNumber));
    return [for (final e in fresh) UpdatedEpisode(id: e.id!, name: e.name, number: e.episodeNumber)];
  }
}

/// A title that got new episodes in a run.
class MediaUpdateResult {
  const MediaUpdateResult({required this.mediaId, required this.title, required this.added, this.episodes = const []});
  final int mediaId;
  final String title;
  final int added;

  /// The episodes stored by the run, newest first.
  final List<UpdatedEpisode> episodes;

  UpdatedMedia get updated => UpdatedMedia(mediaId: mediaId, title: title, episodes: episodes);
}

/// Asks a title's source for its detail and episodes; null when the source is not installed.
typedef MediaUpdateFetcher = Future<(MediaDetail, List<MediaEpisode>)?> Function(MediaRecord media);

class MediaUpdateService {
  MediaUpdateService(this._ref, {this.fetcher});
  final Ref _ref;

  static const minimumInterval = 6 * 3600.0;

  /// When the last run finished (Unix seconds), as iOS keeps `media_update_last_run`.
  static const lastRunKey = DoubleKey('media_update_last_run', SettingKind.double, 0, synced: false);

  /// Replaces the sources' answers (tests).
  final MediaUpdateFetcher? fetcher;

  Future<List<MediaUpdateResult>>? _running;

  /// The failures of the last run, "Title: message".
  List<String> failures = const [];

  /// The same failures with their source and reason, for the "Update errors" screen.
  List<UpdateFailure> failureDetails = const [];

  bool get isRunning => _running != null;

  /// An automatic refresh, when the media feature is on and the last one is long enough ago.
  Future<void> refreshIfDue(MediaUpdateTrigger trigger) async {
    final store = await _ref.read(settingsStoreProvider.future);
    if (!store.get(ModeSettingKeys.mediaEnabled)) return;
    if (!MediaUpdateDiff.isDue(last: store.get(lastRunKey), interval: minimumInterval)) return;
    await refresh(trigger: trigger);
  }

  /// Refreshes every library title now ([only]: just those media ids, a category header's "Update category"); joins a
  /// run already going.
  Future<List<MediaUpdateResult>> refresh({MediaUpdateTrigger trigger = MediaUpdateTrigger.manual, Set<int>? only}) {
    final running = _running;
    if (running != null) return running;
    // A full run replaces the last run's failures; a category's run adds its own.
    if (only == null) _ref.read(updateErrorsProvider.notifier).starting(const {UpdateFailureKind.media});
    final run = _run(only: only).then((results) => _finish(results, trigger, full: only == null)).whenComplete(() => _running = null);
    _running = run;
    return run;
  }

  Future<List<MediaUpdateResult>> _finish(
    List<MediaUpdateResult> results,
    MediaUpdateTrigger trigger, {
    bool full = true,
  }) async {
    final errors = _ref.read(updateErrorsProvider.notifier);
    if (full) {
      errors.finished(const {UpdateFailureKind.media}, failureDetails);
    } else {
      errors.add(failureDetails);
    }
    final store = await _ref.read(settingsStoreProvider.future);
    await store.set(lastRunKey, DateTime.now().millisecondsSinceEpoch / 1000);
    if (results.isNotEmpty && trigger.isAutomatic && store.get(SettingKeys.libraryUpdateInterval) > 0) {
      try {
        await _ref.read(mediaUpdateNotifierProvider).post([for (final r in results) r.updated]);
      } catch (_) {}
    }
    return results;
  }

  Future<(MediaDetail, List<MediaEpisode>)?> _liveFetch(MediaRecord media) async {
    // AniList-backed titles get their newly aired episodes too.
    if (AniListTitle.isAniList(media.sourceId)) {
      final id = AniListTitle.idOf(media.url);
      if (id == null) return null;
      final entry = await _ref.read(aniListClientProvider).media(id);
      if (entry == null) return null;
      final extras = await AniZipClient.episodes(_ref.read(showHttpProvider), anilistId: id);
      final english = _ref.read(settingsStoreProvider).value?.get(AppSettingKeys.englishTitles) ?? false;
      final detail = AniListTitle.detail(entry, extras: extras, english: english);
      return (detail, detail.episodes);
    }
    final manager = await _ref.read(mediaSourceManagerProvider.future);
    final host = manager.host(media.sourceId);
    if (host == null) return null;
    return MediaStore.fetch(host, media.url);
  }

  Future<List<MediaUpdateResult>> _run({Set<int>? only}) async {
    final collected = <String>[];
    final details = <UpdateFailure>[];
    // Read once, as iOS `database.mediaLibrary()` does (no stream to wait on in a background isolate).
    final library = _ref.read(mediaRepositoryProvider).library();
    final bySource = <int, List<MediaRecord>>{};
    for (final entry in library) {
      if (only != null && !only.contains(entry.media.id)) continue;
      bySource.putIfAbsent(entry.media.sourceId, () => []).add(entry.media);
    }
    final fetch = fetcher ?? _liveFetch;
    final perSource = await Future.wait([
      for (final titles in bySource.values) _update(titles, fetch, collected, details),
    ]);
    failures = collected;
    failureDetails = details;
    final results = [for (final r in perSource) ...r]
      ..sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
    return results;
  }

  Future<List<MediaUpdateResult>> _update(
    List<MediaRecord> titles,
    MediaUpdateFetcher fetch,
    List<String> failures,
    List<UpdateFailure> details,
  ) async {
    final results = <MediaUpdateResult>[];
    for (final media in titles) {
      final id = media.id;
      if (id == null) continue;
      try {
        final result = await _refresh(media, id, fetch);
        if (result != null) results.add(result);
      } catch (error) {
        failures.add('${media.title}: $error');
        details.add(
          UpdateFailure.fromError(
            kind: UpdateFailureKind.media,
            titleId: id,
            title: media.title,
            coverUrl: media.thumbnailUrl,
            sourceId: media.sourceId,
            sourceName: _sourceName(media.sourceId),
            error: error,
          ),
        );
      }
    }
    return results;
  }

  /// One title's refresh: its episodes stored, and what is new (null when the source has nothing or nothing changed).
  Future<MediaUpdateResult?> _refresh(MediaRecord media, int id, MediaUpdateFetcher fetch) async {
    final fetched = await fetch(media);
    if (fetched == null || fetched.$2.isEmpty) return null;
    final (detail, list) = fetched;
    final now = nowMillis();
    final repository = _ref.read(mediaRepositoryProvider);
    final stored = MediaStore.store(
      repository,
      detail,
      list,
      MediaTarget(
        sourceId: media.sourceId,
        url: media.url,
        title: media.title,
        coverUrl: media.thumbnailUrl,
        kind: media.kind,
      ),
      now: now,
    );
    if (stored.added <= 0) return null;
    return MediaUpdateResult(
      mediaId: id,
      title: stored.media.title,
      added: stored.added,
      episodes: MediaUpdateDiff.added(repository.episodesOf(id), now),
    );
  }

  /// The "Update errors" screen's Retry: one title, with the live source; throws what went wrong.
  Future<void> refreshOne(int mediaId) async {
    final media = _ref.read(mediaRepositoryProvider).byId(mediaId);
    if (media == null) throw StateError('Title not found in the library');
    await _refresh(media, mediaId, fetcher ?? _liveFetch);
  }

  String _sourceName(int sourceId) {
    try {
      final manager = _ref.read(mediaSourceManagerProvider).value;
      return manager?.installedSource(sourceId)?.entry.name ?? currentL10n().coreUnknownSource;
    } catch (_) {
      return currentL10n().coreUnknownSource;
    }
  }
}

final mediaUpdateServiceProvider = Provider<MediaUpdateService>(MediaUpdateService.new);
