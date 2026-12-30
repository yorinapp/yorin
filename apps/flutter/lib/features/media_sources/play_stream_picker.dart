/// Play's full "Where to watch" (iOS `MediaSourcePicker` from `MediaDetailModel.play`): a Movies & TV title lists its
/// stream add-ons and plugins live; any other title lists its own source with the streams Play already found. The app
/// installs it as `playStreamPickerProvider`.
library;

import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/backup/backup_export.dart' show stremioSourceId;
import '../../data/db/media_records.dart';
import '../../domain/media/media.dart' hide PluginStreamOrder, StreamProvider;
import '../../sources/media/media_providers.dart';
import '../media_providers/nuvio_plugins.dart';
import '../media_providers/providers.dart';
import '../media_show/detail/media_playback.dart';
import '../media_show/detail/media_source_switcher.dart';
import '../stremio/core/anime_stremio.dart' show AnimeStremio;
import '../stremio/core/stremio_library.dart' show StremioLibrary;
import '../stremio/data/watch_extensions.dart' show matchOnExtension;
import '../stremio/core/stremio_models.dart' show StremioRef;
import '../stremio/data/stremio_detail.dart';
import '../stremio/data/stremio_hub.dart';
import '../details/download_source_memory.dart';
import '../media_show/catalog/catalog_matcher.dart' show CatalogMatch;
import '../../data/settings/settings_providers.dart' show settingsStoreProvider;
import '../media_show/detail/anilist_title.dart' show AniListTitle;
import '../../data/db/providers.dart' show mediaRepositoryProvider;
import '../../sources/media/media_models.dart';
import '../../sources/media/media_source_host.dart';
import '../../sources/media/media_source_manager.dart' show InstalledMediaSource;
import '../media_show/show/show_info.dart' show ShowKind;
import 'anime_entry_picker.dart';
import 'anime_where_to_watch.dart';
import 'media_source_picker.dart';
import '../../player/player_settings.dart' show playerSettingsProvider;
import 'play_quick_start.dart';
import 'stremio_stream_picker.dart' show StreamPickerPurpose;
import 'engine_title_ids.dart';
import 'stream_jobs.dart';
import 'stream_lookup.dart';
import '../../l10n/l10n.dart';
import '../../app/tv/is_television.dart' show isTelevisionProvider;
import '../tv/tv_other_sources.dart';
import '../tv/tv_sources_picker.dart';

Future<List<MediaStream>?> showPlayStreamPicker(
  BuildContext context,
  WidgetRef ref, {
  required MediaRecord media,
  required MediaEpisodeRecord episode,
  required List<RankedStream> ranked,
  StreamKind? kind,
  bool download = false,
  PlayQuickStart? quickStart,
  PlayExtras extras = const PlayExtras(),
}) async {
  final l10n = context.l10n;
  final purpose = download ? StreamPickerPurpose.download : StreamPickerPurpose.play;
  final completer = Completer<List<MediaStream>?>();
  final isMovie = media.kind == MediaKind.movie;
  final number = episode.episodeNumber;
  final numberText = number == number.roundToDouble() ? '${number.toInt()}' : '$number';
  final pickerEpisode = PickerEpisode(
    id: episode.id ?? -1,
    shortLabel: 'E$numberText',
    // iOS `PlaybackEpisode.numberLabel`: "E3" ("Where to watch E3", "has no E3 here").
    numberLabel: 'E$numberText',
    season: episode.seasonNumber > 0 ? episode.seasonNumber.toInt() : null,
    number: number,
  );

  StremioListConfig? stremio;
  var sources = const <PickerSource>[];
  if (media.sourceId == stremioSourceId) {
    final stremioRef = StremioRef.parse(episode.url);
    if (stremioRef != null) {
      final hub = ref.read(stremioHubProvider.notifier);
      stremio = StremioListConfig(
        title: media.title,
        entryUrl: media.url,
        // Play and Where to watch share one lookup (iOS `stremioLookupKey`).
        lookupKey: stremioLookupKey(media.url, stremioRef),
        jobs: () => _stremioJobs(ref, hub, stremioRef, media: media, episode: episode),
        torrentEpisode: isMovie || episode.seasonNumber <= 0
            ? null
            : (season: episode.seasonNumber.toInt(), number: number.toInt()),
        originId: extras.originUrl,
      );
    }
  }
  final isAnime = media.kind == MediaKind.anime;
  final isStremio = media.sourceId == stremioSourceId;
  // The sources still loading after launch (every script starts first) would leave Where to watch with none.
  List<InstalledMediaSource> installed;
  try {
    installed = await ref.read(installedMediaSourcesProvider.future);
  } on Object {
    installed = const [];
  }
  if (!context.mounted) return null;
  final read = ref.read;
  final repository = ref.read(mediaRepositoryProvider);
  final mediaId = media.id;
  final ids = mediaId == null ? const <String, String>{} : repository.externalIds(mediaId);
  // iOS `currentAniListID`: the page's (the source's, the season row's or the info lookup's), else the AniList-backed
  // page's own id, else the linked or stored one.
  final anilistId = extras.aniListId ??
      (AniListTitle.isAniList(media.sourceId) ? AniListTitle.idOf(media.url) : int.tryParse(ids['anilist'] ?? ''));
  // iOS `app.media.sources(for: mode)`: the installed sources serving the title's mode.
  final ofMode = [
    for (final s in installed)
      if (isAnime ? _serves(s, 'anime') : (_serves(s, 'movie') || _serves(s, 'tv'))) s,
  ];
  PickerSource pickerSource(InstalledMediaSource s, String? caption) => PickerSource(
        id: s.id,
        name: s.entry.name,
        isVerified: s.isVerified,
        caption: caption,
        kind: s.description.format == 'aniyomi' ? WatchSourceKind.aniyomi : WatchSourceKind.extensionSource,
        iconUrl: WatchSourceInfo.icon([s.entry.iconUrl?.toString()]),
      );
  var animeSources = const <PickerSource>[];
  if (stremio == null) {
    // The installed sources of the title's mode, current first (iOS `sourcesList`).
    sources = [
      for (final s in ofMode)
        if (s.id == media.sourceId) pickerSource(s, l10n.mediaCurrentSource),
      for (final s in ofMode)
        if (s.id != media.sourceId) pickerSource(s, isAnime ? l10n.mediaMatchedThroughAniList : l10n.mediaSearchesForTitle),
    ];
    if (sources.isEmpty && !AniListTitle.isAniList(media.sourceId)) {
      sources = [PickerSource(id: media.sourceId, name: l10n.mediaThisSourceName, caption: l10n.mediaCurrentSource)];
    }
  } else if (isAnime && anilistId != null && (pickerEpisode.season ?? 1) <= 1 && !download) {
    // A Stremio anime (iOS `asksAnimeSources`): the anime sources matched through AniList, season 1 only.
    animeSources = [for (final s in ofMode) pickerSource(s, l10n.mediaMatchedThroughAniList)];
  }

  // The Play sheet lists the same sources as "Watching from" (iOS `sourceRows`): CloudStream extensions as their own
  // rows with icon and kind, the current source first; the plain add-ons stay behind "Add-ons & plugins".
  if (purpose == StreamPickerPurpose.play && isAnime && (stremio == null || animeSources.isNotEmpty)) {
    final choices = MediaSourceSwitcher.choicesNow(ref);
    if (choices.isNotEmpty) {
      final rows = PlaySourceRows.rows(
        [for (final c in choices) c.playChoice],
        current: MediaSourceSwitcher.currentFor(ref, media.sourceId, media.url),
        anime: true,
      );
      final listed = <PickerSource>[
        for (final row in rows)
          if (WatchChoice.addonKeyOf(row.choice.key) case final key?)
            PickerSource(
              id: 0,
              name: row.choice.name,
              caption: row.caption,
              kind: row.choice.kind,
              iconUrl: row.choice.iconUrl,
              extensionList: _extensionList(
                ref,
                key: key,
                name: row.choice.name,
                media: media,
                anilistId: anilistId,
                number: number,
                displayedNumber: extras.episodeOffset > 0 && number > extras.episodeOffset ? number - extras.episodeOffset : number,
                asked: extras.showsSubDub && (kind == StreamKind.sub || kind == StreamKind.dub) ? kind : null,
                torrentEpisode: null,
              ),
            )
          else if (WatchChoice.sourceIdOf(row.choice.key) case final id?)
            if (installed.where((s) => s.id == id).firstOrNull case final s?)
              pickerSource(s, row.caption),
      ];
      if (listed.isNotEmpty) {
        if (stremio == null) {
          sources = listed;
        } else {
          animeSources = listed;
        }
      }
    }
  }

  // An anime on a source list: "Add-ons & plugins" asked by anime ids (iOS `hasAnimeProviders`, `animeJobs`).
  StremioListConfig? animeAddons;
  if (stremio == null && isAnime && await hasAnimeProviders(read)) {
    // iOS `asked: model.showsSubDub ? model.kind : nil`.
    final asked = extras.showsSubDub && (kind == StreamKind.sub || kind == StreamKind.dub) ? kind : null;
    animeAddons = StremioListConfig(
      title: l10n.mediaAddonsPlugins,
      lookupKey: 'anime|${media.url}|${anilistId ?? 0}|$number',
      jobs: () => animeStreamJobs(
        read,
        mediaId: mediaId,
        number: number,
        // Only an AniList MOVIE is a movie (iOS `showKind == .animeFilm`): a new season with only E1 out is still
        // asked as `series kitsu:<id>:1`.
        movie: extras.animeFilm,
        title: media.title,
        asked: asked,
        anilistId: anilistId,
        seasonEpisode: animeSeasonEpisode(number, offset: extras.episodeOffset),
      ),
      showsKind: true,
      torrentEpisode: isMovie || episode.seasonNumber <= 0 || number < 1
          ? null
          : (season: episode.seasonNumber.toInt(), number: number.toInt()),
      providerNames: await animeProviderNames(read),
      onKindPicked: extras.showsSubDub ? extras.onKindPicked : null,
    );
  }
  if (!context.mounted) return null;

  // Another installed source's entry for an anime: matched through AniList, else the source's own search to pick from.
  final animeEntries = <int, AnimeServerEntry>{};
  final numberLabel = pickerEpisode.numberLabel;
  Future<ServerStreams> otherSource(int sourceId, ServerEntryItem? chosen) async {
    final source = installed.where((s) => s.id == sourceId).firstOrNull;
    if (source == null) return ServerStreams(error: l10n.mediaSourceNotInstalledShort);
    final host = source.host;
    if (!isAnime) {
      // iOS `episodeURL(host:)`: the title searched, the closest match's episode with the same number.
      final results = await host.search(media.title);
      final wanted = media.title.toLowerCase();
      final match = results.where((r) => r.title.toLowerCase() == wanted).firstOrNull ?? results.firstOrNull;
      if (match == null) return ServerStreams(error: l10n.mediaSourceLacksTitle(media.title));
      final list = await host.getEpisodes(match.url);
      final found = list.where((e) => e.number == number).firstOrNull;
      if (found == null) return ServerStreams(error: l10n.mediaEntryHasNoEpisode(match.title, numberLabel));
      return ServerStreams(streams: await _videoSources(host, found.url, kind: kind, both: false));
    }
    final finder = animeEntries[sourceId] ??= AnimeServerEntry(
      read,
      sourceId: sourceId,
      sourceName: source.entry.name,
      title: media.title,
      anilistId: anilistId,
    );
    final CatalogMatch match;
    if (chosen != null) {
      match = finder.pick(MediaItem.fromJson({'url': chosen.url, 'title': chosen.title, 'cover': chosen.cover}));
    } else {
      switch (await finder.find(host)) {
        case AnimeEntryMatched(match: final found):
          match = found;
        case AnimeEntryNotFound(catalog: final catalog):
          return ServerStreams(entry: ServerEntryNotFound(title: catalog.title, source: source.entry.name));
        case AnimeEntrySearch(label: final label, results: final results):
          return ServerStreams(
            entry: ServerEntrySearch(
              label: label,
              source: source.entry.name,
              results: [for (final r in results) ServerEntryItem(url: r.url, title: r.title, cover: r.cover)],
            ),
          );
      }
    }
    final score = match.score;
    final entry = ServerEntryMatched(
      title: match.title,
      source: source.entry.name,
      confidence: score == null
          ? l10n.mediaPickedBefore
          : AnimeMatchResult(url: match.url, score: score, verified: match.verified).confidenceLabel,
      // "Not right? Choose another" only while AniList knew the title.
      canChoose: finder.catalog != null,
    );
    try {
      final url = await AnimeServerEntry.episodeUrl(host, match, number: number, numberLabel: numberLabel);
      return ServerStreams(streams: await _videoSources(host, url, kind: kind, both: true), entry: entry);
    } catch (e) {
      return ServerStreams(entry: entry, error: e is StateError ? e.message : '$e');
    }
  }

  // Android TV: a Movies & TV title's streams as the side panel made for the remote (Android `TvSourcesPicker`).
  if (stremio != null && animeSources.isEmpty && !download && (ref.read(isTelevisionProvider).value ?? false)) {
    final panel = showTvSourcesPicker(
      context,
      config: stremio,
      supportsMkv: ref.read(playerSettingsProvider).engine.supportsMkv,
      quickStart: quickStart,
      onRememberAddon: (addon, entry) => unawaited(ref.read(stremioHubProvider.notifier).remember(addon, entry)),
      onPick: (streams) {
        if (!completer.isCompleted) completer.complete(streams);
      },
    );
    unawaited(panel.whenComplete(() {
      if (!completer.isCompleted) completer.complete(null);
    }));
    return completer.future;
  }

  final tv = !download && (ref.read(isTelevisionProvider).value ?? false);
  final pickerConfig = MediaSourcePickerConfig(
      isMovie: isMovie,
      episode: pickerEpisode,
      stremio: stremio,
      sources: sources,
      askAnimeSources: animeSources.isNotEmpty,
      animeSources: animeSources,
      animeAddons: animeAddons,
      isAnime: isAnime,
      // "Not right? Choose another" / "Choose manually": the source's own search (iOS `AnimeEntryPicker`).
      chooseEntryManually: !isAnime
          ? null
          : (sourceId) async {
              final source = installed.where((s) => s.id == sourceId).firstOrNull;
              if (source == null || !context.mounted) return null;
              final item = await showAnimeEntryPicker(
                context,
                host: source.host,
                sourceName: source.entry.name,
                title: media.title,
                catalog: animeEntries[sourceId]?.catalog,
              );
              return item == null ? null : ServerEntryItem(url: item.url, title: item.title, cover: item.cover);
            },
      preferredKind: kind,
      // A sub or dub server picked becomes the title's choice (iOS `MediaServerList`: `model.chooseKind`).
      onKindPicked: extras.onKindPicked,
      // Always AVPlayer skips MKV (iOS `PlayerSettings.shared.engine.supportsMKV`).
      supportsMkv: ref.read(playerSettingsProvider).engine.supportsMkv,
      purpose: purpose,
      quickStart: quickStart,
      loadServer: (sourceId, {chosen}) async {
        if (sourceId == media.sourceId && ranked.isNotEmpty) {
          return ServerStreams(streams: [for (final r in ranked) r.stream]);
        }
        try {
          if (sourceId != media.sourceId || isStremio) return await otherSource(sourceId, chosen);
          final found = await MediaPlayback.streams(ref, sourceId: sourceId, episodeUrl: episode.url, kind: kind);
          return ServerStreams(streams: [for (final r in found) r.stream]);
        } catch (e) {
          return ServerStreams(error: '$e');
        }
      },
      onRememberAddon: (addon, entry) => unawaited(ref.read(stremioHubProvider.notifier).remember(addon, entry)),
      onPick: (streams) {
        final mediaId = media.id;
        if (purpose == StreamPickerPurpose.download && streams.isNotEmpty && mediaId != null) {
          unawaited(ref.read(downloadSourceMemoryProvider).remember(mediaId, streams.first.label));
        }
        if (!completer.isCompleted) completer.complete(streams);
      },
  );
  // Android TV: the same lists as a panel the remote reaches (Android `TvSourcesPicker`).
  final done = tv
      ? showTvMediaSourcePicker(context, pickerConfig)
      : showMediaSourcePicker(
          context,
          pickerConfig,
          // The title kind's accent (iOS `.showKind(kind, base:)`): gold movies, purple TV, pink anime.
          accent: ShowKind.of(media.kind).accent,
          onAccent: ShowKind.of(media.kind).onAccent,
        );
  unawaited(done.whenComplete(() {
    if (!completer.isCompleted) completer.complete(null);
  }));
  return completer.future;
}

Future<List<StreamProviderJob>> _stremioJobs(
  WidgetRef ref,
  StremioHubNotifier hub,
  StremioRef stremioRef, {
  required MediaRecord media,
  required MediaEpisodeRecord episode,
}) async {
  final ids = ref.read(externalIdStoreProvider);
  final season = episode.seasonNumber > 0 ? episode.seasonNumber.toInt() : null;
  final asking = await EngineTitleIds.askIds(
    http: ref.read(stremioHttpProvider),
    ids: ids,
    mediaId: media.id,
    ref: stremioRef,
    titleKey: media.url,
    name: media.title,
    year: media.year,
    season: season,
    number: episode.episodeNumber,
  );
  final addons = await stremioProviderJobs(
    hub,
    stremioRef,
    chosenKey: ref.read(settingsStoreProvider).value?.get(AniListTitle.watchExtensionKey(media.url)),
    shared: asking.shared,
  );
  NuvioPlugins? plugins;
  try {
    plugins = await ref.read(nuvioPluginsProvider.future);
  } catch (_) {
    plugins = null;
  }
  final pluginRef = asking.shared ?? stremioRef;
  return StreamJobs.stremio(
    addons: addons,
    plugins: plugins,
    type: stremioRef.type,
    pluginRequest: () async =>
        plugins?.request(
          ids: ids,
          mediaId: media.id,
          cinemetaTmdb: asking.tmdb,
          stremioType: pluginRef.type,
          videoId: pluginRef.id,
          season: season,
          number: episode.episodeNumber,
        ),
  );
}

/// Whether [source] serves [type] (`anime`, `movie`, `tv`).
bool _serves(InstalledMediaSource source, String type) =>
    source.description.info.type == type || source.entry.types.contains(type);

/// The streams in the title's kind (asked as the category and in the address for sources that read it there), and for
/// anime with [both], the other kind's too, so either can be picked; the other kind failing is fine (iOS
/// `MediaServerList.videoSources`).
Future<List<MediaStream>> _videoSources(MediaSourceHost host, String url, {StreamKind? kind, required bool both}) async {
  final wanted = kind == StreamKind.dub ? StreamKind.dub : (kind == StreamKind.sub || both ? StreamKind.sub : kind);
  final kinds = both ? [wanted, wanted == StreamKind.dub ? StreamKind.sub : StreamKind.dub] : [wanted];
  final merged = <MediaStream>[];
  Object? firstError;
  for (final (index, k) in kinds.indexed) {
    try {
      final options = k == StreamKind.sub || k == StreamKind.dub ? MediaCallOptions(category: k!.rawValue) : MediaCallOptions.none;
      final list = await host.getVideoSources(SubDubChoice.episodeUrl(url, k), options: options);
      merged.addAll(list.where((s) => !merged.any((m) => m.url == s.url)));
    } catch (e) {
      if (index == 0) firstError = e;
    }
  }
  if (merged.isEmpty && firstError != null) throw firstError;
  return merged;
}

/// The in-season number the anime add-ons are asked for when the page renumbers a season that counts on from the
/// previous one (iOS `model.episodeOffset > 0 ? max(1, Int(model.displayed(episode).number)) : nil`); null otherwise.
int? animeSeasonEpisode(double number, {required double offset}) {
  if (offset <= 0) return null;
  final shown = number > offset ? number - offset : number;
  return shown.toInt() < 1 ? 1 : shown.toInt();
}

/// One CloudStream extension's streams for the episode: its own entry found by title (the strict match "Watching from"
/// uses), then that entry's episode. Picking one remembers the extension for the title (iOS `extensionStreams`).
StremioListConfig _extensionList(
  WidgetRef ref, {
  required String key,
  required String name,
  required MediaRecord media,
  required int? anilistId,
  required double number,
  required double displayedNumber,
  required StreamKind? asked,
  required ({int season, int number})? torrentEpisode,
}) {
  return StremioListConfig(
    title: name,
    entryUrl: media.url,
    lookupKey: 'ext|$key|${media.url}|${anilistId ?? 0}|$number',
    showsKind: true,
    torrentEpisode: torrentEpisode,
    jobs: () async {
      final hub = ref.read(stremioHubProvider.notifier);
      await hub.start();
      final addon = ref.read(stremioHubProvider).addons.where((a) => a.key == key).firstOrNull;
      if (addon == null) return const [];
      return [
        StreamProviderJob(
          id: addon.ref.manifestUrl,
          name: addon.name,
          timeout: hub.lookupTimeout(addon.ref),
          run: (_) async {
            final basis = await MediaSourceSwitcher.searchBasis(ref, media);
            final answer = await matchOnExtension(hub, addon, titles: basis.titles, year: basis.year);
            if (answer == null) throw StateError(currentL10n().mediaExtensionLacksEpisode(addon.name));
            final episodes = StremioLibrary.episodes(answer.meta);
            final found = episodes.where((e) => e.number == displayedNumber).firstOrNull ??
                (answer.meta.isMovie ? episodes.firstOrNull : null);
            final stremioRef = found == null ? null : StremioRef.parse(found.url);
            if (stremioRef == null) throw StateError(currentL10n().mediaExtensionLacksEpisode(addon.name));
            final result = await hub.streamsFrom(addon.ref, type: stremioRef.type, videoId: stremioRef.id);
            return StreamJobs.adapt(AnimeStremio.classified(result, title: media.title, asked: asked));
          },
        ),
      ];
    },
  );
}
