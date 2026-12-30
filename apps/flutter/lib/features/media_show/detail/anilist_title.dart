/// An anime backed by AniList (port of `App/Media/AniListTitle.swift`): url `anime/<id>`, also its path on
/// anilist.co. AniList's metadata, episodes from its episode count or airing schedule (titles and stills from
/// ani.zip), and the streams of every installed anime source that strictly matches the title. The Stremio add-ons on
/// for anime come in through the session's fallback, which knows the AniList id from the stored entry.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/settings/setting_keys.dart';
import '../../../data/settings/setting_value.dart';
import '../../../data/settings/settings_providers.dart';
import '../../../domain/media/media.dart';
import '../../../sources/media/media_models.dart';
import '../../../sources/media/media_providers.dart' show installedMediaSourcesProvider;
import '../../../sources/runtime/source_ids.dart';
import '../catalog/catalog_matcher.dart';
import '../catalog/catalog_models.dart';
import '../catalog/catalog_providers.dart';
import '../catalog/media_store.dart';
import '../media_target.dart';
import '../show/episode_extras.dart';
import 'stream_loader.dart';

abstract final class AniListTitle {
  /// `md5("anilist/anime/1")`, the same id as on iOS and Android.
  static final int sourceId = md5SourceId('anilist/anime/1');
  static const name = 'AniList';
  static const baseUrl = 'https://anilist.co';

  static bool isAniList(int id) => id == sourceId;

  static String url(int id) => 'anime/$id';

  static String episodeUrl(int id, int number) => 'anime/$id/$number';

  static int? idOf(String url) {
    final parts = url.split('/').where((p) => p.isNotEmpty).toList();
    if (parts.length < 2 || parts[0] != 'anime') return null;
    return int.tryParse(parts[1]);
  }

  static ({int id, int number})? episodeOf(String url) {
    final parts = url.split('/').where((p) => p.isNotEmpty).toList();
    if (parts.length != 3 || parts[0] != 'anime') return null;
    final id = int.tryParse(parts[1]);
    final number = int.tryParse(parts[2]);
    return id == null || number == null ? null : (id: id, number: number);
  }

  /// AniList's English title when the English titles setting is on.
  static String displayTitle(CatalogMedia media, {required bool english}) =>
      english && (media.english ?? '').isNotEmpty ? media.english! : media.title;

  static MediaTarget target(CatalogMedia media, {required bool english}) => MediaTarget(
        sourceId: sourceId,
        url: url(media.id),
        title: displayTitle(media, english: english),
        coverUrl: media.cover,
        anilistId: media.id,
      );

  /// Aired episodes: up to the next one airing, else AniList's count, else ani.zip's; 1 for a released movie.
  static int episodeCount(CatalogMedia media, {int? aniZipCount}) {
    final int count;
    if (media.status == 'NOT_YET_RELEASED') {
      count = 0;
    } else if (media.nextEpisode != null) {
      count = media.nextEpisode! - 1;
    } else {
      count = media.episodes ?? aniZipCount ?? 0;
    }
    return count == 0 && media.format == 'MOVIE' && media.status == 'FINISHED' ? 1 : (count < 0 ? 0 : count);
  }

  /// The detail the page stores, episodes included.
  static MediaDetail detail(CatalogMedia media, {required Map<int, EpisodeExtra> extras, required bool english}) {
    final count = episodeCount(media, aniZipCount: extras.isEmpty ? null : extras.keys.reduce((a, b) => a > b ? a : b));
    final year = media.year ?? media.seasonYear;
    return MediaDetail.fromJson(<String, Object?>{
      'id': '${media.id}',
      'url': url(media.id),
      'title': displayTitle(media, english: english),
      'genres': media.genres,
      'anilistId': media.id,
      'episodes': [
        for (var number = 1; number <= count; number++)
          {
            'url': episodeUrl(media.id, number),
            'number': number,
            'title': ?extras[number]?.title,
            'thumbnail': ?extras[number]?.image,
          },
      ],
      'cover': ?media.cover,
      'englishTitle': ?media.english,
      if (media.format != null) 'type': media.format == 'MOVIE' ? 'movie' : media.format!.toLowerCase(),
      if (year != null) 'year': '$year',
      'description': ?media.description,
      'status': ?media.status,
      'malId': ?media.idMal,
      'banner': ?media.banner,
    });
  }

  /// The source's episode for the entry's [number]: the same number, else (a source counting on from the previous
  /// seasons) the [number]th when its list starts past 1.
  static MediaEpisode? sourceEpisode(List<MediaEpisode> episodes, int number) {
    final same = episodes.where((e) => e.number == number.toDouble()).firstOrNull;
    if (same != null) return same;
    final ordered = [for (final e in episodes) if (e.number >= 1 && e.number.roundToDouble() == e.number) e]
      ..sort((a, b) => a.number.compareTo(b.number));
    if (ordered.isEmpty || ordered.first.number <= 1 || number < 1 || number > ordered.length) return null;
    return ordered[number - 1];
  }

  /// "TestMedia · HD-1".
  static String streamLabel(String source, String? label) {
    if (label == null || label.isEmpty || label.toLowerCase() == source.toLowerCase()) return source;
    return '$source · $label';
  }

  /// "Watching from: Stremio add-ons" on this title: its streams come from the add-ons only.
  static BoolKey addonsOnlyKey(String url) => BoolKey('media.addonsOnly.$url', SettingKind.bool, false, synced: false);

  /// The CloudStream extension this title was switched to ("Watching from"); empty when none.
  static StringKey watchExtensionKey(String url) => StringKey('media.watchExtension.$url', SettingKind.string, '', synced: false);
}

/// The streams of an AniList-backed title: every anime source that strictly matches it (searched once per title per
/// launch), the source's episode with the same number, each stream labelled with its source.
class AniListStreams {
  AniListStreams(this.ref);

  final Ref ref;

  static final _matches = <int, List<CatalogMatch>>{};
  static final _episodes = <String, List<MediaEpisode>>{};

  /// For tests.
  static void clearCaches() {
    _matches.clear();
    _episodes.clear();
  }

  Future<List<CatalogMatch>> sourceMatches(int anilistId) async {
    final cached = _matches[anilistId];
    if (cached != null) return cached;
    final media = await ref.read(aniListClientProvider).media(anilistId);
    if (media == null) return const [];
    // The installed sources finish loading after launch (every script is started first; slow on Android's QuickJS).
    // Matching before then matched against no source and kept that empty answer for the whole launch, so a Play
    // right after opening the app found no stream on any source. iOS matches against `app.media`, loaded by then.
    await installedSourcesReady();
    final found = await ref.read(catalogMatcherProvider).matchAll(media);
    _matches[anilistId] = found;
    return found;
  }

  /// Waits for the installed media sources' first full list (no wait once loaded; a failed load is no sources).
  Future<void> installedSourcesReady() async {
    try {
      await ref.read(installedMediaSourcesProvider.future);
    } on Object {
      // No sources: nothing to match.
    }
  }

  bool _addonsOnly(int anilistId) =>
      ref.read(settingsStoreProvider).value?.get(AniListTitle.addonsOnlyKey(AniListTitle.url(anilistId))) ?? false;

  Future<List<MediaStream>> streams(String episodeUrl, StreamKind? kind) async {
    final episode = AniListTitle.episodeOf(episodeUrl);
    if (episode == null || _addonsOnly(episode.id)) return const [];
    final all = <MediaStream>[];
    for (final match in await sourceMatches(episode.id)) {
      List<MediaStream> list;
      try {
        list = await _sourceStreams(match, episode.number, kind);
      } on Object {
        list = const [];
      }
      all.addAll(list.where((s) => !all.any((o) => o.url == s.url)));
    }
    return all;
  }

  Future<List<MediaStream>> _sourceStreams(CatalogMatch match, int number, StreamKind? kind) async {
    final source = ref.read(animeSourcesProvider).where((s) => s.id == match.sourceId).firstOrNull;
    if (source == null) return const [];
    final key = '${match.sourceId}|${match.url}';
    final list = _episodes[key] ?? (_episodes[key] = (await MediaStore.fetch(source.host, match.url)).$2);
    final episode = AniListTitle.sourceEpisode(list, number);
    if (episode == null) return const [];
    // The source's episode address unchanged, sub or dub as the category, recorded in source health (iOS
    // `AniListStreams.sourceStreams` → `MediaPlaybackBuilder.loader(host:sourceID:)`).
    final streams = await loadSourceStreams(
      ref.read,
      source.host,
      episodeUrl: episode.url,
      category: streamCategory(kind),
      sourceId: match.sourceId,
    );
    return [for (final s in streams) s.copyWith(label: AniListTitle.streamLabel(match.sourceName, s.label))];
  }
}

final aniListStreamsProvider = Provider<AniListStreams>(AniListStreams.new);
