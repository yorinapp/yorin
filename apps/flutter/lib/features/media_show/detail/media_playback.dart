/// Pressing Play: resolve an episode's streams on its source, pick one by the viewer's preferences and open the
/// player (the playback half of `MediaDetailModel.session`, `PlayQuickStart` and `CardPlay`).
library;

import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:flutter_riverpod/flutter_riverpod.dart' hide StreamProvider;
import 'package:go_router/go_router.dart';

import '../../../app/routes.dart';
import '../../../data/backup/backup_export.dart' show stremioSourceId;
import '../../../data/db/media_records.dart';
import '../../../data/db/repositories/media_repository.dart';
import '../../../data/settings/setting_keys.dart';
import '../../../data/settings/setting_value.dart';
import '../../../data/settings/settings_providers.dart';
import '../../../domain/media/media.dart';
import '../../../domain/media/resume_source.dart';
import '../../../data/db/providers.dart';
import '../../../data/downloads/download_providers.dart';
import '../../../data/downloads/media_download_center.dart';
import '../../../player/playback_session.dart' hide PlaybackEvent, PlaybackFailure, StreamResolver;
import '../../../player/playback_session.dart' as player show PlaybackEvent;
import '../../../player/player_args.dart';
import '../../../player/player_model.dart' show StreamMemory;
import '../../../player/player_settings.dart';
import '../../media_providers/player_offers_live.dart';
import '../../media_sources/play_quick_start.dart';
import '../../media_tracking/player_tracking_hooks.dart';
import '../../../sources/media/media_providers.dart';
import '../../../sources/media/media_source_host.dart';
import '../../stremio/core/stremio_library.dart' show StremioLibrary;
import '../../stremio/core/stremio_models.dart' show StremioRef;
import '../catalog/media_store.dart' show MediaExternalProvider;
import '../media_target.dart';
import '../../account/continue_on/now_playing_publisher.dart' show NowPlayingPublisher, nowPlayingPublisherProvider;
import '../../account/sync/folder_sync_controller.dart' show folderSyncControllerProvider;
import '../../settings/discord/discord_presence.dart';
import 'anilist_title.dart';
import 'stream_loader.dart';
import 'media_detail_screen.dart' show pushTitle;
import 'media_now_playing.dart';
import 'media_source_switcher.dart';
import '../../media_sources/hayase_subtitles.dart';
import '../../../design/widgets/yorin_alert.dart';
import '../../../l10n/l10n.dart';

/// The host of an installed media source, or null when it isn't installed.
final mediaHostProvider = FutureProvider.family<MediaSourceHost?, int>((ref, sourceId) async {
  final manager = await ref.watch(mediaSourceManagerProvider.future);
  return manager.host(sourceId);
});

/// "When I press Play" (`player_play_press`).
const playPressKey = IntKey('player_play_press', SettingKind.int, 2);

/// The stream kind the viewer prefers (`player_preferred_kind`: 0 any, 1 sub, 2 dub).
const preferredKindKey = IntKey('player_preferred_kind', SettingKind.int, 0);

/// Resolves the streams of an episode for sources that aren't a script (Stremio add-ons, Jellyfin, shares): the
/// feature that owns them overrides [streamResolversProvider] with its source id.
typedef StreamResolver = Future<List<MediaStream>> Function(String episodeUrl, StreamKind? kind);

final streamResolversProvider = Provider<Map<int, StreamResolver>>((ref) => const {});

/// Play's "Where to watch" when the viewer asks to pick (iOS `MediaSourcePicker`): returns the streams, the picked one
/// first and the rest behind it for failover, or null when cancelled. [ranked] are the title's own source's streams.
/// The app overrides it with the full picker; null keeps the plain list of [ranked]. With [download] it is "Download
/// from…": it offers only streams that can be saved and remembers the pick for the title.
typedef PlayStreamPicker = Future<List<MediaStream>?> Function(
  BuildContext context,
  WidgetRef ref, {
  required MediaRecord media,
  required MediaEpisodeRecord episode,
  required List<RankedStream> ranked,
  StreamKind? kind,
  bool download,
  PlayQuickStart? quickStart,
  PlayExtras extras,
});

final playStreamPickerProvider = Provider<PlayStreamPicker?>((ref) => null);

/// A title's live stream lookup for Play (Movies & TV: every add-on, then every plugin, on the lookup Where to watch
/// shares; iOS `stremioPlay`): [waitAll] false returns once a web/debrid stream is there (`firstPlayable`), true waits
/// for every provider (the player's late streams). Web streams first (the remembered add-on's first unless
/// [prefersRemembered] is off), then the torrents as offers (TorBox when cached, else P2P).
typedef PlayLookupResolver = Future<List<MediaStream>> Function({
  required MediaRecord media,
  required String episodeUrl,
  required bool waitAll,
  required bool prefersRemembered,
});

final playLookupResolversProvider = Provider<Map<int, PlayLookupResolver>>((ref) => const {});

/// The add-on Where to watch remembered for a title (Movies & TV); null when the feature isn't there.
final rememberedAddonProvider = Provider<Future<String?> Function(MediaRecord media)?>((ref) => null);

/// An anime episode's streams from the Stremio add-ons that answer anime ids, their torrents as offers (iOS
/// `MediaPlaybackBuilder.animeAddonStreams` in `withOffline`).
typedef AnimeAddonStreams = Future<List<MediaStream>> Function({
  required MediaRecord media,
  required PlayerEpisode episode,
  required bool movie,
});

final animeAddonStreamsProvider = Provider<AnimeAddonStreams?>((ref) => null);

/// Where to watch asked for from outside the title page (a Continue watching card, Continue on): the page opens it
/// once loaded (iOS `PendingPlayAsk`).
/// Opens the watch sheet for an episode, with a note when sources failed ("No source could play E5").
typedef AskSheet = void Function(MediaEpisodeRecord episode, String? note);

class PendingPlayAsk {
  PendingPlayAsk._();

  static ({int sourceId, String url, int? episodeId, String? note})? request;

  /// The request for this title, once.
  static ({int? episodeId, String? note})? take(int sourceId, String url) {
    final r = request;
    if (r == null || r.sourceId != sourceId || r.url != url) return null;
    request = null;
    return (episodeId: r.episodeId, note: r.note);
  }
}

/// What the title page knows about a Play that the other callers (Recents, a card, Continue on) don't.
class PlayExtras {
  const PlayExtras({
    this.animeFilm = false,
    this.onClose,
    this.showsSubDub = false,
    this.aniListId,
    this.episodeOffset = 0,
    this.onKindPicked,
    this.originUrl,
  });

  /// The add-on (manifest URL) the title was opened from: Where to watch lists it first (iOS `stremioOriginURL`).
  final String? originUrl;

  /// The title is an anime film (iOS `showKind == .animeFilm`: AniList format MOVIE): the anime add-ons are asked for
  /// the movie, not episode 1.
  final bool animeFilm;

  /// The page shows the Sub/Dub choice (iOS `MediaDetailModel.showsSubDub`): only then does the title's kind classify
  /// dual-audio add-on releases, and a Sub or Dub add-on stream picked become the title's choice.
  final bool showsSubDub;

  /// The page's AniList entry (iOS `currentAniListID`: the source's, the season row's, else the info lookup's).
  final int? aniListId;

  /// What the page subtracts from the source's numbers when it counts on from the previous season (iOS
  /// `MediaDetailModel.episodeOffset`): add-ons are asked for the in-season number.
  final double episodeOffset;

  /// A Sub or Dub stream picked in Where to watch becomes the title's choice (iOS `model.chooseKind`).
  final void Function(StreamKind kind)? onKindPicked;

  /// The player closed (the page reloads its episodes, iOS `MediaDetailModel.session`'s `onClose`).
  final void Function()? onClose;
}

/// The title's own source has no host (removed, or a metadata provider): a card play opens Where to watch instead
/// (iOS `MediaPlaybackError.sourceMissing`).
class SourceMissingFailure extends PlaybackFailure {
  const SourceMissingFailure(super.message);
}

class PlaybackFailure implements Exception {
  const PlaybackFailure(this.message);
  final String message;

  @override
  String toString() => message;
}

abstract final class MediaPlayback {
  /// Streams of [episode] on its source, best first.
  static Future<List<RankedStream>> streams(
    WidgetRef ref, {
    required int sourceId,
    required String episodeUrl,
    StreamKind? kind,
  }) async {
    // Always AVPlayer skips MKV (iOS `PlayerSettings.shared.engine.supportsMKV`).
    final mkv = ref.read(playerSettingsProvider).engine.supportsMkv;
    final own = ref.read(streamResolversProvider)[sourceId];
    final aniList = own == null && AniListTitle.isAniList(sourceId);
    final custom = own ?? (aniList ? ref.read(aniListStreamsProvider).streams : null);
    if (custom != null) {
      final streams = await custom(episodeUrl, kind);
      // An AniList page with no matching source returns nothing, no error (iOS `AniListStreams.streams`): the player
      // goes on to the anime add-ons and, failing those, says the episode has no playable streams.
      if (streams.isEmpty && aniList) return const [];
      if (streams.isEmpty) throw PlaybackFailure(currentL10n().mediaNoStreamsForEpisode);
      return StreamRanker.rank(streams, StreamPreferences(kind: kind, supportsMkv: mkv));
    }
    final host = await ref.read(mediaHostProvider(sourceId).future);
    if (host == null) throw SourceMissingFailure(currentL10n().mediaSourceNotInstalled);
    // iOS `MediaPlaybackBuilder.loader(host:sourceID:)`: each lookup goes into source health.
    final list = await loadSourceStreams(
      ref.read,
      host,
      episodeUrl: SubDubChoice.episodeUrl(episodeUrl, kind),
      category: streamCategory(kind),
      sourceId: sourceId,
    );
    if (list.isEmpty) throw PlaybackFailure(currentL10n().mediaNoStreamsForEpisode);
    return StreamRanker.rank(list, StreamPreferences(kind: kind, supportsMkv: mkv));
  }

  static PlayerArgs args({
    required MediaStream stream,
    required MediaRecord media,
    required MediaEpisodeRecord episode,
    bool startOver = false,
  }) {
    final start = startOver
        ? 0
        : WatchProgressPolicy.resumePosition(savedMs: episode.positionMs, durationMs: episode.durationMs);
    final fraction = media.kind == MediaKind.movie;
    return PlayerArgs(
      url: stream.url,
      headers: stream.headers,
      title: media.title,
      subtitle: fraction ? null : '${episodeNumberText(episode)}${episode.name.isEmpty ? '' : ' · ${episode.name}'}',
      subtitles: [
        for (final s in stream.subtitles)
          PlayerSubtitle(url: s.url, title: s.label, language: s.lang, selected: s.isDefault ?? false),
      ],
      start: Duration(milliseconds: start),
    );
  }

  static String episodeNumberText(MediaEpisodeRecord e) {
    final n = e.episodeNumber == e.episodeNumber.roundToDouble() ? '${e.episodeNumber.toInt()}' : '${e.episodeNumber}';
    return e.seasonNumber > 0 ? 'S${e.seasonNumber.toInt()} E$n' : 'E$n';
  }

  /// Play, as Settings › Watching › "When I press Play" says (iOS `MediaDetailView.play`, `PlayPress.decide`):
  /// Continue with last source (the default) starts the remembered source at once, or opens Where to watch without
  /// one; Always ask opens Where to watch with Continue with … and Play best match on top; Play best match opens the
  /// player, which looks the streams up itself. [forcePick] (the long press, Choose source) always opens Where to
  /// watch. [streams] (a pick) and [asked] (the quick-start rows) play at once.
  static Future<void> play(
    BuildContext context,
    WidgetRef ref, {
    required MediaRecord media,
    required MediaEpisodeRecord episode,
    StreamKind? kind,
    bool startOver = false,
    bool forcePick = false,
    List<MediaStream>? streams,
    bool asked = false,
    bool prefersRemembered = true,
    bool offersSubAndDub = false,
    bool askOnPage = false,
    String? errorTitle,
    PlayExtras extras = const PlayExtras(),
    AskSheet? askSheet,
  }) async {
    final store = ref.read(settingsStoreProvider).value;
    final behavior = PlayPressBehavior.fromStored(store?.get(playPressKey));
    final preferred = kind ?? switch (store?.get(preferredKindKey)) { 1 => StreamKind.sub, 2 => StreamKind.dub, _ => null };
    if (streams == null && !asked) {
      final remembered = await rememberedSource(ref, media);
      if (!context.mounted) return;
      final named = watchingFrom(ref, media);
      switch (PlayPress.decide(behavior, remembered: remembered, secondary: forcePick, watchingFrom: named)) {
        case PlayPressAsk(:final note):
          // The watch sheet (anime pages with the dock): the long press opens it; otherwise Play never asks, it plays
          // the best match.
          if (askSheet != null) {
            if (!forcePick) break;
            askSheet(episode, note);
            return;
          }
          if (askOnPage) {
            askOnTitlePage(context, media: media, episodeId: episode.id, note: note);
            return;
          }
          HapticFeedback.mediumImpact();
          await _ask(
            context,
            ref,
            media: media,
            episode: episode,
            kind: preferred,
            startOver: startOver,
            offersSubAndDub: offersSubAndDub,
            extras: extras,
            // The long press is the plain picker; Always ask (and no remembered source) has the quick-start rows.
            quickStart: !forcePick,
            remembered: remembered,
            note: note,
            errorTitle: errorTitle,
          );
          return;
        case PlayPressPlayFrom(:final source):
          await _playFrom(
            context,
            ref,
            source: source,
            media: media,
            episode: episode,
            kind: preferred,
            startOver: startOver,
            offersSubAndDub: offersSubAndDub,
            extras: extras,
            askOnPage: askOnPage,
            errorTitle: errorTitle,
            askSheet: askSheet,
          );
          return;
        case PlayPressPlayBest():
          break;
      }
    }
    HapticFeedback.mediumImpact();
    final session = await _session(
      ref,
      media: media,
      episode: episode,
      kind: preferred,
      startOver: startOver,
      override: streams,
      prefersRemembered: prefersRemembered,
      offersSubAndDub: offersSubAndDub,
      extras: extras,
    );
    if (!context.mounted) return;
    session.pinnedStreamUrl = streams?.firstOrNull?.url;
    unawaited(context.push(Routes.player, extra: session));
  }

  /// A card's Where to watch lives on the title page (iOS `CardPlay.ask`): the page opens it for [episodeId] with
  /// [note] once loaded.
  static void askOnTitlePage(BuildContext context, {required MediaRecord media, int? episodeId, String? note}) {
    PendingPlayAsk.request = (sourceId: media.sourceId, url: media.url, episodeId: episodeId, note: note);
    pushTitle(
      context,
      MediaTarget(sourceId: media.sourceId, url: media.url, title: media.title, coverUrl: media.thumbnailUrl, kind: media.kind),
    );
  }

  /// The one source an anime title's "Watching from" names (its name), null for All sources, the Stremio add-ons as a
  /// group, no choice or another kind of title.
  static String? watchingFrom(WidgetRef ref, MediaRecord media) {
    if (media.kind != MediaKind.anime) return null;
    final key = MediaSourceSwitcher.currentFor(ref, media.sourceId, media.url);
    if (key == null || key == WatchChoice.addons) return null;
    final name = MediaSourceSwitcher.choicesNow(ref).where((c) => c.key == key).firstOrNull?.name;
    return name == null || name.isEmpty ? null : name;
  }

  /// The source the title last played on (iOS `LastSourcePlay.remembered`): the player's memory, else the add-on
  /// picked for it in Where to watch.
  static Future<String?> rememberedSource(WidgetRef ref, MediaRecord media) async {
    final played = StreamMemory(read: () => ref.read(playerSettingsProvider).streamMemoryRaw, write: (_) {}).label(media.id);
    String? picked;
    final addon = ref.read(rememberedAddonProvider);
    if (addon != null) {
      try {
        picked = await addon(media);
      } on Object {
        picked = null;
      }
    }
    // Metadata providers never stream: a remembered "AniList" is skipped (iOS `LastSourcePlay.remembered`).
    return switch (ResumeSource.decide(played: played, picked: picked)) {
      ResumePlayFrom(:final source) => source,
      _ => null,
    };
  }

  /// The title's own source name for [ResumeSource]: AniList's pseudo source, else the installed source's name.
  static Future<String?> originName(WidgetRef ref, MediaRecord media) async {
    if (AniListTitle.isAniList(media.sourceId)) return 'AniList';
    try {
      return (await ref.read(mediaHostProvider(media.sourceId).future))?.description.info.name;
    } on Object {
      return null;
    }
  }

  /// Where to watch for [episode]: the pick plays (with the rest of the list behind it); the quick-start rows play
  /// the remembered source or the best match. [note] says why it opened ("Seeder couldn't play it").
  static Future<void> _ask(
    BuildContext context,
    WidgetRef ref, {
    required MediaRecord media,
    required MediaEpisodeRecord episode,
    required StreamKind? kind,
    required bool startOver,
    required bool offersSubAndDub,
    required bool quickStart,
    String? remembered,
    String? note,
    String? errorTitle,
    PlayExtras extras = const PlayExtras(),
  }) async {
    final full = ref.read(playStreamPickerProvider);
    if (full == null) {
      // No full picker (tests, a bare build): the title's own source as a plain list.
      List<RankedStream> ranked;
      final overlay = _Busy.show(context);
      try {
        ranked = await streams(ref, sourceId: media.sourceId, episodeUrl: episode.url, kind: kind);
      } on Object catch (e) {
        overlay.hide();
        if (context.mounted) await _failed(context, e, errorTitle);
        return;
      }
      overlay.hide();
      if (!context.mounted) return;
      final picked = await _pick(context, ranked);
      if (picked == null || !context.mounted) return;
      await play(
        context,
        ref,
        media: media,
        episode: episode,
        kind: kind,
        startOver: startOver,
        streams: [picked, ...ranked.map((r) => r.stream).where((s) => s != picked)],
        offersSubAndDub: offersSubAndDub,
        extras: extras,
      );
      return;
    }
    // What the quick-start rows asked for, once the sheet is gone.
    Future<void> Function()? then;
    final picked = await full(
      context,
      ref,
      media: media,
      episode: episode,
      ranked: const [],
      kind: kind,
      extras: extras,
      quickStart: quickStart
          ? PlayQuickStart(
              remembered: remembered,
              note: note,
              continueWithRemembered: () {
                final source = remembered;
                if (source == null) return;
                then = () => _playFrom(
                  context,
                  ref,
                  source: source,
                  media: media,
                  episode: episode,
                  kind: kind,
                  startOver: startOver,
                  offersSubAndDub: offersSubAndDub,
                  extras: extras,
                );
              },
              playBest: () {
                then = () => play(
                  context,
                  ref,
                  media: media,
                  episode: episode,
                  kind: kind,
                  startOver: startOver,
                  asked: true,
                  prefersRemembered: false,
                  offersSubAndDub: offersSubAndDub,
                  extras: extras,
                );
              },
            )
          : null,
    );
    if (!context.mounted) return;
    final quick = then;
    if (quick != null) {
      await quick();
      return;
    }
    if (picked == null || picked.isEmpty) return;
    await play(
      context,
      ref,
      media: media,
      episode: episode,
      kind: kind,
      startOver: startOver,
      streams: picked,
      offersSubAndDub: offersSubAndDub,
      extras: extras,
    );
  }

  /// Continue with last source (iOS `MediaDetailView.playFrom` + `LastSourcePlay.lock`): [source]'s streams for the
  /// episode, no sheet. Where to watch opens with a note when the source doesn't have the episode or none of its
  /// streams starts, never another source.
  static Future<void> _playFrom(
    BuildContext context,
    WidgetRef ref, {
    required String source,
    required MediaRecord media,
    required MediaEpisodeRecord episode,
    required StreamKind? kind,
    required bool startOver,
    required bool offersSubAndDub,
    bool askOnPage = false,
    String? errorTitle,
    PlayExtras extras = const PlayExtras(),
    AskSheet? askSheet,
  }) async {
    HapticFeedback.mediumImpact();
    final overlay = _Busy.show(context);
    PlaybackSession session;
    String? note;
    try {
      session = await _session(
        ref,
        media: media,
        episode: episode,
        kind: kind,
        startOver: startOver,
        offersSubAndDub: offersSubAndDub,
        extras: extras,
        onChangeSource: askSheet == null ? null : (changed) => askSheet(changed, null),
        onSourceFailed: (failed) {
          // The player closed itself; Where to watch opens once its cover is gone.
          unawaited(Future<void>.delayed(const Duration(milliseconds: 700), () async {
            if (!context.mounted) return;
            if (askSheet != null) {
              askSheet(failed, PlayPress.failedNote(source));
              return;
            }
            if (askOnPage) {
              askOnTitlePage(context, media: media, episodeId: failed.id, note: PlayPress.failedNote(source));
              return;
            }
            await _ask(
              context,
              ref,
              media: media,
              episode: failed,
              kind: kind,
              startOver: false,
              offersSubAndDub: offersSubAndDub,
              extras: extras,
              quickStart: true,
              remembered: source,
              note: PlayPress.failedNote(source),
            );
          }));
        },
      );
      note = await lock(session, source);
    } on Object catch (e) {
      overlay.hide();
      if (!context.mounted) return;
      if (e is SourceMissingFailure && askOnPage) {
        askOnTitlePage(context, media: media, episodeId: episode.id, note: e.message);
        return;
      }
      await _failed(context, e, errorTitle);
      return;
    }
    overlay.hide();
    if (!context.mounted) return;
    if (note != null && askSheet != null) {
      askSheet(episode, note);
      return;
    }
    if (note != null && askOnPage) {
      askOnTitlePage(context, media: media, episodeId: episode.id, note: note);
      return;
    }
    if (note != null) {
      await _ask(
        context,
        ref,
        media: media,
        episode: episode,
        kind: kind,
        startOver: startOver,
        offersSubAndDub: offersSubAndDub,
        extras: extras,
        quickStart: true,
        remembered: source,
        note: note,
      );
      return;
    }
    unawaited(context.push(Routes.player, extra: session));
  }

  /// [session] held to [source] when the source has the start episode (its streams first, the player never moves to
  /// another source before something plays): null, and `lockedSource` is set; else the note for Where to watch. A
  /// downloaded copy plays as always (iOS `LastSourcePlay.lock`).
  static Future<String?> lock(PlaybackSession session, String source) async {
    final episode = session.startEpisode;
    if (episode == null) return PlayPress.missingNote(source);
    if (session.localCopy?.call(episode.id) != null) return null;
    final found = <MediaStream>[];
    bool has() => found.any((s) => StreamProvider.matches(s.label, source));
    final byKind = session.resolveKind;
    if (byKind != null) {
      try {
        found.addAll(await byKind(episode, session.preferredKind));
      } on Object {
        // Nothing from this kind.
      }
    }
    if (!has()) {
      try {
        found.addAll(await session.resolve(episode));
      } on Object {
        // Nothing.
      }
    }
    // A live lookup still waiting for slower add-ons: everything they answer.
    final more = session.fallback;
    if (!has() && more != null) {
      try {
        found.addAll(await more(episode));
      } on Object {
        // Nothing.
      }
    }
    switch (PlayPress.resolve(found, source)) {
      case PlayPressResolvedAsk(:final note):
        return note;
      case PlayPressResolvedPlay():
        session.lockedSource = source;
        return null;
    }
  }

  /// The player session of [media] from [episode] on (iOS `MediaDetailModel.session`): every episode with its saved
  /// progress, progress written to the media repository, the downloaded copy first, the trackers' scrobbles, AniSkip
  /// and OpenSubtitles ids, and the late streams (a live lookup's slower providers, the anime add-ons).
  static Future<PlaybackSession> _session(
    WidgetRef ref, {
    required MediaRecord media,
    required MediaEpisodeRecord episode,
    required StreamKind? kind,
    required bool startOver,
    List<MediaStream>? override,
    bool prefersRemembered = true,
    bool offersSubAndDub = false,
    void Function(MediaEpisodeRecord episode)? onSourceFailed,
    void Function(MediaEpisodeRecord episode)? onChangeSource,
    PlayExtras extras = const PlayExtras(),
  }) async {
    final repository = ref.read(mediaRepositoryProvider);
    final mediaId = media.id;
    final rows = mediaId == null ? [episode] : repository.episodesOf(mediaId);
    final byId = <int, MediaEpisodeRecord>{};
    final episodes = <PlayerEpisode>[];
    var fakeId = -1;
    for (final row in [...rows]..sort((a, b) => a.episodeNumber.compareTo(b.episodeNumber))) {
      final id = row.id ?? fakeId--;
      byId[id] = row;
      episodes.add(PlayerEpisode(
        id: id,
        number: row.episodeNumber,
        title: row.name,
        stillUrl: row.previewUrl,
        season: row.seasonNumber > 0 ? row.seasonNumber.toInt() : null,
        isSpecial: row.seasonNumber == 0,
        filler: row.filler,
        positionMs: row.positionMs,
        durationMs: row.durationMs,
        seen: row.seen,
      ));
    }
    final startId = episode.id ?? (byId.entries.firstWhere((e) => e.value.url == episode.url).key);
    final incognito = ref.read(settingsStoreProvider).value?.get(SettingKeys.incognitoMode) ?? false;
    final ids = mediaId == null ? const <String, String>{} : repository.externalIds(mediaId);
    final isAnime = media.kind == MediaKind.anime;
    final isStremio = media.sourceId == stremioSourceId;

    MediaDownloadCenter? downloads;
    try {
      downloads = await ref.read(mediaDownloadCenterProvider.future);
    } catch (_) {}
    MediaTrackingPlayerHooks? hooks;
    if (mediaId != null) {
      try {
        hooks = await ref.read(mediaTrackingPlayerHooksProvider((mediaId: mediaId, incognito: incognito)).future);
      } catch (_) {}
    }
    TrackedEpisode tracked(PlayerEpisode e) => TrackedEpisode(id: e.id, number: e.number, season: e.season);
    var started = false;

    final live = ref.read(playLookupResolversProvider)[media.sourceId];
    // A Stremio title stored as anime with its AniList link (iOS `withAnimeSources`).
    final linkedAniList = isStremio && isAnime ? int.tryParse(ids[MediaExternalProvider.anilist] ?? '') : null;
    Future<List<MediaStream>> liveStreams(MediaEpisodeRecord row, StreamKind? k, {bool waitAll = false}) async {
      if (live != null) {
        final found = await live(media: media, episodeUrl: row.url, waitAll: waitAll, prefersRemembered: prefersRemembered);
        if (waitAll || found.isNotEmpty || linkedAniList == null) return found;
        // No add-on has it: the anime sources matched through AniList, for season 1 or the movie only.
        final episode = stremioAnimeEpisode(row.url);
        if (episode == null || episode.season > 1) return found;
        return ref.read(aniListStreamsProvider).streams(AniListTitle.episodeUrl(linkedAniList, episode.number), k);
      }
      final ranked = await streams(ref, sourceId: media.sourceId, episodeUrl: row.url, kind: k);
      return [for (final r in ranked) r.stream];
    }

    Future<List<MediaStream>> resolve(PlayerEpisode e, StreamKind? k) async {
      final row = byId[e.id];
      if (row == null) return const [];
      // The picked streams first; the rest of the episode's list stays in the player's Sources (a picked torrent's own
      // listing is left out).
      if (override != null && e.id == startId) {
        List<MediaStream> rest;
        try {
          rest = await liveStreams(row, k);
        } on Object {
          rest = const [];
        }
        final offers = ref.read(playerOffersProvider);
        String key(MediaStream s) => offers.torrentFor(s.url)?.key ?? s.url;
        final picked = {for (final s in override) key(s)};
        return [...override, ...rest.where((s) => !picked.contains(key(s)))];
      }
      return liveStreams(row, k);
    }

    // A live lookup's late answers (`withRest`): the providers still searching when Play started join the player's
    // list as soon as the first stream starts.
    Future<List<MediaStream>> Function(PlayerEpisode)? fallback;
    var joinsAtStart = false;
    if (live != null) {
      fallback = (e) async {
        final row = byId[e.id];
        if (row == null) return const [];
        return liveStreams(row, kind, waitAll: true);
      };
      joinsAtStart = true;
    }
    // Anime asks the Stremio anime add-ons (by Kitsu, MAL or IMDb id), their torrents too (`withOffline`).
    final anime = ref.read(animeAddonStreamsProvider);
    // `movie` is the title's kind (an AniList MOVIE), never its episode count: a new season with only E1 out is still
    // asked as `series kitsu:<id>:1` (iOS `withOffline(animeFilm: showKind == .animeFilm)`).
    if (isAnime && mediaId != null && anime != null) {
      fallback = (e) => anime(media: media, episode: e, movie: extras.animeFilm);
    }
    final nowPlaying = incognito || mediaId == null ? null : _nowPlaying(ref, media, episodes, startId);

    return PlaybackSession(
      mediaId: mediaId,
      title: media.title,
      kind: switch (media.kind) {
        MediaKind.movie => PlayerMediaKind.movie,
        MediaKind.anime => PlayerMediaKind.anime,
        _ => PlayerMediaKind.show,
      },
      artworkUrl: media.backgroundUrl ?? media.thumbnailUrl,
      synopsis: media.description,
      episodes: episodes,
      startEpisodeId: startId,
      startPositionMs: startOver ? 0 : null,
      resolve: (e) => resolve(e, kind),
      resolveKind: resolve,
      preferredKind: kind,
      malId: int.tryParse(ids['mal'] ?? ''),
      imdbId: isStremio ? imdbFromStremioUrl(media.url) : ids['imdb'],
      externalIds: mediaId == null ? null : () async => repository.externalIds(mediaId),
      extraSubtitles: isAnime ? HayaseSubtitles.forAnime(ref.read, anilistId: int.tryParse(ids['anilist'] ?? ''), title: media.title) : null,
      offersSubAndDub: isAnime && offersSubAndDub,
      playsAsMovie: extras.animeFilm || (isAnime && episodes.length <= 1),
      sourceSwitch: _sourceSwitch(ref, media: media, kind: kind, extras: extras),
      knownSources: MediaSourceSwitcher.infos(ref),
      fallback: fallback,
      fallbackJoinsAtStart: joinsAtStart,
      store: mediaId == null ? null : MediaPlaybackStore(repository),
      incognito: incognito,
      localCopy: downloads == null ? null : (id) => downloads!.localStream(id)?.stream,
      callbacks: PlaybackCallbacks(
        onProgress: nowPlaying == null ? null : (e, progress) => nowPlaying.progress(e, progress),
        onEpisodeChange: nowPlaying?.episodeChanged,
        onPlayback: (event, e, positionMs, durationMs) {
          nowPlaying?.playback(event, e, positionMs: positionMs, durationMs: durationMs);
          if (!started) {
            started = true;
            hooks?.started();
          }
          hooks?.playback(
            switch (event) {
              player.PlaybackEvent.play => PlaybackEvent.play,
              player.PlaybackEvent.pause => PlaybackEvent.pause,
              player.PlaybackEvent.close => PlaybackEvent.close,
            },
            tracked(e),
            positionMs: positionMs,
            durationMs: durationMs,
          );
        },
        onWatched: (e) {
          hooks?.watched(tracked(e));
          nowPlaying?.watched(e);
        },
        onEpisodeLeft: (e, watched) {
          if (watched) downloads?.watchedAndLeft(e.id);
        },
        onChangeSource: onChangeSource == null
            ? null
            : (e) {
                final row = byId[e.id];
                if (row != null) onChangeSource(row);
              },
        onSourceFailed: onSourceFailed == null
            ? null
            : (e, _) {
                final row = byId[e.id];
                if (row != null) onSourceFailed(row);
              },
        onClose: () {
          hooks?.flush();
          nowPlaying?.dispose();
          // The watch position goes to folder sync (iOS `withOffline`'s `app.sync.watchPositionChanged`).
          if (!incognito) {
            try {
              ref.read(folderSyncControllerProvider.notifier).readingPositionChanged();
            } on Object {
              // No folder sync here (tests).
            }
          }
          extras.onClose?.call();
        },
      ),
    );
  }

  /// Continue on and Discord presence for the session (iOS `withNowPlaying`); null when neither can share.
  static MediaNowPlayingHooks? _nowPlaying(
    WidgetRef ref,
    MediaRecord media,
    List<PlayerEpisode> episodes,
    int startId,
  ) {
    NowPlayingPublisher? publisher;
    DiscordPresenceSink? discord;
    try {
      publisher = ref.read(nowPlayingPublisherProvider.notifier);
    } on Object {
      publisher = null;
    }
    try {
      discord = ref.read(discordPresenceSinkProvider);
    } on Object {
      discord = null;
    }
    if (publisher == null && discord == null) return null;
    final start = episodes.where((e) => e.id == startId).firstOrNull ?? episodes.firstOrNull;
    if (start == null) return null;
    final repository = ref.read(mediaRepositoryProvider);
    final mediaId = media.id!;
    final sourceName = _sourceName(ref, media.sourceId);
    return MediaNowPlayingHooks(
      media: media,
      start: start,
      lastEpisodeId: episodes.lastOrNull?.id,
      showsEpisodes: media.kind != MediaKind.movie && !(media.kind == MediaKind.anime && episodes.length <= 1),
      sourceName: sourceName,
      publisher: publisher,
      discord: discord,
      aniListId: () {
        try {
          return int.tryParse(repository.externalIds(mediaId)[MediaExternalProvider.anilist] ?? '');
        } on Object {
          return null;
        }
      },
    );
  }

  /// iOS `MediaHub.sourceName(id:)`: AniList, an installed source's name, else "Source not installed".
  static String _sourceName(WidgetRef ref, int sourceId) {
    if (AniListTitle.isAniList(sourceId)) return AniListTitle.name;
    if (sourceId == stremioSourceId) return 'Stremio';
    try {
      for (final s in ref.read(installedMediaSourcesProvider).value ?? const []) {
        if (s.id == sourceId) return s.entry.name;
      }
    } on Object {
      // Not loaded.
    }
    return currentL10n().mediaSourceNotInstalledName;
  }

  /// The player's "Watching from" (iOS `playerSourceSwitch`): the anime's other sources, switched mid-episode. The
  /// title moves to the picked source (the same row, its episodes re-mapped) and the same episode number goes on.
  static PlayerSourceSwitch? _sourceSwitch(
    WidgetRef ref, {
    required MediaRecord media,
    required StreamKind? kind,
    required PlayExtras extras,
  }) {
    final mediaId = media.id;
    if (mediaId == null || !MediaSourceSwitcher.supports(sourceId: media.sourceId, kind: media.kind)) return null;
    final List<WatchChoice> choices;
    try {
      choices = MediaSourceSwitcher.choicesNow(ref);
    } on Object {
      return null;
    }
    if (choices.isEmpty) return null;
    final current = MediaSourceSwitcher.currentFor(ref, media.sourceId, media.url);
    final currentName = MediaSourceSwitcher.name(current, choices);
    return PlayerSourceSwitch(
      choices: [for (final c in choices) PlayerSourceChoice(key: c.key, name: c.name, kind: c.kind, iconUrl: c.iconUrl)],
      current: current,
      switchTo: (key, episode) async {
        final choice = choices.where((c) => c.key == key).firstOrNull;
        if (choice == null) throw WatchSourceNotFound(tried: key, current: currentName);
        await MediaSourceSwitcher.switchTo(ref, choice, media: media, currentName: currentName);
        final repository = ref.read(mediaRepositoryProvider);
        final moved = repository.byId(mediaId);
        if (moved == null) throw WatchSourceNotFound(tried: choice.name, current: currentName);
        final rows = repository.episodesOf(mediaId);
        // The rows survive the move: the same episode number goes on.
        final next = rows.where((r) => r.episodeNumber == episode.number).firstOrNull ?? rows.firstOrNull;
        if (next == null) throw WatchSourceNotFound(tried: choice.name, current: currentName);
        return _session(ref, media: moved, episode: next, kind: kind, startOver: false, extras: extras);
      },
    );
  }

  /// The season and number a Stremio episode url asks for (iOS `withAnimeSources`): a movie is season 1 episode 1, a
  /// series `tt…:<season>:<number>`; null for anything else.
  static ({int season, int number})? stremioAnimeEpisode(String url) {
    final ref = StremioRef.parse(url);
    if (ref == null) return null;
    if (ref.type == 'movie') return (season: 1, number: 1);
    return StremioLibrary.episodeOf(ref);
  }

  /// The IMDb id in a Stremio title url (`stremio:…/series/tt0944947`), for OpenSubtitles.
  static String? imdbFromStremioUrl(String url) {
    final match = RegExp(r'tt\d+').firstMatch(url);
    return match?.group(0);
  }

  /// Continue watching / Recents: the history row's episode.
  /// Asking opens the title page with Where to watch on top ([askOnPage], iOS `CardPlay`).
  /// [errorTitle] titles the alert of a failed start with the bare error (Recents' "Couldn't play").
  static Future<void> resume(
    BuildContext context,
    WidgetRef ref,
    MediaHistoryItem item, {
    bool askOnPage = true,
    String? errorTitle,
  }) async {
    // A title from Discover or an import carries a metadata provider as its source: Continue plays the last source
    // played, else the picker for the episode, never an error (iOS `CardPlay.press`, `ResumeSource.decide`).
    if (askOnPage) {
      final remembered = await rememberedSource(ref, item.media);
      final origin = await originName(ref, item.media);
      if (!context.mounted) return;
      if (ResumeSource.decide(origin: origin, played: remembered) is ResumeAsk) {
        askOnTitlePage(context, media: item.media, episodeId: item.episode.id);
        return;
      }
    }
    return play(context, ref, media: item.media, episode: item.episode, askOnPage: askOnPage, errorTitle: errorTitle);
  }

  /// Where to watch for [episode], opened by the title page itself (a pending card ask): the full picker with the
  /// quick-start rows and [note].
  static Future<void> askFromPage(
    BuildContext context,
    WidgetRef ref, {
    required MediaRecord media,
    required MediaEpisodeRecord episode,
    StreamKind? kind,
    bool offersSubAndDub = false,
    String? note,
    PlayExtras extras = const PlayExtras(),
  }) async {
    final remembered = await rememberedSource(ref, media);
    if (!context.mounted) return;
    await _ask(
      context,
      ref,
      media: media,
      episode: episode,
      kind: kind,
      startOver: false,
      offersSubAndDub: offersSubAndDub,
      extras: extras,
      quickStart: true,
      remembered: remembered,
      note: note,
    );
  }

  static Future<MediaStream?> _pick(BuildContext context, List<RankedStream> ranked) =>
      showCupertinoModalPopup<MediaStream>(
        context: context,
        builder: (sheet) => CupertinoActionSheet(
          title: Text(context.l10n.mediaWhereToWatch),
          actions: [
            for (final r in ranked)
              CupertinoActionSheetAction(
                onPressed: () => Navigator.pop(sheet, r.stream),
                child: Text([r.stream.label ?? r.stream.container.name, ?r.stream.quality, if (!r.supported) context.l10n.mediaUnsupported]
                    .join(' · ')),
              ),
          ],
          cancelButton: CupertinoActionSheetAction(onPressed: () => Navigator.pop(sheet), child: Text(context.l10n.commonCancel)),
        ),
      );

  /// A start that failed: "Can't play" with "Couldn't load streams. …", or, with [errorTitle] (iOS Recents' `.alert(
  /// "Couldn't play")` with `error.localizedDescription`), that title over the bare error.
  static Future<void> _failed(BuildContext context, Object e, String? errorTitle) {
    if (e is PlaybackFailure) return _error(context, e.message, title: errorTitle);
    if (errorTitle == null) return _error(context, context.l10n.mediaCouldNotLoadStreams('$e'));
    final text = '$e';
    return _error(context, text.startsWith('Exception: ') ? text.substring('Exception: '.length) : text, title: errorTitle);
  }

  static Future<void> _error(BuildContext context, String message, {String? title}) => showCupertinoDialog<void>(
        context: context,
        builder: (dialog) => YorinAlertDialog(
          title: Text(title ?? context.l10n.mediaCantPlay),
          content: Text(message),
          actions: [CupertinoDialogAction(onPressed: () => Navigator.pop(dialog), child: Text(context.l10n.commonOk))],
        ),
      );
}

/// A blocking spinner while streams load.
class _Busy {
  _Busy(this._entry);
  final OverlayEntry _entry;

  static _Busy show(BuildContext context) {
    final entry = OverlayEntry(
      builder: (_) => const ColoredBox(
        color: Color(0x33000000),
        child: Center(child: CupertinoActivityIndicator(radius: 14)),
      ),
    );
    Overlay.of(context, rootOverlay: true).insert(entry);
    return _Busy(entry);
  }

  void hide() {
    if (_entry.mounted) _entry.remove();
    _entry.dispose();
  }
}
