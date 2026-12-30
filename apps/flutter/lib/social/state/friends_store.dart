/// The Reading Arena's state for the whole app: the player, the Arena, the loaded snapshot, celebrations and read
/// uploads (iOS `FriendsStore.swift`). Networking goes through [FriendsService].
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/db/providers.dart';
import '../../data/db/repositories/stats_repository.dart' show ReadChapterEntry;
import '../../data/settings/settings_providers.dart';
import '../../features/library/library_logic.dart' show localSourceId;
import '../../features/settings/settings_providers.dart' show appInfoProvider;
import '../../sources/manga_source.dart';
import '../core/arena_loader.dart';
import '../core/arena_memory.dart';
import '../core/arena_snapshot.dart';
import '../core/friends_client.dart';
import '../core/friends_json.dart' show inParallel;
import '../core/friends_models.dart';
import '../core/league_math.dart';
import '../core/profile_data.dart';
import '../core/read_upload.dart';
import '../platform/social_platform.dart';
import 'social_providers.dart';

sealed class FriendsPhase {
  const FriendsPhase();
}

class FriendsNotConfiguredPhase extends FriendsPhase {
  const FriendsNotConfiguredPhase();
}

class FriendsLoadingPhase extends FriendsPhase {
  const FriendsLoadingPhase();
}

class FriendsNeedsRegistration extends FriendsPhase {
  const FriendsNeedsRegistration();
}

class FriendsReadyPhase extends FriendsPhase {
  const FriendsReadyPhase();
}

class FriendsFailedPhase extends FriendsPhase {
  const FriendsFailedPhase(this.message);
  final String message;
}

@immutable
class FriendsState {
  const FriendsState({
    required this.phase,
    this.profile,
    this.league,
    this.arena,
    this.snapshot,
    this.loading = false,
    this.uploading = false,
    this.errorMessage,
    this.celebrations = const [],
    this.period = LeaguePeriod.today,
  });

  final FriendsPhase phase;
  final FriendsProfile? profile;
  final FriendsLeague? league;

  /// The Arena: players, levels, tiers, rivalry, challenges and quests.
  final ArenaSnapshot? arena;

  /// The board for the selected period, built from [arena].
  final LeagueSnapshot? snapshot;
  final bool loading;
  final bool uploading;
  final String? errorMessage;

  /// Celebrations waiting to be shown, oldest first.
  final List<ArenaCelebration> celebrations;
  final LeaguePeriod period;

  /// Registered and in the Arena: the state in which uploads and boards make sense.
  bool get isPlaying => phase is FriendsReadyPhase && profile != null && league != null;

  FriendsState copyWith({
    FriendsPhase? phase,
    FriendsProfile? profile,
    bool clearProfile = false,
    FriendsLeague? league,
    bool clearLeague = false,
    ArenaSnapshot? arena,
    bool clearArena = false,
    LeagueSnapshot? snapshot,
    bool clearSnapshot = false,
    bool? loading,
    bool? uploading,
    String? errorMessage,
    bool clearError = false,
    List<ArenaCelebration>? celebrations,
    LeaguePeriod? period,
  }) =>
      FriendsState(
        phase: phase ?? this.phase,
        profile: clearProfile ? null : profile ?? this.profile,
        league: clearLeague ? null : league ?? this.league,
        arena: clearArena ? null : arena ?? this.arena,
        snapshot: clearSnapshot ? null : snapshot ?? this.snapshot,
        loading: loading ?? this.loading,
        uploading: uploading ?? this.uploading,
        errorMessage: clearError ? null : errorMessage ?? this.errorMessage,
        celebrations: celebrations ?? this.celebrations,
        period: period ?? this.period,
      );
}

final friendsStoreProvider = NotifierProvider<FriendsStore, FriendsState>(FriendsStore.new);

class FriendsStore extends Notifier<FriendsState> {
  bool _started = false;
  DateTime _lastLoad = DateTime.fromMillisecondsSinceEpoch(0);
  bool _syncing = false;

  /// The Arena screen is open, so it shows celebrations rather than the library card.
  bool arenaOnScreen = false;

  FriendsService? get service => ref.read(friendsServiceProvider);
  SocialFiles get _files => ref.read(socialFilesProvider);
  DateTime _now() => ref.read(socialClockProvider)();

  @override
  FriendsState build() {
    final configured = ref.watch(friendsServiceProvider) != null;
    final stored = ref.read(settingsStoreProvider).value?.get(SocialKeys.period);
    return FriendsState(
      phase: configured ? const FriendsLoadingPhase() : const FriendsNotConfiguredPhase(),
      period: LeaguePeriod.parse(stored) ?? LeaguePeriod.today,
    );
  }

  bool get isConfigured => service != null;

  // MARK: Player

  /// Finds out who the player is and loads the Arena. Runs once; later calls are free.
  Future<void> start() async {
    final service = this.service;
    if (_started || service == null) return;
    _started = true;
    await _reloadPlayer(service);
  }

  Future<void> _reloadPlayer(FriendsService service) async {
    try {
      final id = await service.userId();
      if (id == null) {
        state = state.copyWith(phase: const FriendsNeedsRegistration());
        return;
      }
      final profile = await service.profile(id);
      if (profile == null) {
        state = state.copyWith(phase: const FriendsNeedsRegistration());
        return;
      }
      final league = pickArena(await service.leagues());
      state = state.copyWith(phase: const FriendsReadyPhase(), profile: profile, league: league, clearLeague: league == null);
    } on Object catch (error) {
      debugPrint('Arena start failed: $error');
      state = state.copyWith(phase: FriendsFailedPhase(_message(error)));
    }
  }

  /// The Arena among the player's leagues (any league, should the id ever change).
  static FriendsLeague? pickArena(List<FriendsLeague> leagues) =>
      leagues.where((l) => l.id == Arena.leagueId).firstOrNull ?? leagues.firstOrNull;

  /// Tries again after a failed start.
  Future<void> retry() async {
    final service = this.service;
    if (service == null) return;
    _started = true;
    state = state.copyWith(phase: const FriendsLoadingPhase());
    await _reloadPlayer(service);
  }

  /// Signs in anonymously (unless already signed in) and saves the profile, which puts the player in the Arena.
  /// Uploads start from now: everyone starts at 0.
  Future<bool> register(String name, {Uint8List? avatarJpeg}) async {
    final service = this.service;
    final valid = FriendsProfile.validName(name);
    if (service == null || valid == null) return false;
    try {
      final existing = await service.userId();
      final id = existing ?? await service.signUp();
      final avatar = avatarJpeg == null ? null : await service.uploadAvatar(avatarJpeg);
      final profile = await service.saveProfile(
          FriendsProfile(id: id, displayName: valid, avatarUrl: avatar, app: FriendsProfile.appName));
      if (existing == null) await ReadUploader(_files).begin(id, _now());
      final league = pickArena(await service.leagues());
      state = state.copyWith(phase: const FriendsReadyPhase(), profile: profile, league: league, clearError: true);
      await loadArena(force: true);
      return true;
    } on Object catch (error) {
      state = state.copyWith(errorMessage: _message(error));
      return false;
    }
  }

  /// Saves a new name, title or picture. [avatarJpeg] null keeps the picture.
  Future<bool> updateProfile(String name, {String? title, Uint8List? avatarJpeg}) async {
    final service = this.service;
    final current = state.profile;
    final valid = FriendsProfile.validName(name);
    if (service == null || current == null || valid == null) return false;
    try {
      var updated = current;
      if (avatarJpeg != null) updated = updated.copyWith(avatarUrl: await service.uploadAvatar(avatarJpeg));
      updated = updated.copyWith(displayName: valid, title: title, clearTitle: title == null, app: FriendsProfile.appName);
      final saved = await service.saveProfile(updated);
      state = state.copyWith(profile: saved, clearError: true);
      await loadArena(force: true);
      return true;
    } on Object catch (error) {
      state = state.copyWith(errorMessage: _message(error));
      return false;
    }
  }

  /// Forgets this player on this device; the next open registers a new one.
  Future<void> resetPlayer() async {
    final service = this.service;
    if (service == null) return;
    final id = await service.userId();
    if (id != null) {
      final league = state.league;
      if (league != null) {
        try {
          await service.leave(league.id);
        } on Object catch (error) {
          debugPrint('Leaving the Arena failed: $error');
        }
      }
      await ReadUploader(_files).reset(id);
      await _files.delete(ledgerFile(id));
      await _files.delete(socialFile(id));
    }
    await service.signOut();
    state = FriendsState(phase: const FriendsNeedsRegistration(), period: state.period);
  }

  // MARK: Uploads

  /// Sends new reads, when registered.
  Future<void> syncReads() async {
    final service = this.service;
    final id = state.profile?.id;
    if (service == null || !state.isPlaying || id == null || _syncing) return;
    _syncing = true;
    state = state.copyWith(uploading: true);
    var uploaded = false;
    try {
      final result = await ReadUploader(_files).sync(
        entries: () => ref.read(statsRepositoryProvider).readChapterLog(since: 0),
        service: service,
        userId: id,
        localSourceName: ref.read(sourceByIdProvider(localSourceId))?.name,
        start: state.arena?.player(id)?.joinedAt,
        now: _now(),
        covers: (series) => ref.read(coverPublisherProvider).publish(_coverCandidates(series), service),
      );
      if (result != null && result.changed) uploaded = true;
    } on Object catch (error) {
      debugPrint('Read upload failed: $error');
    } finally {
      _syncing = false;
      state = state.copyWith(uploading: false);
    }
    // Library stats: right after an upload, else at most every 30 minutes.
    await ref.read(profileExtrasProvider.notifier).publish(id, force: uploaded);
  }

  /// The cover this app shows for each series and its source's headers.
  List<CoverCandidate> _coverCandidates(List<CoverSeries> series) {
    final mangas = ref.read(mangaRepositoryProvider);
    return [
      for (final item in series)
        if ((mangas.byUrl(item.mangaUrl, item.sourceId)?.thumbnailUrl ?? item.thumbnailUrl) case final String local)
          CoverCandidate(key: item.key, localUrl: local, headers: ref.read(sourceByIdProvider(item.sourceId))?.headers ?? const {}),
    ];
  }

  /// App foreground and reader close: upload, then refresh the Arena.
  Future<void> appBecameActive() async {
    await start();
    if (!state.isPlaying) return;
    if (state.arena == null) await loadArena();
    await syncReads();
    await loadArena(force: true);
  }

  /// Pull to refresh: upload, then reload everything.
  Future<void> refresh() async {
    if (state.phase is! FriendsReadyPhase) await retry();
    await syncReads();
    await loadArena(force: true);
  }

  // MARK: Loading

  static String ledgerFile(String id) => 'arena-$id.json';
  static String socialFile(String id) => 'social-$id.json';

  /// Loads the Arena. Skipped when it was loaded in the last two minutes, unless forced.
  Future<void> loadArena({bool force = false}) async {
    final service = this.service;
    final league = state.league;
    final me = state.profile?.id;
    if (service == null || league == null || me == null || state.loading) return;
    final now = _now();
    if (!force && state.arena != null && now.difference(_lastLoad) <= const Duration(minutes: 2)) return;
    state = state.copyWith(loading: true);
    try {
      final ledger = ArenaLedger.fromJson(await readJson(_files, ledgerFile(me)));
      final loader = ArenaLoader(service);
      final inputs = await loader.load(league, me, now, ledger);
      final social = ArenaSocialCache.fromJson(await readJson(_files, socialFile(me)));
      await loader.loadRecapBoards(inputs, social.recapBoards);
      final made = ArenaSnapshot.make(inputs);
      final (found, seen) = ArenaCelebrations.detect(made, ledger.seen);
      ledger.seen = seen;
      await writeJson(_files, ledgerFile(me), ledger.toJson());
      _lastLoad = now;
      state = state.copyWith(
        loading: false,
        arena: made,
        snapshot: LeagueSnapshot.fromArena(made, state.period),
        clearError: true,
        celebrations: [...state.celebrations, ...found],
      );
      await _announce(made, social, me, service);
    } on Object catch (error) {
      debugPrint('Arena load failed: $error');
      state = state.copyWith(loading: false, errorMessage: _message(error));
    }
  }

  /// Alerts after a load: friends who passed you, then reactions and comments on your reads. State is saved before
  /// anything is posted, so each event is announced once; with a switch off the state still moves on.
  Future<void> _announce(ArenaSnapshot made, ArenaSocialCache social, String me, FriendsService service) async {
    final (overtakes, overtake) = ArenaOvertake.detect(made, social.overtake);
    social.overtake = overtake;
    var messages = <String>[];
    final names = {for (final p in made.players.values) p.id: p.name};
    final alerts = social.alerts;
    final since = alerts?.cursor;
    if (alerts != null && since != null) {
      try {
        final reactions = inParallel(service.newReactions(since));
        final comments = inParallel(service.newComments(since));
        final (fresh, next) = SocialAlerts.check(await reactions, await comments, alerts, names);
        social.alerts = next;
        messages = fresh;
      } on Object catch (error) {
        debugPrint('Arena alerts failed: $error');
      }
    } else {
      // First check: start from now, announce nothing.
      social.alerts = SocialAlertState(cursor: AlertStamp.make(_now()));
    }
    await writeJson(_files, socialFile(me), social.toJson());
    final store = ref.read(settingsStoreProvider).value;
    final notifier = ref.read(arenaNotifierProvider);
    if ((store?.get(SocialKeys.alertsOvertake) ?? true) && overtakes.isNotEmpty) {
      await notifier.post(ArenaOvertake.capped([for (final o in overtakes) o.message]), kind: 'overtake');
    }
    if ((store?.get(SocialKeys.alertsSocial) ?? true) && messages.isNotEmpty) {
      await notifier.post(messages, kind: 'social');
    }
  }

  /// Background refresh: upload, reload the Arena (which checks the alerts).
  Future<void> backgroundRefresh() async {
    await start();
    if (!state.isPlaying) return;
    await syncReads();
    await loadArena(force: true);
  }

  /// Hours between background refreshes the Arena asks for: 1 while an alert switch is on, else null.
  int? backgroundRefreshHours() {
    if (!isConfigured) return null;
    final store = ref.read(settingsStoreProvider).value;
    final on = (store?.get(SocialKeys.alertsOvertake) ?? true) || (store?.get(SocialKeys.alertsSocial) ?? true);
    return on ? 1 : null;
  }

  void setPeriod(LeaguePeriod period) {
    final arena = state.arena;
    state = state.copyWith(period: period, snapshot: arena == null ? null : LeagueSnapshot.fromArena(arena, period));
    unawaited(ref.read(settingsStoreProvider).value?.set(SocialKeys.period, period.raw));
  }

  /// Done showing a celebration (auto, tap, swipe or leaving the screen); it never comes back.
  void dismissCelebration(ArenaCelebration celebration) {
    state = state.copyWith(celebrations: [for (final c in state.celebrations) if (c.id != celebration.id) c]);
  }

  void clearError() => state = state.copyWith(clearError: true);

  static String _message(Object error) => error is FriendsError ? error.message : '$error';
}

// MARK: Read uploads

/// Sends finished chapters to the Arena and keeps the server matching this device (iOS `ReadUploader`).
class ReadUploader {
  ReadUploader(this.files);

  final SocialFiles files;

  static String file(String userId) => 'upload-$userId.json';

  Future<ReadUploadState> state(String userId) async => ReadUploadState.fromJson(await readJson(files, file(userId)));

  Future<void> _save(ReadUploadState state, String userId) => writeJson(files, file(userId), state.toJson());

  /// Uploads from [start] on (a fresh player).
  Future<void> begin(String userId, DateTime start) => _save(ReadUploadBuilder.started(const ReadUploadState(), start), userId);

  /// Forgets what was sent (resetting the player).
  Future<void> reset(String userId) => files.delete(file(userId));

  Future<ReadSyncResult?> sync({
    required List<ReadChapterEntry> Function() entries,
    required FriendsService service,
    required String userId,
    String? localSourceName,
    DateTime? start,
    required DateTime now,
    Future<Map<String, String>> Function(List<CoverSeries>)? covers,
  }) async {
    final current = ReadUploadBuilder.started(await state(userId), start ?? now);
    // The whole history: reconciling needs it, and the plan only takes what's past the cursor.
    final all = entries();
    final plan = ReadUploadBuilder.plan(all, current, fallbackSourceName: localSourceName);
    var rows = plan.rows;
    final diff = ReadReconcile.diff(all, await service.ownReads(), start == null ? null : ReadUploadBuilder.millis(start));
    final planned = {for (final r in rows) r.clientId};
    rows = [
      ...rows,
      for (final entry in diff.missing)
        if (ReadUploadBuilder.row(entry, fallbackSourceName: localSourceName) case final ReadRow row)
          if (!planned.contains(row.clientId)) row,
    ];
    if (covers != null && rows.isNotEmpty) {
      rows = ReadUploadBuilder.withCovers(rows, await covers(ReadUploadBuilder.coverSeries(all, rows)));
    }
    for (final batch in ReadUploadBuilder.batches(rows)) {
      await service.uploadReads(batch);
    }
    if (diff.stale.isNotEmpty) await service.deleteReads(diff.stale);
    await _save(plan.state, userId);
    return ReadSyncResult(sent: rows.length, deleted: diff.stale.length);
  }
}

// MARK: Covers

/// Publishes the series' covers as small JPEGs so friends see the same cover (iOS `CoverPublisher`).
class CoverPublisher {
  CoverPublisher({required this.files, required this.loader, required this.codec});

  final SocialFiles files;
  final SocialImageLoader loader;
  final SocialImageCodec codec;
  static const file = 'covers.json';
  static const maxUploadsPerRun = 30;
  CoverUploadState? _state;

  Future<CoverUploadState> uploaded() async => _state ??= CoverUploadState.fromJson(await readJson(files, file));

  /// The public URL per key: uploaded now when needed (at most 30 per run), else from earlier runs. Keys missing
  /// from the result keep their original URL.
  Future<Map<String, String>> publish(List<CoverCandidate> candidates, FriendsService service) async {
    final current = await uploaded();
    final result = <String, String>{};
    var uploads = 0;
    final seen = <String>{};
    for (final candidate in candidates) {
      if (!seen.add(candidate.key) || !FriendsCoverPath.isValidKey(candidate.key)) continue;
      if (!current.needsUpload(candidate.key, candidate.localUrl)) {
        final url = current.url(candidate.key);
        if (url != null) result[candidate.key] = url;
        continue;
      }
      if (uploads >= maxUploadsPerRun || !codec.isAvailable) continue;
      uploads++;
      try {
        final image = await loader.load(candidate.localUrl, headers: candidate.headers);
        if (image == null) continue;
        final jpeg = await codec.jpeg(image, maxWidth: FriendsCoverPath.maxWidth, quality: FriendsCoverPath.quality);
        if (jpeg == null) continue;
        final url = await service.uploadCover(candidate.key, jpeg);
        current.entries[candidate.key] = (fingerprint: candidate.localUrl, url: url);
        result[candidate.key] = url;
      } on Object {
        continue;
      }
    }
    if (uploads > 0) await writeJson(files, file, current.toJson());
    return result;
  }
}

final coverPublisherProvider = Provider<CoverPublisher>((ref) => CoverPublisher(
      files: ref.watch(socialFilesProvider),
      loader: ref.watch(socialImageLoaderProvider),
      codec: ref.watch(socialImageCodecProvider),
    ));

// MARK: Profile extras

/// A player's activity pages.
@immutable
class PlayerFeed {
  const PlayerFeed({this.rows = const [], this.loading = false, this.exhausted = false, this.failed = false});
  final List<FeedRow> rows;
  final bool loading;
  final bool exhausted;
  final bool failed;

  PlayerFeed copyWith({List<FeedRow>? rows, bool? loading, bool? exhausted, bool? failed}) => PlayerFeed(
        rows: rows ?? this.rows,
        loading: loading ?? this.loading,
        exhausted: exhausted ?? this.exhausted,
        failed: failed ?? this.failed,
      );
}

@immutable
class ProfileExtrasState {
  const ProfileExtrasState({this.stats = const {}, this.feeds = const {}});
  final Map<String, ProfileStatsRow> stats;
  final Map<String, PlayerFeed> feeds;
}

final profileExtrasProvider = NotifierProvider<ProfileExtras, ProfileExtrasState>(ProfileExtras.new);

/// Library stats on profiles and each player's full activity (iOS `ArenaProfileExtras`).
class ProfileExtras extends Notifier<ProfileExtrasState> {
  static const throttle = Duration(minutes: 30);
  static const pageSize = 100;
  bool _publishing = false;

  @override
  ProfileExtrasState build() => const ProfileExtrasState();

  /// Whether a publish is due: forced, or 30 minutes since the last one.
  static bool due(DateTime? last, DateTime now, {required bool force}) {
    if (force || last == null) return true;
    return now.difference(last) >= throttle || now.isBefore(last);
  }

  /// Computes and upserts my library stats when due.
  Future<void> publish(String me, {required bool force}) async {
    final service = ref.read(friendsServiceProvider);
    final store = ref.read(settingsStoreProvider).value;
    if (service == null || _publishing) return;
    final now = ref.read(socialClockProvider)();
    final lastMillis = store?.get(SocialKeys.statsPublishedAt) ?? 0;
    if (!due(lastMillis == 0 ? null : DateTime.fromMillisecondsSinceEpoch(lastMillis), now, force: force)) return;
    _publishing = true;
    try {
      final payload = collect();
      await service.saveStats(payload);
      await store?.set(SocialKeys.statsPublishedAt, now.millisecondsSinceEpoch);
      state = ProfileExtrasState(
          stats: {...state.stats, me: ProfileStatsRow(userId: me, stats: payload, updatedAt: now)}, feeds: state.feeds);
    } on Object catch (error) {
      debugPrint('Stats upload failed: $error');
    } finally {
      _publishing = false;
    }
  }

  /// The numbers of the Statistics screen, in the shared shape.
  LibraryStatsPayload collect() {
    final mangas = ref.read(mangaRepositoryProvider);
    final stats = ref.read(statsRepositoryProvider);
    final library = mangas.library();
    final totals = stats.libraryStats();
    final readMillis = stats.readingLog().fold<int>(0, (sum, e) => sum + e.timeRead);
    final genres = <String, int>{};
    final sources = <String, int>{};
    for (final item in library) {
      for (final genre in ReadUploadBuilder.genres(item.manga.genre, limit: null).toSet()) {
        genres[genre] = (genres[genre] ?? 0) + 1;
      }
      final name = mangas.sourceName(item.manga.source) ?? 'Source ${item.manga.source}';
      sources[name] = (sources[name] ?? 0) + 1;
    }
    final mean = totals.meanScore;
    return LibraryStatsPayload(
      libraryCount: library.length,
      // As Mihon's Statistics: finished publishing (status 2) with nothing left unread.
      completedCount: library.where((m) => m.manga.status == 2 && m.unread == 0).length,
      startedCount: library.where((m) => m.read > 0).length,
      localCount: library.where((m) => m.manga.source == localSourceId).length,
      chaptersTotal: library.fold(0, (s, m) => s + m.totalChapters),
      chaptersRead: library.fold(0, (s, m) => s + m.read),
      chaptersDownloaded: 0,
      readSeconds: (readMillis < 0 ? 0 : readMillis) ~/ 1000,
      trackedCount: totals.trackedManga,
      meanScore: mean == null ? null : mean.roundToDouble() / 10,
      trackersUsed: totals.trackerCounts.length,
      topGenres: LibraryStatsPayload.top(genres),
      topSources: LibraryStatsPayload.top(sources),
      app: FriendsProfile.appName,
      appVersion: ref.read(appInfoProvider).version,
      timezone: deviceZoneIdentifier(),
    );
  }

  /// The device's IANA zone (`Europe/Berlin`), which other clients pass to `TimeZone(identifier:)` /
  /// `ZoneId.of`. Dart only knows the abbreviation (`CET`, `IST`), which is ambiguous, so it publishes '' (the
  /// readers fall back to the Arena's zone) unless the name already is an IANA identifier. Replace it with a native
  /// lookup (package `flutter_timezone`) to publish the real zone.
  static String Function() deviceZoneIdentifier = () {
    final name = DateTime.now().timeZoneName;
    return name.contains('/') ? name : '';
  };

  /// Loads a player's published stats.
  Future<void> loadStats(String user) async {
    final service = ref.read(friendsServiceProvider);
    if (service == null) return;
    try {
      final row = (await service.stats([user])).firstOrNull;
      if (row != null) state = ProfileExtrasState(stats: {...state.stats, user: row}, feeds: state.feeds);
    } on Object catch (error) {
      debugPrint('Stats load failed: $error');
    }
  }

  /// Loads the newest page ([reset]) or the next older one.
  Future<void> loadFeed(String user, {required bool reset}) async {
    final service = ref.read(friendsServiceProvider);
    if (service == null) return;
    var feed = state.feeds[user] ?? const PlayerFeed();
    if (feed.loading || (!reset && feed.exhausted)) return;
    final before = reset ? null : feed.rows.lastOrNull?.readAt;
    _setFeed(user, feed = feed.copyWith(loading: true));
    try {
      final page = await service.playerFeed(user, before: before, limit: pageSize);
      feed = feed.copyWith(rows: merge(reset ? const [] : feed.rows, page), exhausted: page.length < pageSize, failed: false);
    } on Object catch (error) {
      debugPrint('Feed load failed: $error');
      feed = feed.copyWith(failed: true);
    }
    _setFeed(user, feed.copyWith(loading: false));
  }

  void _setFeed(String user, PlayerFeed feed) =>
      state = ProfileExtrasState(stats: state.stats, feeds: {...state.feeds, user: feed});

  /// Older rows appended, duplicates (same time, series and chapter) dropped, newest first.
  static List<FeedRow> merge(List<FeedRow> rows, List<FeedRow> page) {
    String identity(FeedRow r) =>
        '${r.readAt.millisecondsSinceEpoch}|${r.seriesTitle}|${r.chapterName ?? ''}|${r.chapterNumber ?? -1}';
    final seen = rows.map(identity).toSet();
    return [...rows, ...page.where((r) => seen.add(identity(r)))]..sort((a, b) => b.readAt.compareTo(a.readAt));
  }
}

