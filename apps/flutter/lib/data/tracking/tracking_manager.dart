/// Logs in to trackers and keeps manga and novel entries in sync with them. Ported from iOS `TrackingManager` (and
/// its +Manga, +Refresh, +PasswordTrackers, +MyAnimeList parts) and `NovelTrackingManager`.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app/services/external_link_center.dart';
import '../../app/services/external_links.dart';
import '../db/providers.dart';
import '../db/records.dart';
import '../settings/settings_providers.dart';
import '../../features/habits/personal_store.dart' show personalProvider;
import 'clients/anilist.dart';
import 'clients/bangumi.dart';
import 'clients/hardcover.dart';
import 'clients/novel_site_clients.dart';
import 'clients/hikka.dart';
import 'clients/kitsu.dart';
import 'clients/comick.dart';
import 'clients/mangabaka.dart';
import 'clients/mangaupdates.dart';
import 'clients/myanimelist.dart';
import 'clients/server_trackers.dart';
import 'clients/shikimori.dart';
import 'personal_score_sync.dart';
import 'pending_track_updates.dart';
import 'track_retry_schedule.dart' show scheduleTrackRetry;
import 'track_storage.dart';
import 'tracker_client.dart';
import 'tracker_config.dart';
import 'tracker_credentials.dart';
import 'tracker_http.dart';
import 'tracker_id.dart';
import 'tracker_models.dart';
import 'tracker_refresh.dart';
import 'tracking_options.dart';
import '../../l10n/l10n.dart';

/// Opens the tracker's sign-in page. The default hands it to the system browser; the redirect comes back as a
/// `mihon://<tracker>-auth` link (app_links) and [TrackingManager.handleCallback] finishes the login.
abstract interface class TrackerBrowser {
  Future<bool> open(Uri url);
}

class SystemTrackerBrowser implements TrackerBrowser {
  const SystemTrackerBrowser();

  @override
  Future<bool> open(Uri url) async {
    try {
      return await launchUrl(url, mode: LaunchMode.externalApplication);
    } on Object {
      return false;
    }
  }
}

final trackerBrowserProvider = Provider<TrackerBrowser>((ref) => const SystemTrackerBrowser());

/// An in-app sign-in sheet that returns the redirect itself (iOS `ASWebAuthenticationSession`, as the native app's
/// `logIn(_:with:)`), or null when the user closed it. Null where logins go through [TrackerBrowser] and a deep link.
typedef TrackerWebAuth = Future<Uri?> Function(Uri url, String callbackScheme);

final trackerWebAuthProvider = Provider<TrackerWebAuth?>((ref) => null);

@immutable
class TrackingState {
  const TrackingState({
    this.ready = false,
    this.loggedIn = const {},
    this.expired = const {},
    this.accounts = const {},
    this.revision = 0,
    this.loggingIn,
    this.error,
  });

  /// Whether the saved logins are read.
  final bool ready;
  final Set<TrackerId> loggedIn;

  /// Trackers whose saved login was rejected; they are logged out and Settings asks to log in again.
  final Set<TrackerId> expired;

  /// The account name per logged-in tracker, for Settings.
  final Map<TrackerId, String?> accounts;

  /// Goes up when entries change from a refresh or read sync, for views showing tracker state.
  final int revision;

  /// The browser login in progress.
  final TrackerId? loggingIn;

  /// The last login problem, for Settings.
  final String? error;

  bool isLoggedIn(TrackerId tracker) => loggedIn.contains(tracker);

  bool get anyMangaTracker => TrackerId.mangaTrackers.any(loggedIn.contains);

  TrackingState copyWith({
    bool? ready,
    Set<TrackerId>? loggedIn,
    Set<TrackerId>? expired,
    Map<TrackerId, String?>? accounts,
    int? revision,
    TrackerId? Function()? loggingIn,
    String? Function()? error,
  }) =>
      TrackingState(
        ready: ready ?? this.ready,
        loggedIn: loggedIn ?? this.loggedIn,
        expired: expired ?? this.expired,
        accounts: accounts ?? this.accounts,
        revision: revision ?? this.revision,
        loggingIn: loggingIn == null ? this.loggingIn : loggingIn(),
        error: error == null ? this.error : error(),
      );
}

/// A question to the user: send [chapter] to the trackers of [mangaId]? (Android's "Update trackers to chapter N?"
/// snackbar, for "Update progress when marked as read" on Ask.) Answered by a host that has a screen.
class MarkedReadAsk {
  const MarkedReadAsk(this.mangaId, this.chapter);
  final int mangaId;
  final double chapter;
}

class MarkedReadAskNotifier extends Notifier<MarkedReadAsk?> {
  @override
  MarkedReadAsk? build() => null;

  void ask(MarkedReadAsk question) => state = question;
  void clear() => state = null;
}

final markedReadAskProvider = NotifierProvider<MarkedReadAskNotifier, MarkedReadAsk?>(MarkedReadAskNotifier.new);

/// Schedules the retry of queued tracker progress (Android's WorkManager job); tests replace it.
final trackRetrySchedulerProvider = Provider<Future<void> Function()>((ref) => scheduleTrackRetry);

class TrackingManager extends Notifier<TrackingState> {
  late final Map<TrackerId, TrackerClient> _clients;
  final _limiter = TrackerRequestLimiter();
  final Map<int, DateTime> _lastRefreshed = {};
  final Map<int, (Timer, double)> _pendingMarkedRead = {};
  Future<void> _sessionsLoaded = Future.value();

  /// How long a manga's refresh counts as fresh, so the page and then the sheet do not both ask.
  static const refreshInterval = Duration(seconds: 60);

  @override
  TrackingState build() {
    final deps = TrackerDeps(
      http: ref.watch(trackerHttpProvider),
      store: ref.watch(credentialStoreProvider),
      config: ref.watch(trackerConfigProvider),
      onExpired: _expire,
    );
    final sites = ref.watch(novelSiteDepsProvider);
    _clients = {
      TrackerId.aniList: AniListClient(deps),
      TrackerId.myAnimeList: MyAnimeListClient(deps),
      TrackerId.kitsu: KitsuClient(deps),
      TrackerId.mangaUpdates: MangaUpdatesClient(deps),
      TrackerId.shikimori: ShikimoriClient(deps),
      TrackerId.bangumi: BangumiClient(deps),
      TrackerId.komga: KomgaClient(deps),
      TrackerId.kavita: KavitaClient(deps),
      TrackerId.suwayomi: SuwayomiClient(deps),
      TrackerId.hikka: HikkaClient(deps),
      TrackerId.mangaBaka: MangaBakaClient(deps),
      TrackerId.comick: ComickClient(deps),
      TrackerId.hardcover: HardcoverClient(deps),
      TrackerId.novelUpdates: NovelUpdatesClient(deps, sites),
      TrackerId.novelList: NovelListClient(deps, sites),
    };
    ref.onDispose(() {
      for (final pending in _pendingMarkedRead.values) {
        pending.$1.cancel();
      }
      _pendingMarkedRead.clear();
    });
    _sessionsLoaded = _loadSessions();
    unawaited(_sessionsLoaded);
    return const TrackingState();
  }

  // MARK: Access

  /// The client of [tracker]; throws for Movies & TV trackers, which the media tracking package owns.
  TrackerClient client(TrackerId tracker) =>
      _clients[tracker] ?? (throw TrackerException.api('${tracker.title} is not handled here.', tracker: tracker));

  bool isLoggedIn(TrackerId tracker) => state.loggedIn.contains(tracker);

  TrackStorage storage(TrackKind kind) => switch (kind) {
        TrackKind.manga => MangaTrackStorage(ref.read(trackRepositoryProvider)),
        TrackKind.novel => NovelTrackStorage(ref.read(novelRepositoryProvider)),
      };

  void _bump() => state = state.copyWith(revision: state.revision + 1);

  Future<void> _loadSessions() async {
    for (final c in _clients.values) {
      await c.load();
    }
    final stored = ref.read(settingsStoreProvider).value?.get(TrackingKeys.expiredLogins) ?? const <String>[];
    state = state.copyWith(
      ready: true,
      expired: {for (final s in stored) ?TrackerId.fromId(int.tryParse(s) ?? -1)},
    );
    _syncLogins();
  }

  void _syncLogins() {
    final loggedIn = {for (final e in _clients.entries) if (e.value.isLoggedIn) e.key};
    state = state.copyWith(
      loggedIn: loggedIn,
      accounts: {for (final t in loggedIn) t: _clients[t]!.accountName},
    );
  }

  // MARK: Expired logins

  void _expire(TrackerId tracker) {
    // The client calls this while throwing; logging out is async but its in-memory part is immediate enough.
    unawaited(_expireAsync(tracker));
  }

  Future<void> _expireAsync(TrackerId tracker) async {
    await _clients[tracker]?.logOut();
    final expired = {...state.expired, tracker};
    await _saveExpired(expired);
    state = state.copyWith(expired: expired);
    _syncLogins();
  }

  /// A tracker this manager has no client for (Trakt, Simkl: the media tracking's own) rejected its saved login: remember
  /// to ask for a new one (iOS `expireLogin`, which `tv.onLoginExpired` calls).
  void expireLogin(TrackerId tracker) => _expire(tracker);

  Future<void> _saveExpired(Set<TrackerId> expired) async {
    final store = ref.read(settingsStoreProvider).value;
    await store?.set(TrackingKeys.expiredLogins, [for (final t in expired) '${t.id}']..sort());
  }

  /// Clears the expired mark after the user logs in or out themselves.
  Future<void> clearExpiredLogin(TrackerId tracker) async {
    if (!state.expired.contains(tracker)) return;
    final expired = {...state.expired}..remove(tracker);
    await _saveExpired(expired);
    state = state.copyWith(expired: expired);
  }

  // MARK: Login

  /// Logs in from the in-app form (Kitsu, MangaUpdates, Hardcover, the servers). Throws a [TrackerException].
  Future<void> logInWithFields(TrackerId tracker, Map<String, String> values) async {
    await client(tracker).logInWithFields(values);
    await clearExpiredLogin(tracker);
    state = state.copyWith(error: () => null);
    _syncLogins();
  }

  /// Opens the tracker's sign-in page: in the in-app sheet when there is one ([trackerWebAuthProvider]), which hands
  /// back the redirect; otherwise in the browser, and [handleCallback] finishes it when the redirect comes back.
  Future<void> startBrowserLogin(TrackerId tracker) async {
    final c = client(tracker);
    final problem = c.loginProblem;
    if (problem != null) {
      state = state.copyWith(error: () => problem);
      return;
    }
    state = state.copyWith(loggingIn: () => tracker, error: () => null);
    final sheet = ref.read(trackerWebAuthProvider);
    if (sheet != null) {
      final config = ref.read(trackerConfigProvider);
      Uri? callback;
      try {
        callback = await sheet(c.authorizeUri(), config.callbackScheme(tracker));
      } on Object catch (e) {
        state = state.copyWith(loggingIn: () => null, error: () => '$e');
        return;
      }
      if (callback == null) {
        // MAL never comes back when the client's redirect URL isn't this app's; closing the sheet is all the user
        // sees (iOS `TrackingSettingsView.logIn`).
        state = state.copyWith(
          loggingIn: () => null,
          error: () => tracker == TrackerId.myAnimeList && config.malRedirectScheme != null
              ? currentL10n().coreMalNoReturn(TrackerConfig.iosMalRedirectUri)
              : null,
        );
        return;
      }
      await _finishOAuth(tracker, callback);
      return;
    }
    final opened = await ref.read(trackerBrowserProvider).open(c.authorizeUri());
    if (!opened) {
      state = state.copyWith(loggingIn: () => null, error: () => currentL10n().coreTrackerBrowserFailed(tracker.title));
    }
  }

  /// Whether logins happen in the in-app sheet (no "finish in your browser" state).
  bool get signsInInApp => ref.read(trackerWebAuthProvider) != null;

  /// Gives up on a browser login that never came back.
  void cancelBrowserLogin() => state = state.copyWith(loggingIn: () => null);

  /// The redirect of a browser login (`mihon://anilist-auth#access_token=...`).
  Future<void> handleCallback(String service, Uri uri) async {
    TrackerId? tracker;
    for (final t in TrackerId.values) {
      if (t.callbackHost == service && _clients.containsKey(t)) tracker = t;
    }
    if (tracker == null) return;
    await _finishOAuth(tracker, uri);
  }

  Future<void> _finishOAuth(TrackerId tracker, Uri uri) async {
    try {
      await client(tracker).completeOAuth(uri);
      await clearExpiredLogin(tracker);
      state = state.copyWith(loggingIn: () => null, error: () => null);
    } on TrackerException catch (e) {
      state = state.copyWith(loggingIn: () => null, error: () => e.message);
    } on Object catch (e) {
      state = state.copyWith(loggingIn: () => null, error: () => '$e');
    }
    _syncLogins();
  }

  /// A novel site's login page finished with a session (iOS `clearExpiredLogin` after `NovelSiteLoginSheet`).
  Future<void> finishNovelSiteLogin(TrackerId tracker) async {
    await clearExpiredLogin(tracker);
    state = state.copyWith(error: () => null);
    _syncLogins();
  }

  Future<void> logOut(TrackerId tracker) async {
    await _clients[tracker]?.logOut();
    await clearExpiredLogin(tracker);
    _syncLogins();
  }

  // MARK: Scores

  List<String> scoreChoices(TrackerId tracker) => client(tracker).scoreChoices;
  int scoreIndex(double score, TrackerId tracker) => client(tracker).scoreIndex(score);
  double scoreForIndex(int index, TrackerId tracker) => client(tracker).scoreForIndex(index);

  // MARK: Entries

  Future<List<TrackerMedia>> search(String query, TrackerId tracker, {bool novel = false}) =>
      client(tracker).search(query, novel: novel);

  /// Links a title to a tracker entry: reuses the user's list entry if there is one, otherwise adds it as Reading
  /// (J2K's `bind`). Saved locally.
  Future<TrackRecord> bind(TrackerMedia media, int ownerId, {TrackKind kind = TrackKind.manga}) async {
    final track = await client(media.tracker).bind(media, ownerId);
    final saved = storage(kind).save(track.copyWith(mangaId: ownerId));
    _bump();
    return saved;
  }

  /// Links a title from its own source url to a server tracker (Komga, Kavita, Suwayomi); null when it is not one of
  /// that server's titles.
  Future<TrackRecord?> bindEnhanced(TrackerId tracker, String sourceUrl, int ownerId) async {
    final c = client(tracker);
    if (!c.acceptsUrl(sourceUrl)) return null;
    final found = await c.match(sourceUrl, ownerId);
    if (found == null) return null;
    final saved = storage(TrackKind.manga).save(found);
    _bump();
    return saved;
  }

  /// Saves a changed entry locally and on the tracker. A failed send keeps the local change, as on Android, so the
  /// next read or edit sends the current state again.
  Future<TrackRecord> update(TrackRecord track, {TrackKind kind = TrackKind.manga}) async {
    final tracker = TrackerId.fromId(track.syncId);
    if (tracker == null) return storage(kind).save(track);
    final store = storage(kind);
    store.save(track);
    final sent = await client(tracker).update(track);
    final saved = store.save(sent);
    _bump();
    return saved;
  }

  /// Unlinks the title, optionally removing the entry from the tracker too.
  Future<void> remove(TrackRecord track, {required bool fromTracker, TrackKind kind = TrackKind.manga}) async {
    final tracker = TrackerId.fromId(track.syncId);
    if (fromTracker && tracker != null) await client(tracker).remove(track);
    storage(kind).delete(track.mangaId, track.syncId);
    _bump();
  }

  /// The tracker's copy of an entry, or null when it is no longer on the user's list.
  Future<TrackRecord?> remoteEntry(TrackRecord track) {
    final tracker = TrackerId.fromId(track.syncId);
    return tracker == null ? Future.value() : client(tracker).remoteEntry(track);
  }

  // MARK: Progress

  /// After a chapter is finished in the reader, unless "Update progress after reading" is off (J2K's
  /// `updateTrackChapterAfterReading`). Returns what was sent to each tracker, empty when nothing was, so the reader
  /// can say whether it synced.
  Future<List<TrackSyncResult>> chapterRead(int mangaId, double chapterNumber, {TrackKind kind = TrackKind.manga}) async {
    final store = ref.read(settingsStoreProvider).value;
    if (!(store?.get(TrackingKeys.autoUpdateTrack) ?? true)) return const [];
    return pushProgress(mangaId, chapterNumber, kind: kind);
  }

  /// Raises progress (never lowers it), marks Reading, and Completed when the last chapter is read, on every
  /// logged-in tracker. Mirrors J2K's `updateTrackChapterRead`.
  Future<List<TrackSyncResult>> pushProgress(int ownerId, double chapterNumber, {TrackKind kind = TrackKind.manga}) async {
    if (chapterNumber <= 0 || !state.anyOrBookTracker) return const [];
    final results = <TrackSyncResult>[];
    for (final track in storage(kind).tracksOf(ownerId)) {
      final tracker = TrackerId.fromId(track.syncId);
      if (tracker == null || !isLoggedIn(tracker)) continue;
      final updated = TrackRules.progressed(track, chapterNumber);
      if (updated == null) continue;
      try {
        await update(updated, kind: kind);
        results.add(TrackSyncResult(tracker: tracker, chapter: updated.lastChapterRead));
      } on Object catch (error) {
        // Android's `TrackChapter`: a failed send is queued and tried again later (a rejected login waits until the
        // user logs in again).
        unawaited(_queueRetry(kind, ownerId, track.syncId, chapterNumber));
        results.add(TrackSyncResult(
          tracker: tracker,
          chapter: updated.lastChapterRead,
          error: error is TrackerException ? error.message : '$error',
        ));
      }
    }
    return results;
  }

  PendingTrackUpdates? get _pending {
    final store = ref.read(settingsStoreProvider).value;
    return store == null ? null : PendingTrackUpdates(store);
  }

  Future<void> _queueRetry(TrackKind kind, int ownerId, int syncId, double chapter) async {
    final pending = _pending;
    if (pending == null) return;
    await pending.add(kind, ownerId, syncId, chapter);
    await ref.read(trackRetrySchedulerProvider)();
  }

  /// Sends the progress that could not be sent before (`DelayedTrackingUpdateWorker`): at launch, on resume, with the
  /// background jobs and from the Android retry job. Returns true when nothing is left to try (the queue is empty or
  /// has given up after four failed runs), false when another run is wanted.
  Future<bool> retryPendingUpdates() async {
    final pending = _pending;
    if (pending == null || pending.isEmpty) return true;
    if (pending.exhausted) return true;
    await _sessionsLoaded.catchError((Object _) {});
    final run = await pending.run(
      storage: storage,
      isLoggedIn: isLoggedIn,
      remote: remoteEntry,
      send: (kind, track) async {
        await update(track, kind: kind);
      },
    );
    if (run.sent > 0) _bump();
    return pending.isEmpty || pending.exhausted;
  }

  /// J2K's `updateTrackChapterMarkedAsRead`: after chapters are marked read outside the reader, sends the highest
  /// one to the manga's trackers, after a short wait so several taps in a row become one update. A later, lower mark
  /// does not replace a pending higher one. With "Update progress when marked as read" on Ask, the highest chapter
  /// is offered to [markedReadAskProvider] instead (only when a tracker is behind it); Never does nothing.
  void chaptersMarkedRead(List<ChapterRecord> chapters, {Duration delay = const Duration(seconds: 3)}) {
    final store = ref.read(settingsStoreProvider).value;
    final mode = store == null ? MarkedReadUpdate.never : MarkedReadUpdate.of(store);
    if (mode == MarkedReadUpdate.never || !state.anyMangaTracker) return;
    TrackRules.highestMarkedRead(chapters).forEach((mangaId, chapter) {
      final pending = _pendingMarkedRead[mangaId];
      if (pending != null && pending.$2 >= chapter) return;
      pending?.$1.cancel();
      final timer = Timer(delay, () async {
        _pendingMarkedRead.remove(mangaId);
        if (mode == MarkedReadUpdate.ask) {
          if (_trackerBehind(mangaId, chapter)) {
            ref.read(markedReadAskProvider.notifier).ask(MarkedReadAsk(mangaId, chapter));
          }
          return;
        }
        await pushProgress(mangaId, chapter);
      });
      _pendingMarkedRead[mangaId] = (timer, chapter);
    });
  }

  /// Whether a logged-in tracker of the manga would move on to [chapter] (Android's `maxChapterNumber >
  /// track.lastChapterRead`).
  bool _trackerBehind(int mangaId, double chapter) {
    for (final track in storage(TrackKind.manga).tracksOf(mangaId)) {
      final tracker = TrackerId.fromId(track.syncId);
      if (tracker == null || !isLoggedIn(tracker)) continue;
      if (TrackRules.progressed(track, chapter) != null) return true;
    }
    return false;
  }

  // MARK: Refresh

  TrackRefresher makeRefresher() => TrackRefresher(
        limiter: _limiter,
        isAvailable: isLoggedIn,
        fetch: remoteEntry,
        push: (track) async {
          final tracker = TrackerId.fromId(track.syncId);
          if (tracker != null) await client(tracker).update(track);
        },
        save: (track) async => storage(TrackKind.manga).save(track),
      );

  /// Pulls the manga's entries from the trackers it is linked to, unless that happened in the last minute ([force]
  /// skips that check). Failures keep the local copy.
  Future<RefreshReport?> refresh(int mangaId, {bool force = false}) async {
    final last = _lastRefreshed[mangaId];
    if (!force && last != null && DateTime.now().difference(last) < refreshInterval) return null;
    final linked = [
      for (final t in storage(TrackKind.manga).tracksOf(mangaId))
        if (TrackerId.fromId(t.syncId) case final tracker? when isLoggedIn(tracker)) t,
    ];
    if (linked.isEmpty) return null;
    _lastRefreshed[mangaId] = DateTime.now();
    final report = await makeRefresher().refresh(linked);
    final scores = await _syncPersonalScores(report.tracks);
    if (report.changed > 0 || scores) _bump();
    return report;
  }

  /// The library update's part: refreshes every linked entry of these manga, then marks chapters read where the
  /// option is Always (Ask waits for the manga page). Returns how many chapters were marked.
  Future<int> refreshLibrary(List<int> mangaIds) async {
    if (!state.anyMangaTracker) return 0;
    final tracks = <TrackRecord>[];
    for (final id in mangaIds) {
      tracks.addAll(storage(TrackKind.manga).tracksOf(id));
    }
    final linked = [for (final t in tracks) if (TrackerId.fromId(t.syncId) case final tracker? when isLoggedIn(tracker)) t];
    if (linked.isEmpty) return 0;
    final report = await makeRefresher().refresh(linked);
    final scores = await _syncPersonalScores(report.tracks);
    final now = DateTime.now();
    var marked = 0;
    final byManga = <int, List<TrackRecord>>{};
    for (final t in report.tracks) {
      (byManga[t.mangaId] ??= []).add(t);
    }
    for (final entry in byManga.entries) {
      _lastRefreshed[entry.key] = now;
      marked += _applyReadSync(entry.key, entry.value, interactive: false);
    }
    if (report.changed > 0 || marked > 0 || scores) _bump();
    return marked;
  }

  // MARK: Personal score

  /// The score sync over this manager (iOS `PersonalScoreSync+Manga.swift`).
  Future<PersonalScoreSync> _scoreSync() async {
    final store = await ScoreSyncStore.open();
    final aniList = _clients[TrackerId.aniList];
    final format = aniList is AniListClient ? aniList.scoreFormat : AniListScoreFormat.point10;
    return PersonalScoreSync(
      store: store,
      isLoggedIn: isLoggedIn,
      scale: (tracker) => MangaScoreScale.of(tracker, format),
      update: (track) => update(track),
      personalScore: (series) => ref.read(personalProvider).rating(series).score,
      setPersonalScore: (series, score) {
        final personal = ref.read(personalProvider.notifier);
        return personal.setRating(series, ref.read(personalProvider).rating(series).copyWith(score: score));
      },
      tracksOf: (mangaId) => storage(TrackKind.manga).tracksOf(mangaId),
      mangaById: (mangaId) => ref.read(mangaRepositoryProvider).byId(mangaId),
    );
  }

  /// Outgoing: the user set or cleared the personal score on the series page; every linked, logged-in tracker gets
  /// it in its own scale, when "Sync my score with trackers" is on.
  Future<void> personalScoreChanged(MangaRecord manga) async {
    try {
      if (await (await _scoreSync()).personalScoreChanged(manga)) _bump();
    } catch (_) {
      // Best effort: the next refresh tries again.
    }
  }

  /// Incoming: after a refresh, the trackers' scores by the conflict rule.
  Future<bool> _syncPersonalScores(List<TrackRecord> tracks) async {
    if (tracks.isEmpty) return false;
    try {
      return await (await _scoreSync()).syncPersonalScores(tracks);
    } catch (_) {
      return false;
    }
  }

  // MARK: Marking read from trackers

  TrackerReadSyncMode get _mode => ref.read(readSyncModeProvider);

  /// What the read-sync option says to do for this manga now.
  TrackerReadDecision readDecision(int mangaId, {required bool interactive}) {
    return TrackerReadDecision.decide(
      mode: _mode,
      chapters: ref.read(chapterRepositoryProvider).chaptersOf(mangaId),
      tracks: storage(TrackKind.manga).tracksOf(mangaId),
      dismissedProgress: dismissedReadPrompt(mangaId),
      interactive: interactive,
    );
  }

  int _applyReadSync(int mangaId, List<TrackRecord> tracks, {required bool interactive}) {
    final decision = TrackerReadDecision.decide(
      mode: _mode,
      chapters: ref.read(chapterRepositoryProvider).chaptersOf(mangaId),
      tracks: tracks,
      dismissedProgress: dismissedReadPrompt(mangaId),
      interactive: interactive,
    );
    if (decision is! ReadMark) return 0;
    ref.read(chapterRepositoryProvider).setRead(decision.chapterIds, true);
    return decision.chapterIds.length;
  }

  /// Marks the manga's unread chapters up to the trackers' progress as read; returns how many.
  int syncReadFromTrackers(int mangaId) {
    final chapters = ref.read(chapterRepositoryProvider).chaptersOf(mangaId);
    final tracks = storage(TrackKind.manga).tracksOf(mangaId);
    final behind = TrackRules.readBehind(chapters, tracks);
    if (behind == null) return 0;
    ref.read(chapterRepositoryProvider).setRead(behind.chapterIds, true);
    _bump();
    return behind.chapterIds.length;
  }

  /// The tracker progress the user said no to for this manga, if any.
  double? dismissedReadPrompt(int mangaId) {
    final list = ref.read(settingsStoreProvider).value?.get(TrackingKeys.dismissedReadPrompts) ?? const <String>[];
    for (final item in list) {
      final parts = item.split(':');
      if (parts.length == 2 && int.tryParse(parts[0]) == mangaId) return double.tryParse(parts[1]);
    }
    return null;
  }

  /// "Not now": do not offer again until a tracker moves past [progress].
  Future<void> dismissReadPrompt(int mangaId, double progress) async {
    final store = ref.read(settingsStoreProvider).value;
    if (store == null) return;
    final list = [
      for (final item in store.get(TrackingKeys.dismissedReadPrompts))
        if (int.tryParse(item.split(':').first) != mangaId) item,
      '$mangaId:$progress',
    ];
    await store.set(TrackingKeys.dismissedReadPrompts, list);
    _bump();
  }

  // MARK: Novels

  /// Sends chapters read for a novel (forward only, like Android's `NovelTrackRules`). A send that fails is reported
  /// and the next read or edit sends the current state again.
  Future<List<TrackSyncResult>> novelChapterRead(int novelId, double chapterNumber, {int totalChapters = 0}) async {
    final store = ref.read(settingsStoreProvider).value;
    if (!(store?.get(TrackingKeys.autoUpdateTrack) ?? true)) return const [];
    final results = <TrackSyncResult>[];
    for (final track in storage(TrackKind.novel).tracksOf(novelId)) {
      final tracker = TrackerId.fromId(track.syncId);
      if (tracker == null || !isLoggedIn(tracker)) continue;
      final withTotal = totalChapters > 0 && (tracker == TrackerId.hardcover || TrackerId.novelSiteTrackers.contains(tracker)) ? track.copyWith(totalChapters: totalChapters) : track;
      final updated = TrackRules.progressed(withTotal, chapterNumber);
      if (updated == null) continue;
      try {
        await update(updated, kind: TrackKind.novel);
        results.add(TrackSyncResult(tracker: tracker, chapter: updated.lastChapterRead));
      } on Object catch (error) {
        results.add(TrackSyncResult(
          tracker: tracker,
          chapter: updated.lastChapterRead,
          error: error is TrackerException ? error.message : '$error',
        ));
      }
    }
    return results;
  }
}

extension on TrackingState {
  /// Any manga tracker or Hardcover (novels).
  bool get anyOrBookTracker => anyMangaTracker || loggedIn.contains(TrackerId.hardcover);
}

final trackingManagerProvider = NotifierProvider<TrackingManager, TrackingState>(TrackingManager.new);

/// Takes the tracker OAuth redirects (`TrackerCallbackLink`) off the external link center and finishes the login.
/// Watch it once near the app root, or call `TrackingManager.handleCallback` from the link handler.
final trackerCallbackListenerProvider = Provider<void>((ref) {
  ref.listen<ExternalLink?>(externalLinkCenterProvider, (_, link) {
    if (link is TrackerCallbackLink) {
      unawaited(ref.read(trackingManagerProvider.notifier).handleCallback(link.service, link.uri));
    }
  });
});

/// A manga's tracker entries, live (the tracking sheet and the details header read it).
final novelTracksProvider = Provider.family<List<TrackRecord>, int>((ref, novelId) {
  ref.watch(trackingManagerProvider.select((s) => s.revision));
  return NovelTrackStorage(ref.watch(novelRepositoryProvider)).tracksOf(novelId);
});
