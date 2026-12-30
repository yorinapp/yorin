/// Runs library updates, like J2K's `LibraryUpdateJob` (iOS `LibraryUpdater`): sources in parallel, each source's
/// manga one at a time, new chapters synced, optionally downloaded, and summarised in a notification.
///
/// This is a plain service class: the Recents tab, the Library menu and the background entry points all use the one
/// from [libraryUpdaterProvider]. What the operating system provides (notifications, background wake-ups, the
/// network check) is behind [UpdateNotifier], `LibraryUpdateScheduler` and [NetworkGate].
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/db/providers.dart';
import '../../../data/db/records.dart';
import '../../../data/db/repositories/category_repository.dart';
import '../../../data/db/repositories/chapter_repository.dart';
import '../../../data/db/repositories/manga_repository.dart';
import '../../../data/settings/setting_keys.dart';
import '../../../data/settings/setting_value.dart';
import '../../../data/settings/settings_providers.dart';
import '../../../data/settings/settings_store.dart';
import '../../../domain/manga.dart';
import '../../../domain/series_relink.dart';
import '../../../sources/manga_source.dart';
import '../../../sources/mihon/mihon_source.dart' show MihonSource, storedSourceChapters;
import '../../settings/settings_keys.dart' show AppSettingKeys;
import '../../update_errors/update_failures.dart';
import '../../update_errors/update_errors_store.dart' show updateErrorsProvider;
import '../../../data/downloads/download_providers.dart' show downloadSourceName;
import 'update_notifications.dart';
import 'update_rules.dart';
import 'update_scheduling.dart';

/// J2K's "categories to include / exclude in global update" (iOS `LibraryUpdateSettings`): stored by name, not by row
/// id (which differs between devices); the default category is [defaultCategoryKey].
const includedCategoriesKey = StringsKey('library_update_category_names', SettingKind.strings, []);
const excludedCategoriesKey = StringsKey('library_update_category_names_exclude', SettingKind.strings, []);

/// The default category ("no categories"); a real category cannot have an empty name.
const defaultCategoryKey = '';

/// Category keys (names, or the default key) as this device's row ids; names no category has any more drop out, so a
/// deleted included category does not stop every update.
Set<int> resolveCategories(Set<String> keys, List<CategoryRecord> categories) => {
      for (final key in keys)
        if (key == defaultCategoryKey)
          CategoryRecord.defaultId
        else
          ?categories.where((c) => c.name == key).firstOrNull?.id,
    };

/// Whether a library series keeps its own title when details refresh: Android's "Update library titles to match source"
/// is off (its default). Other platforms always take the source's title, as the iPhone app does.
bool titlesKeptOnThisDevice(SettingsStore store) =>
    defaultTargetPlatform == TargetPlatform.android && !store.get(AppSettingKeys.updateLibraryTitles);

/// The settings a run reads once at its start.
class LibraryUpdateConfig {
  const LibraryUpdateConfig({
    this.restrictions = const {},
    this.refreshDetails = true,
    this.keepLibraryTitles = false,
    this.includedCategories = const {},
    this.excludedCategories = const {},
    this.deviceRestrictions = const {'wifi'},
  });

  factory LibraryUpdateConfig.read(SettingsStore store) => LibraryUpdateConfig(
        restrictions: store.get(SettingKeys.libraryUpdateRestrictions).toSet(),
        refreshDetails: store.get(SettingKeys.libraryUpdateRefreshDetails),
        keepLibraryTitles: titlesKeptOnThisDevice(store),
        includedCategories: store.get(includedCategoriesKey).toSet(),
        excludedCategories: store.get(excludedCategoriesKey).toSet(),
        deviceRestrictions: store.get(SettingKeys.libraryUpdateDeviceRestrictions).toSet(),
      );

  final Set<String> restrictions;

  /// J2K's "refresh covers too": details are fetched with the chapters.
  final bool refreshDetails;

  /// Android's "Update library titles to match source" off: a library series keeps its title.
  final bool keepLibraryTitles;
  final Set<String> includedCategories;
  final Set<String> excludedCategories;
  final Set<String> deviceRestrictions;

  bool get onlyOnWifi => deviceRestrictions.contains('wifi');
}

/// The progress of a run: manga checked of all to check, and the title being checked.
@immutable
class UpdateProgress {
  const UpdateProgress({required this.done, required this.total, this.current = ''});
  final int done;
  final int total;
  final String current;

  UpdateProgress copyWith({int? done, int? total, String? current}) =>
      UpdateProgress(done: done ?? this.done, total: total ?? this.total, current: current ?? this.current);

  @override
  bool operator ==(Object other) =>
      other is UpdateProgress && other.done == done && other.total == total && other.current == current;

  @override
  int get hashCode => Object.hash(done, total, current);
}

/// When each library manga was last checked for new chapters, so interrupted background runs take turns through the
/// library instead of always starting from the top (iOS `UpdateCheckTimes`). Unix seconds by manga id.
abstract interface class UpdateCheckTimes {
  Map<int, double> all();
  void record(int mangaId, {DateTime? at});
}

class MemoryUpdateCheckTimes implements UpdateCheckTimes {
  final _times = <int, double>{};

  @override
  Map<int, double> all() => Map.of(_times);

  @override
  void record(int mangaId, {DateTime? at}) => _times[mangaId] = (at ?? DateTime.now()).millisecondsSinceEpoch / 1000;
}

const _checkedAtKey = StringsKey('library_update_checked_at', SettingKind.strings, [], synced: false);

/// Kept in the settings as `id=seconds` entries.
class SettingsUpdateCheckTimes implements UpdateCheckTimes {
  SettingsUpdateCheckTimes(this._store);
  final SettingsStore? _store;
  final _memory = MemoryUpdateCheckTimes();
  bool _loaded = false;

  void _load() {
    if (_loaded) return;
    _loaded = true;
    for (final entry in _store?.get(_checkedAtKey) ?? const <String>[]) {
      final parts = entry.split('=');
      final id = int.tryParse(parts.first);
      final seconds = parts.length == 2 ? double.tryParse(parts[1]) : null;
      if (id != null && seconds != null) _memory._times[id] = seconds;
    }
  }

  @override
  Map<int, double> all() {
    _load();
    return _memory.all();
  }

  @override
  void record(int mangaId, {DateTime? at}) {
    _load();
    _memory.record(mangaId, at: at);
    _store?.set(_checkedAtKey, [for (final e in _memory._times.entries) '${e.key}=${e.value}']);
  }
}

/// What a finished run found.
class LibraryUpdateReport {
  const LibraryUpdateReport({this.updated = const [], this.failures = const [], this.checked = 0});
  final List<UpdatedSeries> updated;
  final List<String> failures;
  final int checked;
}

class LibraryUpdater {
  LibraryUpdater({
    required this.manga,
    required this.chapters,
    required this.categories,
    required this.sourceFor,
    required this.config,
    required this.checkTimes,
    required this.notifier,
    required this.lastUpdates,
    this.trackStatuses,
    this.onChaptersAdded,
    this.onFinished,
    this.errors,
    this.sourceNameFor,
    this.network = const AlwaysAllowNetworkGate(),
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  final MangaRepository manga;
  final ChapterRepository chapters;
  final CategoryRepository categories;
  final MangaSource? Function(int sourceId) sourceFor;
  final Future<LibraryUpdateConfig> Function() config;
  final UpdateCheckTimes checkTimes;
  final UpdateNotifier notifier;
  final LastUpdateStore lastUpdates;
  final NetworkGate network;

  /// The library's tracker summaries by manga id, for the tracker rule (the tracking feature provides it).
  final Map<int, TrackStatus> Function()? trackStatuses;

  /// Hook for auto-download: new unread chapters of a manga, with its category ids (iOS `AutoDownloadGate`).
  final FutureOr<void> Function(MangaRecord manga, List<ChapterRecord> unread, List<int> categoryIds)? onChaptersAdded;

  /// Called after a run with the time it finished (the settings' `lastLibraryUpdate`, Unix seconds).
  final void Function(double finishedAt)? onFinished;

  /// Where a run's failures go for the "Update errors" screen; null keeps them in [failures] only.
  final UpdateFailureSink? errors;

  /// A source's display name, for the failures of a title whose source is not installed.
  final String Function(int sourceId)? sourceNameFor;
  final DateTime Function() _clock;

  /// The progress of the run in flight; null when idle.
  final ValueNotifier<UpdateProgress?> progress = ValueNotifier(null);

  /// Why manga could not be updated in the last run ("Title: error").
  List<String> failures = const [];

  /// The same failures with their title, source and reason, as the "Update errors" screen lists them.
  List<UpdateFailure> failureDetails = const [];

  Future<LibraryUpdateReport>? _running;
  bool _cancelled = false;

  bool get isRunning => _running != null;

  /// Starts an update unless one is running (then that run is returned). [categoryId] limits it to one category.
  Future<LibraryUpdateReport> start({int? categoryId}) {
    return _running ??= run(categoryId: categoryId).whenComplete(() => _running = null);
  }

  /// Runs an update when automatic updates are due and the network allows it (a background wake-up). Null when it
  /// did not run.
  Future<LibraryUpdateReport?> runIfDue({required int intervalHours, required double last}) async {
    if (isRunning || !isUpdateDue(intervalHours: intervalHours, last: last, now: _clock())) return null;
    final settings = await config();
    if (!await network.allowsAutomaticUpdate(onlyOnWifi: settings.onlyOnWifi)) return null;
    return start();
  }

  void cancel() {
    _cancelled = true;
    progress.value = null;
  }

  /// The rules a run uses: the settings' restrictions, and with no single category the included and excluded ones.
  LibraryUpdateRules rules(LibraryUpdateConfig settings, {int? categoryId}) {
    final needsCategories =
        categoryId == null && (settings.includedCategories.isNotEmpty || settings.excludedCategories.isNotEmpty);
    final all = needsCategories ? categories.all() : const <CategoryRecord>[];
    final now = _clock();
    final predicts = settings.restrictions.contains(UpdateRestriction.outsideReleasePeriod.raw);
    return LibraryUpdateRules(
      restrictions: settings.restrictions,
      now: now,
      nextRelease: predicts ? _nextReleases(now) : const {},
      categoryId: categoryId,
      includedCategories: categoryId == null ? resolveCategories(settings.includedCategories, all) : const {},
      excludedCategories: categoryId == null ? resolveCategories(settings.excludedCategories, all) : const {},
    );
  }

  /// The day each series with a steady release rhythm is next expected to have a chapter.
  Map<int, DateTime> _nextReleases(DateTime now) {
    try {
      return {
        for (final MapEntry(:key, :value) in chapters.releaseDatesByManga().entries)
          key: ?LibraryUpdateLogic.nextExpectedRelease(value, now: now),
      };
    } on Object {
      return const {};
    }
  }

  /// What a full update would check and skip, for the preview page.
  LibraryUpdatePreview preview(LibraryUpdateConfig settings, {int? categoryId, Map<int, String> sourceNames = const {}}) =>
      LibraryUpdatePreview.build(
        manga.library(),
        rules(settings, categoryId: categoryId),
        trackStatuses: trackStatuses?.call() ?? const {},
        sourceNames: sourceNames,
      );

  /// The update itself; awaitable for background refresh.
  Future<LibraryUpdateReport> run({int? categoryId}) async {
    failures = [];
    failureDetails = const [];
    _cancelled = false;
    // A full run replaces the last run's failures; one category's run adds its own.
    if (categoryId == null) errors?.starting(const {UpdateFailureKind.manga});
    final settings = await config();
    final library = manga.library();
    final tracks = trackStatuses?.call() ?? const <int, TrackStatus>{};
    final candidates = LibraryUpdateLogic.candidates(library, rules(settings, categoryId: categoryId), trackStatuses: tracks);
    progress.value = UpdateProgress(done: 0, total: candidates.length);
    // Least recently checked first: a background run is cut short after about 30 seconds, so the next one carries
    // on with the manga this one did not reach.
    final checked = checkTimes.all();
    final bySource = <int, List<LibraryManga>>{};
    for (final item in candidates) {
      (bySource[item.manga.source] ??= []).add(item);
    }
    final results = <UpdatedSeries>[];
    await Future.wait([
      for (final MapEntry(key: sourceId, value: items) in bySource.entries)
        _updateSource(sourceId, LibraryUpdateLogic.oldestCheckedFirst(items, checked), settings).then(results.addAll),
    ]);
    final finishedAt = _clock().millisecondsSinceEpoch / 1000;
    onFinished?.call(finishedAt);
    if (categoryId == null) {
      errors?.finished(const {UpdateFailureKind.manga}, failureDetails);
    } else {
      errors?.add(failureDetails);
    }
    final wasCancelled = _cancelled;
    progress.value = null;
    lastUpdates.remember(results);
    if (!wasCancelled) await notifier.post(results);
    return LibraryUpdateReport(updated: results, failures: failures, checked: candidates.length);
  }

  void _bump(String? current) {
    final p = progress.value;
    if (p == null) return;
    progress.value = p.copyWith(current: current ?? p.current, done: current == null ? p.done + 1 : p.done);
  }

  UpdateFailure _failure(LibraryManga item, int sourceId, String sourceName, {Object? error, UpdateFailureReason? reason}) {
    if (error != null) {
      return UpdateFailure.fromError(
        kind: UpdateFailureKind.manga,
        titleId: item.id,
        title: item.manga.title,
        coverUrl: item.manga.thumbnailUrl,
        sourceId: sourceId,
        sourceName: sourceName,
        error: error,
      );
    }
    return UpdateFailure(
      kind: UpdateFailureKind.manga,
      titleId: item.id,
      title: item.manga.title,
      coverUrl: item.manga.thumbnailUrl,
      sourceId: sourceId,
      sourceName: sourceName,
      reason: reason ?? UpdateFailureReason.other,
    );
  }

  Future<List<UpdatedSeries>> _updateSource(int sourceId, List<LibraryManga> items, LibraryUpdateConfig settings) async {
    final results = <UpdatedSeries>[];
    final source = sourceFor(sourceId);
    if (source == null) {
      failures = [...failures, for (final i in items) '${i.manga.title}: extension not installed'];
      final name = sourceNameFor?.call(sourceId) ?? '';
      failureDetails = [
        ...failureDetails,
        for (final i in items) _failure(i, sourceId, name, reason: UpdateFailureReason.sourceMissing),
      ];
      for (var i = 0; i < items.length; i++) {
        _bump(null);
      }
      return results;
    }
    for (final item in items) {
      if (_cancelled) break;
      _bump(item.manga.title);
      try {
        final updated = await _refresh(item, source, settings);
        if (updated != null) results.add(updated);
      } catch (error) {
        failures = [...failures, '${item.manga.title}: ${_describe(error)}'];
        failureDetails = [...failureDetails, _failure(item, sourceId, source.name, error: error)];
      }
      checkTimes.record(item.id, at: _clock());
      _bump(null);
    }
    return results;
  }

  /// Updates one title again, throwing what went wrong: the "Update errors" screen's Retry. Its new chapters are
  /// stored (and downloaded, when that is on) but not announced.
  Future<void> refreshOne(int mangaId) async {
    final item = manga.library().where((m) => m.id == mangaId).firstOrNull;
    if (item == null) throw StateError('Title not found in the library');
    final source = sourceFor(item.manga.source);
    if (source == null) throw const UpdateSourceMissing();
    await _refresh(item, source, await config());
    checkTimes.record(item.id, at: _clock());
  }

  /// One title's update: details and chapters fetched and stored; the new chapters, or null when there are none.
  Future<UpdatedSeries?> _refresh(LibraryManga item, MangaSource source, LibraryUpdateConfig settings) async {
    var current = item;
    SourceManga? details;
    List<SourceChapter> chapterList;
    try {
      (details, chapterList) = await _fetch(current, source, settings);
    } on Object catch (error) {
      // The source can't find the series from what is stored: ask it where the series is now, once (Android 0.23.3).
      if (!SeriesRelink.isStaleLink(error)) rethrow;
      final moved = await _relink(current, source);
      if (moved == null) rethrow;
      current = moved;
      (details, chapterList) = await _fetch(current, source, settings);
    }
    item = current;
    var stored = item.manga;
    if (details != null) stored = manga.updateDetails(item.id, details, keepTitle: settings.keepLibraryTitles) ?? stored;
    if (chapterList.isEmpty) return null;
    final sync = chapters.syncChapters(chapterList, stored);
    // Hidden scanlators' chapters are neither announced nor downloaded, as J2K.
    final excluded = _excluded(stored);
    final added = [
      for (final c in sync.added)
        if (c.scanlator == null || c.scanlator!.trim().isEmpty || !excluded.contains(c.scanlator)) c,
    ];
    if (added.isEmpty) return null;
    final unread = [for (final c in added) if (!c.read) c];
    if (unread.isNotEmpty) await onChaptersAdded?.call(stored, unread, item.categoryIds);
    return UpdatedSeries.from(stored, added, referer: source.headers['Referer']);
  }

  Future<(SourceManga?, List<SourceChapter>)> _fetch(LibraryManga item, MangaSource source, LibraryUpdateConfig settings) async {
    final sourceManga = item.manga.sourceManga;
    if (source is MihonSource) {
      // One `getMangaUpdate` with the stored chapters, as native's `UpdateMangaFromRemote`.
      final update = await source.update(
        sourceManga,
        existing: storedSourceChapters(chapters.chaptersOf(item.id)),
        fetchDetails: settings.refreshDetails,
      );
      return (settings.refreshDetails ? sourceManga.merge(update.manga) : null, update.chapters);
    }
    final details = settings.refreshDetails ? sourceManga.merge(await source.details(sourceManga)) : null;
    return (details, await source.chapters(sourceManga));
  }

  /// The entry as the source lists it now: found by an exact title (and the author, when both know it), it takes the
  /// url the source gives. Null when the source doesn't list it, lists the title twice, or another entry in use has
  /// that url.
  Future<LibraryManga?> _relink(LibraryManga item, MangaSource source) async {
    final MangasPage found;
    try {
      found = await source.search(item.manga.title, 1);
    } on Object {
      return null;
    }
    final match = SeriesRelink.match(item.manga.title, found.mangas, author: item.manga.author);
    if (match == null || match.url == item.manga.url) return null;
    if (!manga.relink(item.id, match.url)) return null;
    final updated = manga.byId(item.id);
    return updated == null ? null : item.withManga(updated);
  }

  static Set<String> _excluded(MangaRecord manga) {
    final stored = manga.filteredScanlators;
    if (stored == null || stored.isEmpty) return const {};
    if (!stored.startsWith('[') || !stored.endsWith(']') || stored.length < 2) return {stored};
    return {for (final s in stored.substring(1, stored.length - 1).split('][')) if (s.isNotEmpty) s};
  }

  static String _describe(Object error) {
    final text = '$error';
    return text.startsWith('Exception: ') ? text.substring('Exception: '.length) : text;
  }

  void dispose() => progress.dispose();
}

/// The library updater of the app.
final libraryUpdaterProvider = Provider<LibraryUpdater>((ref) {
  final updater = LibraryUpdater(
    manga: ref.watch(mangaRepositoryProvider),
    chapters: ref.watch(chapterRepositoryProvider),
    categories: ref.watch(categoryRepositoryProvider),
    sourceFor: (id) => ref.read(sourceByIdProvider(id)),
    config: () async {
      final store = ref.read(settingsStoreProvider).value;
      return store == null ? const LibraryUpdateConfig() : LibraryUpdateConfig.read(store);
    },
    checkTimes: SettingsUpdateCheckTimes(ref.watch(settingsStoreProvider).value),
    onChaptersAdded: ref.watch(libraryUpdateAutoDownloadProvider),
    notifier: ref.watch(updateNotifierProvider),
    lastUpdates: ref.watch(lastUpdateStoreProvider),
    network: ref.watch(networkGateProvider),
    trackStatuses: ref.watch(libraryTrackStatusesProvider),
    errors: ref.read(updateErrorsProvider.notifier),
    sourceNameFor: (id) => downloadSourceName(ref, id),
    onFinished: (seconds) {
      ref.read(settingsStoreProvider).value?.set(SettingKeys.lastLibraryUpdate, seconds);
      ref.read(libraryUpdateFinishedProvider)?.call();
    },
  );
  ref.onDispose(updater.dispose);
  return updater;
});

/// The library's tracker summaries by manga id for the "tracker finished" rule; the tracking feature overrides it.
final libraryTrackStatusesProvider = Provider<Map<int, TrackStatus> Function()?>((ref) => null);

/// Runs after each library update (the trackers' "Refresh on library update"); the tracking feature overrides it.
final libraryUpdateFinishedProvider = Provider<void Function()?>((ref) => null);

/// Hook for auto-download of new chapters (the downloads feature overrides it): called for each series a run found
/// new unread chapters for, with its category ids.
final libraryUpdateAutoDownloadProvider = Provider<FutureOr<void> Function(MangaRecord, List<ChapterRecord>, List<int>)?>(
  (ref) => null,
);
