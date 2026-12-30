/// The show page for a Stremio item (`series/tt...`, `movie/tt...`; port of `StremioDetail.swift` and
/// `StremioAnime.swift`): the first meta add-on that answers fills the entry and its episodes (season 0 left out),
/// the title is checked for anime when the page opens, and streams come from every enabled stream add-on.
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/db/media_records.dart';
import '../../../data/db/providers.dart';
import '../../../domain/media/anime_detect.dart';
import '../../../domain/media/media_models.dart';
import '../../media_show/media_target.dart';
import '../core/stremio_library.dart';
import '../core/stremio_models.dart';
import '../core/stremio_streams.dart';
import 'anime_detect_store.dart';
import 'stremio_entry_store.dart';
import 'stremio_hub.dart';
import '../../../l10n/l10n.dart';

class StremioDetailState {
  const StremioDetailState({
    this.loading = false,
    this.error,
    this.meta,
    this.media,
    this.episodes = const [],
    this.linkedAnilistId,
    this.animeSuggestion,
  });

  final bool loading;
  final String? error;

  /// The meta the page shows (cast, runtime, rating, trailers, per-episode extras).
  final StremioMeta? meta;
  final MediaRecord? media;
  final List<MediaEpisodeRecord> episodes;

  /// The AniList id of a title known to be anime.
  final int? linkedAnilistId;

  /// A detected anime that is in the library as TV or a movie: offered as "Move to Anime".
  final AnimeIds? animeSuggestion;

  bool get isAnime => media?.kind == MediaKind.anime;

  StremioDetailState copyWith({
    bool? loading,
    Object? error = _keep,
    StremioMeta? meta,
    MediaRecord? media,
    List<MediaEpisodeRecord>? episodes,
    Object? linkedAnilistId = _keep,
    Object? animeSuggestion = _keep,
  }) => StremioDetailState(
    loading: loading ?? this.loading,
    error: identical(error, _keep) ? this.error : error as String?,
    meta: meta ?? this.meta,
    media: media ?? this.media,
    episodes: episodes ?? this.episodes,
    linkedAnilistId: identical(linkedAnilistId, _keep) ? this.linkedAnilistId : linkedAnilistId as int?,
    animeSuggestion: identical(animeSuggestion, _keep) ? this.animeSuggestion : animeSuggestion as AnimeIds?,
  );
}

const Object _keep = Object();

final stremioDetailProvider = NotifierProvider.autoDispose.family<StremioDetailNotifier, StremioDetailState, MediaTarget>(
  StremioDetailNotifier.new,
);

class StremioDetailNotifier extends Notifier<StremioDetailState> {
  StremioDetailNotifier(this.target);
  final MediaTarget target;

  @override
  StremioDetailState build() => const StremioDetailState();

  /// Loads the meta, stores the entry and its episodes, then checks for anime.
  Future<void> load() async {
    final ref0 = StremioRef.parse(target.url);
    if (ref0 == null) {
      state = state.copyWith(error: currentL10n().browseTitleLinkBroken);
      return;
    }
    state = state.copyWith(loading: true);
    final hub = ref.read(stremioHubProvider.notifier);
    final answer = await hub.metaAnswer(type: ref0.type, id: ref0.id);
    if (!ref.mounted) return;
    if (answer == null) {
      if (state.media == null || state.episodes.isEmpty) {
        state = state.copyWith(loading: false, error: hub.metaMissingText());
      } else {
        state = state.copyWith(loading: false);
      }
      return;
    }
    final meta = answer.meta;
    final key = answer.addonKey;
    final types = key == null ? null : ref.read(stremioAddonExtensionTypesProvider(key));
    final repo = ref.read(mediaRepositoryProvider);
    try {
      final result = StremioEntryStore.store(
        repo,
        meta,
        url: target.url,
        coverUrl: target.coverUrl,
        extensionTypes: types,
      );
      final id = result.media.id;
      state = state.copyWith(
        loading: false,
        error: null,
        meta: meta,
        media: result.media,
        episodes: id == null ? const [] : repo.episodesOf(id),
      );
    } catch (error) {
      state = state.copyWith(loading: false, meta: meta, error: '$error');
      return;
    }
    await detectAnime();
  }

  /// Re-reads the stored entry and its episodes (after the user marks something seen, for instance).
  void refresh() {
    final id = state.media?.id;
    if (id == null) return;
    final repo = ref.read(mediaRepositoryProvider);
    state = state.copyWith(media: repo.byId(id), episodes: repo.episodesOf(id));
  }

  /// The Stremio meta as the detection reads it.
  DetectTitle? get animeDetectTitle {
    final meta = state.meta;
    final imdb = meta?.imdbId;
    if (meta == null || imdb == null || !imdb.startsWith('tt')) return null;
    return DetectTitle(
      imdbId: imdb,
      isMovie: target.url.startsWith('movie/'),
      name: meta.name,
      year: AnimeDetect.year(meta.releaseInfo),
      genres: meta.genres,
      country: meta.country,
    );
  }

  Future<void> detectAnime() async {
    final media = state.media;
    final id = media?.id;
    if (id == null) return;
    final repo = ref.read(mediaRepositoryProvider);
    if (media!.kind == MediaKind.anime) {
      state = state.copyWith(linkedAnilistId: int.tryParse(repo.externalIds(id)['anilist'] ?? ''));
      return;
    }
    final title = animeDetectTitle;
    if (title == null) return;
    final found = (await ref.read(animeDetectStoreProvider).detect(title)).ids;
    if (!ref.mounted || found == null || state.media?.id != id) return;
    _receive(found);
  }

  /// A detected anime: stored as anime when it is not in the library yet, else offered as "Move to Anime".
  void _receive(AnimeIds ids) {
    final media = state.media;
    if (media == null || media.kind == MediaKind.anime) return;
    if (media.favorite) {
      state = state.copyWith(animeSuggestion: ids);
    } else {
      applyAnime(ids);
    }
  }

  /// Add to library on a Stremio title: the detection first (at most [AnimeOnAddPlan.wait]), so an anime is saved as
  /// anime; when it takes longer the title is added as it is and moved to Anime if the detection still finds it.
  Future<void> detectBeforeAdding() async {
    final title = animeDetectTitle;
    if (state.isAnime || title == null) return;
    final store = ref.read(animeDetectStoreProvider);
    switch (await store.planForAdding(title)) {
      case SaveAsAnime(:final ids):
        if (ref.mounted) applyAnime(ids);
      case SaveAsIs():
        break;
      case SaveAndRecheck():
        final id = state.media?.id;
        unawaited(
          store.detect(title).then((detection) {
            final ids = detection.ids;
            if (ids == null || !ref.mounted || state.media?.id != id || state.isAnime) return;
            applyAnime(ids);
          }),
        );
    }
  }

  /// "Move to Anime" on a title the library keeps as TV or a movie.
  void moveToAnime() {
    final ids = state.animeSuggestion;
    if (ids != null) applyAnime(ids);
  }

  void applyAnime(AnimeIds found) {
    final media = state.media;
    if (media == null) return;
    try {
      final saved = StremioAnimeLibrary.markAnime(
        ref.read(mediaRepositoryProvider),
        found,
        media,
        imdbId: state.meta?.imdbId ?? StremioLibrary.imdbIdFromUrl(target.url),
      );
      state = state.copyWith(media: saved, linkedAnilistId: found.anilistId, animeSuggestion: null);
    } catch (error) {
      state = state.copyWith(error: '$error');
    }
  }

  /// The anime sources are asked for the first season only: the IMDb id maps to the franchise's first AniList entry.
  bool asksAnimeSources(int? season) => state.isAnime && state.linkedAnilistId != null && (season ?? 1) <= 1;
}

/// Streams for one Stremio episode url, merged across add-ons; the remembered add-on's first.
Future<List<MediaStream>> stremioEpisodeStreams(
  StremioHubNotifier hub, {
  required String entryUrl,
  required String episodeUrl,
}) async {
  final ref = StremioRef.parse(episodeUrl);
  if (ref == null) return const [];
  final result = await hub.streams(type: ref.type, videoId: ref.id);
  final remembered = await hub.rememberedAddon(entryUrl);
  final streams = result.streams;
  if (remembered == null) return streams;
  return [...streams.where((s) => s.label == remembered), ...streams.where((s) => s.label != remembered)];
}

/// What a title's episode is remembered under in the live stream lookup (Where to watch and Play share it).
String stremioLookupKey(String entryUrl, StremioRef? ref) => '$entryUrl|${ref == null ? '' : '${ref.type}/${ref.id}'}';

/// One provider's job in a title's live stream list: an add-on (the stream picker runs the jobs and shows a row per
/// provider with its own spinner, Timed out and Retry).
class StremioProviderJob {
  const StremioProviderJob({required this.id, required this.name, this.timeout, required this.run});
  final String id;
  final String name;

  /// How long the live list lets this add-on take; null = the lookup's own.
  final Duration? timeout;
  final Future<StremioStreamResult> Function() run;
}

/// The add-on jobs for a Movies & TV episode or movie (a Stremio video id).
///
/// An anime switched to a CloudStream extension ("Watching from", [chosenKey]) asks that extension first.
Future<List<StremioProviderJob>> stremioProviderJobs(
  StremioHubNotifier hub,
  StremioRef ref, {
  String? chosenKey,
  StremioRef? shared,
}) async {
  await hub.start();
  // An engine title (`cs3:…`) is also asked of every other add-on, under its IMDb [shared] id (iOS `StreamJobs.stremio`).
  final answering = [...hub.streamAddons(type: ref.type, videoId: ref.id)];
  final asked = <String, StremioRef>{};
  if (shared != null) {
    for (final addon in hub.streamAddons(type: shared.type, videoId: shared.id)) {
      if (answering.any((a) => a.manifestUrl == addon.manifestUrl)) continue;
      answering.add(addon);
      asked[addon.manifestUrl] = shared;
    }
  }
  return [
    for (final addon in hub.chosenFirst(answering, chosenKey))
      StremioProviderJob(
        id: addon.manifestUrl,
        name: addon.name,
        timeout: hub.lookupTimeout(addon),
        run: () {
          final ask = asked[addon.manifestUrl] ?? ref;
          return hub.streamsFrom(addon, type: ask.type, videoId: ask.id);
        },
      ),
  ];
}
