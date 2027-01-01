/// The state behind a title page: the stored entry and its episodes, the source's fresh detail, the show info and
/// the page's own choices (port of `MediaDetailModel` and its Show and Seasons extensions).
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/backup/backup_export.dart' show stremioSourceId;
import '../../../data/db/media_records.dart';
import '../../../data/db/providers.dart';
import '../../../data/settings/settings_providers.dart';
import '../../../sources/media/media_providers.dart';
import '../../../domain/media/media.dart';
import '../../../sources/media/media_errors.dart' show ChallengeRequired;
import '../../../sources/media/media_models.dart';
import '../catalog/catalog_providers.dart' show aniListClientProvider;
import '../catalog/media_store.dart';
import '../../settings/settings_keys.dart' show AppSettingKeys;
import '../../stremio/core/stremio_models.dart' show StremioRef;
import '../../stremio/data/stremio_entry_store.dart' show StremioEntryStore;
import '../../stremio/core/stremio_anime_kind.dart';
import '../../stremio/data/stremio_hub.dart' show stremioAddonExtensionTypesProvider, stremioHubProvider;
import '../media_target.dart';
import '../show/anilist_show.dart';
import '../show/episode_extras.dart';
import '../show/show_info.dart';
import '../show/show_tabs.dart';
import '../show/tmdb_client.dart';
import 'anilist_title.dart';
import 'episode_display.dart';
import 'media_playback.dart';
import '../../../l10n/l10n.dart';

/// The Stremio add-on source's id: entries of Movies & TV that come from add-ons rather than a script.
bool isStremioSource(int sourceId) => sourceId == stremioSourceId;

class MediaDetailState {
  const MediaDetailState({
    this.media,
    this.detail,
    this.episodes = const [],
    this.loading = false,
    this.error,
    this.season,
    this.kind = StreamKind.sub,
    this.info,
    this.infoLoading = false,
    this.sourceExtras = const {},
    this.baseUrl,
    this.opaqueIds = false,
    this.query = '',
    this.selecting = false,
    this.selected = const {},
    this.similar,
    this.similarLoading = false,
    this.sourceName,
    this.challenge,
    this.originUrl,
  });

  final MediaRecord? media;
  final MediaDetail? detail;
  final List<MediaEpisodeRecord> episodes;
  final bool loading;
  final String? error;

  /// The season whose episodes show; null = the first (or all when there is one).
  final double? season;
  final StreamKind kind;
  final ShowInfo? info;
  final bool infoLoading;
  final Map<String, EpisodeExtra> sourceExtras;
  final String? baseUrl;

  /// The source's ids are not paths of its site ([MediaSourceHost.opaqueIds]).
  final bool opaqueIds;
  final String query;
  final bool selecting;
  final Set<int> selected;
  final List<ShowSimilarTitle>? similar;
  final bool similarLoading;
  final String? sourceName;

  /// A Cloudflare check the source hit (iOS `MediaDetailModel.challenge`): the page opens it in the WebView and loads
  /// again once it closes.
  final ChallengeRequired? challenge;

  /// The add-on (manifest URL) a Movies & TV or anime title was opened from: Where to watch lists it first (iOS
  /// `stremioOriginURL`).
  final String? originUrl;

  static const _keep = Object();

  MediaDetailState copyWith({
    Object? media = _keep,
    Object? detail = _keep,
    List<MediaEpisodeRecord>? episodes,
    bool? loading,
    Object? error = _keep,
    Object? season = _keep,
    StreamKind? kind,
    Object? info = _keep,
    bool? infoLoading,
    Map<String, EpisodeExtra>? sourceExtras,
    String? baseUrl,
    bool? opaqueIds,
    String? query,
    bool? selecting,
    Set<int>? selected,
    Object? similar = _keep,
    bool? similarLoading,
    String? sourceName,
    Object? challenge = _keep,
    String? originUrl,
  }) =>
      MediaDetailState(
        media: identical(media, _keep) ? this.media : media as MediaRecord?,
        detail: identical(detail, _keep) ? this.detail : detail as MediaDetail?,
        episodes: episodes ?? this.episodes,
        loading: loading ?? this.loading,
        error: identical(error, _keep) ? this.error : error as String?,
        season: identical(season, _keep) ? this.season : season as double?,
        kind: kind ?? this.kind,
        info: identical(info, _keep) ? this.info : info as ShowInfo?,
        infoLoading: infoLoading ?? this.infoLoading,
        sourceExtras: sourceExtras ?? this.sourceExtras,
        baseUrl: baseUrl ?? this.baseUrl,
        opaqueIds: opaqueIds ?? this.opaqueIds,
        query: query ?? this.query,
        selecting: selecting ?? this.selecting,
        selected: selected ?? this.selected,
        similar: identical(similar, _keep) ? this.similar : similar as List<ShowSimilarTitle>?,
        similarLoading: similarLoading ?? this.similarLoading,
        sourceName: sourceName ?? this.sourceName,
        challenge: identical(challenge, _keep) ? this.challenge : challenge as ChallengeRequired?,
        originUrl: originUrl ?? this.originUrl,
      );
}

final mediaDetailProvider = NotifierProvider.family<MediaDetailModel, MediaDetailState, MediaTarget>(
  MediaDetailModel.new,
);

final showInfoStoreProvider = Provider<ShowInfoStore>(
  (ref) => ShowInfoStore(http: ref.watch(showHttpProvider), tmdb: ref.watch(tmdbClientProvider)),
);

class MediaDetailModel extends Notifier<MediaDetailState> {
  MediaDetailModel(this.target);

  final MediaTarget target;

  @override
  MediaDetailState build() {
    final stored = ref.read(mediaRepositoryProvider).bySource(target.sourceId, target.url);
    final episodes = stored?.id == null ? const <MediaEpisodeRecord>[] : ref.read(mediaRepositoryProvider).episodesOf(stored!.id!);
    final preferred = ref.read(settingsStoreProvider).value?.get(preferredKindKey);
    Future.microtask(load);
    return MediaDetailState(
      media: stored,
      episodes: episodes,
      kind: preferred == 2 ? StreamKind.dub : StreamKind.sub,
      loading: true,
    );
  }

  // MARK: Derived

  MediaRecord? get media => state.media;
  String get title => media?.title ?? state.detail?.title ?? target.title;
  String? get coverUrl => media?.thumbnailUrl ?? state.detail?.item.cover ?? target.coverUrl;
  String? get backdropUrl => media?.backgroundUrl ?? coverUrl;
  bool get inLibrary => media?.favorite ?? false;
  bool get isStremio => isStremioSource(target.sourceId);

  /// An anime opened from AniList's catalog (`anime/<id>`): its streams come from every matching source.
  bool get isAniList => AniListTitle.isAniList(target.sourceId);

  MediaKind get mediaKind => media?.kind ?? (isStremio ? (target.url.startsWith('movie/') ? MediaKind.movie : MediaKind.tv) : target.kind);

  bool get isAnime => mediaKind == MediaKind.anime;

  ShowKind get showKind => ShowKind.of(
        mediaKind,
        aniListFormat: state.info?.anilist?.format,
        episodeCount: state.episodes.length,
      );

  String? get description => state.detail?.description ?? media?.description;

  List<String> get genres {
    final fromDetail = state.detail?.item.genres ?? const [];
    final own = fromDetail.isEmpty ? media?.genres ?? const [] : fromDetail;
    return state.info?.anilist?.genres.isNotEmpty == true
        ? state.info!.anilist!.genres
        : (own.isNotEmpty ? own : state.info?.cinemeta?.genres ?? const []);
  }

  List<double> get seasons => ShowSeasons.ordered(state.episodes.map((e) => e.seasonNumber));

  Map<double, int> get seasonEpisodeCounts => ShowSeasons.episodeCounts(state.episodes.map((e) => e.seasonNumber));

  double? get shownSeason {
    final all = seasons;
    if (all.isEmpty) return null;
    final picked = state.season;
    if (picked != null && all.contains(picked)) return picked;
    // Open on the season being watched, else the first.
    final resume = ResumeLogic.resumeEpisode(state.episodes);
    if (resume != null && all.contains(resume.seasonNumber)) return resume.seasonNumber;
    return all.first;
  }

  static String seasonTitle(double season, L10n l10n) => season == 0 ? l10n.mediaSpecials : l10n.mediaSeasonNumber(MediaTimeText.number(season));

  String seasonName(double season, L10n l10n) => state.info?.tmdb?.seasonArt[season.toInt()]?.name ?? seasonTitle(season, l10n);

  /// Sub and dub counts both present on the source's detail.
  bool get hasSubAndDub => (state.detail?.item.dubCount ?? 0) > 0 && (state.detail?.item.subCount ?? 0) > 0;

  bool get showsSubDub => isAnime && hasSubAndDub;

  MediaEpisodeRecord? get lastWatched => ResumeLogic.lastWatched(state.episodes);

  MediaEpisodeRecord? get resumeEpisode => ResumeLogic.resumeEpisode(state.episodes);

  String playLabel(L10n l10n) => ResumeLogic.playLabel(state.episodes, l10n, isMovie: showKind.usesMovieLayout);

  /// The movie's (or anime film's) single episode.
  MediaEpisodeRecord? get movieEpisode => state.episodes.firstOrNull;

  /// "Play", "Resume · 52m left", "Play · Watched".
  String moviePlayTitle(L10n l10n) {
    final e = movieEpisode;
    if (e == null) return l10n.mediaPlay;
    if (e.seen) return l10n.mediaPlayWatched;
    if (e.positionMs > 0) {
      final left = e.durationMs > e.positionMs ? MediaCountdown.leftText(e.durationMs - e.positionMs) : null;
      return left == null ? l10n.mediaResume : l10n.mediaResumeTimeLeft(left);
    }
    return l10n.mediaPlay;
  }

  double get movieProgress {
    final e = movieEpisode;
    return e == null || e.seen || e.durationMs <= 0 ? 0 : e.positionMs / e.durationMs;
  }

  /// The play button's progress for a series: the resume episode's.
  double get resumeProgress {
    final e = resumeEpisode;
    return e == null || e.seen || e.durationMs <= 0 ? 0 : (e.positionMs / e.durationMs).clamp(0, 1).toDouble();
  }

  CinemetaMeta? get cinemeta => state.info?.cinemeta;
  TmdbDetails? get tmdb => state.info?.tmdb;
  AniListShow? get anilist => state.info?.anilist;

  /// The source's year, AniList's, then Cinemeta's / TMDB's (iOS `year`).
  String? get year => ShowFacts.year(
        anilist: anilist?.seasonYear ?? anilist?.startDate?.year,
        source: state.detail?.item.year,
        stored: media?.year,
        tmdb: tmdb?.firstYear,
        releaseInfo: cinemeta?.releaseInfo,
      );

  /// The source's poster, else AniList's cover, else the meta's (iOS `posterURL`).
  String? get posterUrl => coverUrl ?? anilist?.cover ?? cinemeta?.poster;

  /// The art behind the header, blurred for every kind (iOS `hero`): the wide art (AniList's banner, the backdrop)
  /// when there is one, else the poster.
  String? get heroUrl => anilist?.banner ?? cinemeta?.background ?? media?.backgroundUrl ?? posterUrl;

  /// The movie header's facts (iOS `movieFactsList`).
  List<ShowFact> get movieFacts => ShowFacts.movieList(
        year: year,
        certification: tmdb?.certification,
        runtimeMinutes: tmdb?.runtimeMinutes ?? anilist?.durationMinutes ?? ShowFacts.minutes(cinemeta?.runtime),
        maker: isAnime ? (anilist?.studios.firstOrNull ?? state.detail?.studios.firstOrNull) : cinemeta?.directors.firstOrNull,
        anime: isAnime,
      );

  /// The TV header's facts (iOS `facts`, not anime): TMDB's counts and status, else the stored ones.
  List<ShowFact> get tvFacts {
    final seasonCount = {for (final e in state.episodes) if (e.seasonNumber > 0) e.seasonNumber}.length;
    final status = tmdb?.status;
    final ended = status == 'Ended' || status == 'Canceled';
    return ShowFacts.tv(
      years: ShowFacts.years(cinemeta?.releaseInfo, first: tmdb?.firstYear, last: tmdb?.lastYear, ended: ended) ?? year,
      certification: tmdb?.certification,
      seasons: tmdb?.seasons ?? (seasonCount > 0 ? seasonCount : null),
      episodes: tmdb?.episodes ?? (state.episodes.isEmpty ? null : state.episodes.length),
      status: status ?? state.detail?.status,
      network: tmdb?.networks.firstOrNull ?? state.detail?.studios.firstOrNull,
      runtimeMinutes: tmdb?.runtimeMinutes ?? ShowFacts.minutes(cinemeta?.runtime),
    );
  }

  /// The anime header's facts (iOS `facts`), after [seasonHeader] ("Season 2 of 3") when the franchise row shows.
  List<ShowFact> animeFacts({String? seasonHeader}) => [
        if (seasonHeader != null) ShowFact(ShowFactIcon.season, seasonHeader),
        ...ShowFacts.anime(
          year: year,
          format: AniListShowClient.humanize(anilist?.format) ?? state.detail?.item.type,
          episodes: anilist?.episodes ?? (state.episodes.isEmpty ? null : state.episodes.length),
          status: anilist?.status ?? state.detail?.status,
          studio: anilist?.studios.firstOrNull ?? state.detail?.studios.firstOrNull,
        ),
      ];

  /// The title's page: IMDb for Stremio items (else Stremio's web page), otherwise the source's page (iOS `webURL`).
  String? webUrl(String Function(String entryUrl) stremioWebUrl) {
    if (isStremio) return stremioWebUrl(target.url);
    final url = target.url;
    // A Seanime provider's ids are its own keys (`ani:1|...`), not paths of its site: only a link has a page.
    if (state.opaqueIds) return url.startsWith('https://') || url.startsWith('http://') ? url : null;
    if (Uri.tryParse(url)?.hasScheme ?? false) return url;
    var base = state.baseUrl;
    if (base == null || base.isEmpty) return null;
    while (base!.endsWith('/')) {
      base = base.substring(0, base.length - 1);
    }
    return base + (url.startsWith('/') ? '' : '/') + url;
  }

  /// The source's trailer (Stremio / Cinemeta `trailers`), else TMDB's official one. YouTube.
  String? get trailerUrl {
    final key = cinemeta?.trailers.firstOrNull ?? tmdb?.trailerKey;
    return key == null ? null : 'https://www.youtube.com/watch?v=$key';
  }

  bool get hasCast => isAnime ? (anilist?.characters.isNotEmpty ?? false) : ((tmdb?.cast.isNotEmpty ?? false) || (cinemeta?.cast.isNotEmpty ?? false));

  /// Settings › Library › Suggestions with Recommended on: an anime page gets the Suggestions tab.
  bool get showsSuggestions =>
      ref.read(boolSettingProvider(AppSettingKeys.suggestions)) && ref.read(boolSettingProvider(AppSettingKeys.suggestionsRecommended));

  /// The tabs in order; one with nothing to show is left out.
  List<String> get tabs {
    final kind = showKind;
    return [
      if (!kind.usesMovieLayout) 'Episodes',
      if (!kind.isAnime) 'More like this',
      if (kind.isAnime && showsSuggestions) 'Suggestions',
      if (hasCast) 'Cast',
      if (kind.isAnime && (state.info?.relations.isNotEmpty ?? false)) 'Relations',
      'Details',
    ];
  }

  /// The picked season's episodes with the source's, ani.zip's and Cinemeta's extras filled in.
  List<ShowEpisode> get decoratedEpisodes {
    final season = shownSeason;
    final info = state.info;
    final cinemetaVideos = info?.cinemeta?.videos ?? const <(int, int), EpisodeExtra>{};
    final rows = <ShowEpisode>[];
    for (final e in state.episodes) {
      if (season != null && e.seasonNumber != season) continue;
      final extra = EpisodeExtras.merged(
        url: e.url,
        number: e.episodeNumber,
        season: e.seasonNumber,
        source: state.sourceExtras,
        aniZip: info?.episodeExtras ?? const {},
        cinemeta: cinemetaVideos,
      );
      final own = e.name.trim();
      final generic = own.isEmpty || ShowEpisode.isGenericTitle(own);
      rows.add(ShowEpisode(
        record: e,
        title: generic ? extra?.title ?? own : own,
        still: e.previewUrl ?? extra?.image,
        durationMs: e.durationMs > 0 ? e.durationMs : (extra?.runtimeMinutes ?? 0) * 60000,
        airDate: extra?.airDate,
        rating: extra?.rating,
      ));
    }
    return rows;
  }

  String get displayKey => '${target.sourceId}|${target.url}';

  // MARK: Loading

  /// The page took the [MediaDetailState.challenge] to show it (the sheet's binding going back to nil on iOS).
  void clearChallenge() => state = state.copyWith(challenge: null);

  Future<void> load() async {
    if (isStremio) {
      await _loadStremio();
      return;
    }
    if (isAniList) {
      await _loadAniList();
      return;
    }
    final host = await ref.read(mediaHostProvider(target.sourceId).future);
    if (!ref.mounted) return;
    if (host == null) {
      state = state.copyWith(
        loading: false,
        error: state.media == null ? currentL10n().mediaSourceNotInstalled : null,
      );
      return;
    }
    final installed = ref.read(installedSourceNameProvider(target.sourceId));
    state = state.copyWith(
      loading: true,
      baseUrl: host.description.info.baseUrl,
      opaqueIds: host.opaqueIds,
      sourceName: installed,
    );
    try {
      final (fresh, list) = await MediaStore.fetch(host, target.url);
      if (!ref.mounted) return;
      final extras = <String, EpisodeExtra>{
        for (final e in list)
          if (!EpisodeExtras.fromSource(e).isEmpty) e.url: EpisodeExtras.fromSource(e),
      };
      state = state.copyWith(detail: fresh, sourceExtras: extras);
      _store(fresh, list);
      state = state.copyWith(error: null, loading: false);
      unawaited(loadInfo());
    } on ChallengeRequired catch (challenge) {
      // iOS `catch let challenge as ChallengeRequired`: no error, the check opens instead.
      if (!ref.mounted) return;
      state = state.copyWith(loading: false, challenge: challenge);
    } on Object catch (e) {
      if (!ref.mounted) return;
      state = state.copyWith(
        loading: false,
        error: state.media == null || state.episodes.isEmpty ? e.toString() : null,
      );
      unawaited(loadInfo());
    }
  }

  /// An AniList-backed page (iOS `loadAniList`): AniList's entry and ani.zip's episode titles, stored like a source's
  /// detail; the banner becomes the stored backdrop.
  Future<void> _loadAniList() async {
    final id = AniListTitle.idOf(target.url);
    if (id == null) {
      state = state.copyWith(loading: false, error: "This title's link is broken.");
      return;
    }
    state = state.copyWith(loading: true, baseUrl: AniListTitle.baseUrl, sourceName: AniListTitle.name);
    try {
      final entry = await ref.read(aniListClientProvider).media(id);
      if (!ref.mounted) return;
      if (entry == null) {
        state = state.copyWith(loading: false, error: state.media == null ? "AniList doesn't have this title." : null);
        return;
      }
      final extras = await AniZipClient.episodes(ref.read(showHttpProvider), anilistId: id);
      if (!ref.mounted) return;
      final english = ref.read(settingsStoreProvider).value?.get(AppSettingKeys.englishTitles) ?? false;
      final fresh = AniListTitle.detail(entry, extras: extras, english: english);
      state = state.copyWith(detail: fresh);
      _store(fresh, fresh.episodes);
      final saved = state.media;
      if (saved != null && saved.backgroundUrl == null && entry.banner != null) {
        state = state.copyWith(media: ref.read(mediaRepositoryProvider).save(saved.copyWith(backgroundUrl: entry.banner)));
      }
      state = state.copyWith(error: null, loading: false);
    } on Object catch (e) {
      if (!ref.mounted) return;
      state = state.copyWith(
        loading: false,
        error: state.media == null || state.episodes.isEmpty ? e.toString() : null,
      );
    }
    unawaited(loadInfo());
  }

  void _store(MediaDetail fresh, List<MediaEpisode> list) {
    final repo = ref.read(mediaRepositoryProvider);
    final result = MediaStore.store(repo, fresh, list, target);
    final id = result.media.id;
    state = state.copyWith(media: result.media, episodes: id == null ? null : repo.episodesOf(id));
  }

  Future<void> _loadStremio() async {
    final imdb = _stremioImdb(target.url);
    final movie = target.url.startsWith('movie/');
    if (imdb == null) {
      // Not an IMDb title (a Yorin server's CloudStream extension `cs3:<name>:...`, Kitsu, an add-on's own ids):
      // the add-on that serves it gives its meta and episodes (iOS `StremioDetail.load`).
      await _loadStremioAddonMeta();
      return;
    }
    final info = await ref.read(showInfoStoreProvider).tv(imdbId: imdb, movie: movie);
    if (!ref.mounted) return;
    final meta = info.cinemeta;
    if (meta == null) {
      state = state.copyWith(
        loading: false,
        error: state.media == null || state.episodes.isEmpty ? currentL10n().mediaNoAddonShowInfo : null,
      );
      return;
    }
    final repo = ref.read(mediaRepositoryProvider);
    // An anime by its genres saves as anime (iOS `StremioEntryStore.store`, `StremioAnimeKind`).
    final kind = StremioAnimeKind.isAnime(id: imdb, genres: meta.genres)
        ? MediaKind.anime
        : (movie ? MediaKind.movie : MediaKind.tv);
    var record = repo.networkToLocal(MediaRecord(
      kind: kind,
      sourceId: target.sourceId,
      url: target.url,
      title: meta.name ?? target.title,
      thumbnailUrl: meta.poster ?? target.coverUrl,
    ));
    record = repo.save(record.copyWith(
      kind: record.kind == MediaKind.anime ? MediaKind.anime : kind,
      title: meta.name ?? record.title,
      description: meta.description ?? record.description,
      genre: meta.genres.isEmpty ? record.genre : meta.genres.join(', '),
      thumbnailUrl: meta.poster ?? record.thumbnailUrl,
      backgroundUrl: meta.background ?? record.backgroundUrl,
      initialized: true,
    ));
    final id = record.id;
    if (id != null) {
      repo.setExternalIds(id, {
        MediaExternalProvider.imdb: imdb,
        if (meta.tmdbId != null) MediaExternalProvider.tmdb: '${meta.tmdbId}',
      });
      repo.syncEpisodes(_stremioEpisodes(id, imdb, movie, meta), id);
    }
    state = state.copyWith(
      media: record,
      episodes: id == null ? null : repo.episodesOf(id),
      info: info,
      loading: false,
      error: null,
    );
    unawaited(_loadSimilar(info));
  }

  /// A Stremio title whose id is not IMDb's: the first meta add-on that answers fills the entry and its episodes, whose
  /// ids its stream add-ons answer.
  Future<void> _loadStremioAddonMeta() async {
    final stremioRef = StremioRef.parse(target.url);
    if (stremioRef == null) {
      state = state.copyWith(loading: false, error: "This title's link is broken.");
      return;
    }
    state = state.copyWith(loading: true);
    final hub = ref.read(stremioHubProvider.notifier);
    final answer = await hub.metaAnswer(type: stremioRef.type, id: stremioRef.id);
    if (!ref.mounted) return;
    if (answer == null) {
      state = state.copyWith(
        loading: false,
        error: state.media == null || state.episodes.isEmpty ? hub.metaMissingText() : null,
      );
      return;
    }
    final meta = answer.meta;
    final key = answer.addonKey;
    final types = key == null ? null : ref.read(stremioAddonExtensionTypesProvider(key));
    final repo = ref.read(mediaRepositoryProvider);
    final result = StremioEntryStore.store(repo, meta, url: target.url, coverUrl: target.coverUrl, extensionTypes: types);
    final id = result.media.id;
    final origin = key == null ? null : ref.read(stremioHubProvider).addons.where((a) => a.key == key).firstOrNull;
    state = state.copyWith(
      media: result.media,
      episodes: id == null ? null : repo.episodesOf(id),
      loading: false,
      error: null,
      originUrl: origin?.ref.manifestUrl,
    );
  }

  /// A movie has one episode; a series has one per Cinemeta video, `series/<imdb>:<season>:<episode>`.
  static List<MediaEpisodeRecord> _stremioEpisodes(int mediaId, String imdb, bool movie, CinemetaMeta meta) {
    if (movie) {
      return [MediaEpisodeRecord(mediaId: mediaId, url: 'movie/$imdb', name: meta.name ?? 'Movie', episodeNumber: 1)];
    }
    final keys = meta.videos.keys.toList()..sort((a, b) => a.$1 != b.$1 ? a.$1.compareTo(b.$1) : a.$2.compareTo(b.$2));
    return [
      for (var i = 0; i < keys.length; i++)
        MediaEpisodeRecord(
          mediaId: mediaId,
          url: 'series/$imdb:${keys[i].$1}:${keys[i].$2}',
          name: meta.videos[keys[i]]?.title ?? 'Episode ${keys[i].$2}',
          episodeNumber: keys[i].$2.toDouble(),
          seasonNumber: keys[i].$1.toDouble(),
          sourceOrder: i,
          previewUrl: meta.videos[keys[i]]?.image,
        ),
    ];
  }

  static String? _stremioImdb(String url) {
    final id = url.contains('/') ? url.substring(url.indexOf('/') + 1) : url;
    final m = RegExp(r'^tt\d+').firstMatch(id);
    return m?.group(0);
  }

  Future<void> loadInfo() async {
    if (state.info != null && state.info!.anilist != null) return;
    state = state.copyWith(infoLoading: true);
    final store = ref.read(showInfoStoreProvider);
    final repo = ref.read(mediaRepositoryProvider);
    final ids = media?.id == null ? const <String, String>{} : repo.externalIds(media!.id!);
    ShowInfo? info;
    try {
      if (isAnime) {
        info = await store.anime(
          anilistId: int.tryParse(ids[MediaExternalProvider.anilist] ?? '') ?? state.detail?.anilistId ?? target.anilistId,
          malId: int.tryParse(ids[MediaExternalProvider.mal] ?? '') ?? state.detail?.malId,
          title: title,
        );
      } else {
        final imdb = ids[MediaExternalProvider.imdb] ?? (state.detail == null ? null : CinemetaMeta.imdbIdOf(state.detail!));
        if (imdb != null) info = await store.tv(imdbId: imdb, movie: mediaKind == MediaKind.movie);
      }
    } on Object {
      info = null;
    }
    if (!ref.mounted) return;
    state = state.copyWith(info: info ?? state.info, infoLoading: false);
    if (info != null && !isAnime) unawaited(_loadSimilar(info));
  }

  Future<void> _loadSimilar(ShowInfo info) async {
    if (state.similar != null) return;
    state = state.copyWith(similarLoading: true);
    final recs = info.tmdb?.recommendations ?? const [];
    if (!ref.mounted) return;
    state = state.copyWith(similar: [for (final r in recs) similarFromTmdb(r)], similarLoading: false);
  }

  // MARK: Actions

  Future<void> refresh() => load();

  /// After "Match with AniList" stored the link: the show info again, from the new entry (iOS `linkAniList`).
  Future<void> relinkAniList() async {
    state = state.copyWith(info: null);
    await loadInfo();
  }

  void toggleLibrary() {
    final id = media?.id;
    if (id == null) return;
    final repo = ref.read(mediaRepositoryProvider);
    repo.setFavorite(id, !inLibrary);
    state = state.copyWith(media: repo.byId(id));
  }

  void setSeen(List<int> ids, bool seen) {
    final repo = ref.read(mediaRepositoryProvider);
    repo.setSeen(ids, seen);
    reloadEpisodes();
  }

  void markPreviousSeen(MediaEpisodeRecord episode) {
    final index = state.episodes.indexWhere((e) => e.id == episode.id);
    if (index <= 0) return;
    setSeen([for (final e in state.episodes.take(index)) ?e.id], true);
  }

  void reloadEpisodes() {
    final id = media?.id;
    if (id == null) return;
    state = state.copyWith(episodes: ref.read(mediaRepositoryProvider).episodesOf(id));
  }

  void chooseKind(StreamKind kind) {
    if (kind != StreamKind.sub && kind != StreamKind.dub) return;
    state = state.copyWith(kind: kind);
  }

  void pickSeason(double season) => state = state.copyWith(season: season);

  void setQuery(String query) => state = state.copyWith(query: query);

  void startSelecting() => state = state.copyWith(selecting: true, selected: const {});

  void stopSelecting() => state = state.copyWith(selecting: false, selected: const {});

  void toggleSelected(int id) {
    final next = {...state.selected};
    if (!next.remove(id)) next.add(id);
    state = state.copyWith(selected: next);
  }

  void selectAll(Iterable<int> ids) => state = state.copyWith(selected: {...ids});
}

/// The name of an installed media source, for "Watching from".
final installedSourceNameProvider = Provider.family<String?, int>((ref, sourceId) {
  // Resolved lazily from the manager's list; null until it loads.
  return ref.watch(_installedNamesProvider)[sourceId];
});

final _installedNamesProvider = Provider<Map<int, String>>((ref) {
  final list = ref.watch(_installedListProvider).value ?? const [];
  return {for (final s in list) s.id: s.entry.name};
});

final _installedListProvider = installedMediaSourcesProvider;
