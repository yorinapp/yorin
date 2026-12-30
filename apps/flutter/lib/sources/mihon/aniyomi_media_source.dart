import 'dart:async';

import '../runtime/source_resilience.dart';
import 'mihon_resilience.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:yorin_extensions/yorin_extensions.dart';

import '../../features/stremio/core/local_aniyomi_addons.dart' show LocalAniyomiAddons;
import '../media/media_errors.dart';
import '../media/media_json.dart';
import '../media/media_models.dart';
import '../media/media_repo.dart';
import '../media/media_source_host.dart';
import '../media/media_source_manager.dart';
import 'mihon_models.dart';
import 'mihon_sources.dart';
import '../../l10n/l10n.dart';

/// An installed Aniyomi (anime) source as a [MediaSourceHost]: the host's `anime.*` methods (the Android plugin, the
/// iOS runtime and Yorin Server speak the same ones) mapped to the media runtime's shapes, as the native app's
/// `AniyomiSourceHost` and `AniyomiMapping` do. It talks to an [ExtensionHost], not to Android.
class AniyomiMediaBackend implements MediaNativeBackend {
  AniyomiMediaBackend(this.info, this.host);

  final MihonSourceInfo info;
  final ExtensionHost host;

  static const rowPopular = 'popular';
  static const rowLatest = 'latest';

  /// The media runtime methods this backend answers.
  static const methods = ['getHome', 'getHomePage', 'search', 'getDetail', 'getEpisodes', 'getVideoSources'];

  String get _source => info.hostId;

  /// The host for [info], ready to register as a media source.
  MediaSourceHost mediaHost({MediaHostConfiguration configuration = const MediaHostConfiguration()}) =>
      MediaSourceHost.native(
        this,
        scriptId: _source,
        description: MediaSourceDescription.fromJson({
          'format': 'aniyomi',
          'mediaApi': 1,
          'info': {
            'name': info.name,
            'lang': info.lang,
            'baseUrl': info.baseUrl ?? '',
            'type': ['anime'],
          },
          'settings': const [],
          'methods': methods,
        }),
        configuration: configuration,
      );

  @override
  Future<Object?> invoke(String method, List<Object?> arguments) async {
    try {
      return await _invoke(method, arguments);
    } on ExtensionHostException catch (e) {
      throw MediaSourceException(method: method, message: '${info.name} $method failed: ${e.message}');
    }
  }

  Future<Object?> _invoke(String method, List<Object?> a) async {
    switch (method) {
      case 'getInfo':
        return {'name': info.name, 'lang': info.lang, 'baseUrl': info.baseUrl ?? '', 'type': 'anime'};
      case 'getHome':
        return _home();
      case 'getHomePage':
        return _page(a[0] as String, (a[1] as num).toInt());
      case 'search':
        final query = a[0] as String;
        final page = (a[1] as num).toInt();
        return AniyomiMediaMapping.items(await _list('anime.search', {'query': query, 'page': page}));
      case 'getDetail':
        final details = await _details(a[0] as String);
        final episodes = await _episodes(details);
        return AniyomiMediaMapping.detail(details, episodes);
      case 'getEpisodes':
        return AniyomiMediaMapping.episodes(await _episodes({'url': a[0] as String, 'title': ''}));
      case 'getVideoSources':
        final videos = await host.result('anime.videos', {
          'source': _source,
          'episode': {'url': a[0] as String},
        });
        return AniyomiMediaMapping.streams(videos);
      case 'getSettings':
        return const [];
      default:
        throw MediaRuntimeException.invalidResult(method, 'not supported by Aniyomi sources');
    }
  }

  /// Popular and Latest rows; fails like a script source when nothing loaded, so the error screen shows.
  Future<Object?> _home() async {
    final rows = [rowPopular, if (info.supportsLatest) rowLatest];
    final results = await Future.wait([
      for (final row in rows)
        _page(row, 1).then<Map<String, Object?>?>(
          (items) => {'title': row == rowLatest ? 'Latest' : 'Popular', 'id': row, 'items': items},
          onError: (Object e) {
            if (rows.length == 1) throw e;
            return null;
          },
        ),
    ]);
    final loaded = [for (final row in results) ?row];
    if (loaded.isEmpty) throw MediaSourceException(method: 'getHome', message: currentL10n().coreSourceNothingLoaded);
    return loaded;
  }

  Future<List<Object?>> _page(String row, int page) async =>
      AniyomiMediaMapping.items(await _list(row == rowLatest ? 'anime.latest' : 'anime.popular', {'page': page}));

  Future<Object?> _list(String method, Map<String, Object?> args) => guardHostCall(
        SourceResilience.shared,
        site: info.baseUrl,
        method: method,
        call: () => host.result(method, {'source': _source, ...args}),
      );

  Future<Map<String, Object?>> _details(String url) async {
    final result = await host.result('anime.details', {
      'source': _source,
      'anime': {'url': url, 'title': ''},
    });
    final details = jsonObject(result);
    if (details == null) throw MediaRuntimeException.invalidResult('getDetail', 'not an object');
    return {...details, 'url': jsonNonEmpty(details['url']) ?? url};
  }

  Future<Object?> _episodes(Map<String, Object?> anime) =>
      host.result('anime.episodes', {'source': _source, 'anime': anime});
}

/// The host's anime, episode and video objects as the media runtime's items, details, episodes and streams.
abstract final class AniyomiMediaMapping {
  static final _resolution = RegExp(r'(\d{3,4})[pP]');

  /// The `anime.popular`, `latest` and `search` answer's cards.
  static List<Object?> items(Object? page) {
    final animes = jsonObject(page)?['animes'];
    return [
      if (animes is List)
        for (final anime in animes)
          if (jsonObject(anime) case final o?) item(o),
    ];
  }

  static Map<String, Object?> item(Map<String, Object?> anime) => {
        'id': jsonString(anime['url']) ?? '',
        'url': jsonString(anime['url']) ?? '',
        'title': jsonString(anime['title']) ?? '',
        'cover': jsonNonEmpty(anime['thumbnailUrl']),
        'genres': _genres(anime),
      };

  static Map<String, Object?> detail(Map<String, Object?> anime, Object? episodes) => {
        ...item(anime),
        'description': jsonNonEmpty(anime['description']),
        'status': _status(jsonInt(anime['status'])),
        'studios': [?jsonNonEmpty(anime['author']), ?jsonNonEmpty(anime['artist'])],
        'episodes': AniyomiMediaMapping.episodes(episodes),
      };

  /// Aniyomi lists the newest episode first; the runtime wants them in order. A number that is not above 0 (unknown,
  /// or 0) is the episode's place in the list, as native `LocalAnimeBackend.number`.
  static List<Object?> episodes(Object? episodes) {
    final list = episodes is List ? episodes.reversed.toList() : const [];
    return [
      for (var i = 0; i < list.length; i++)
        if (jsonObject(list[i]) case final e?)
          {
            'id': jsonString(e['url']) ?? '',
            'url': jsonString(e['url']) ?? '',
            'number': switch (jsonDouble(e['episodeNumber'])) {
              final n? when n > 0 => n,
              _ => (i + 1).toDouble(),
            },
            'title': jsonNonEmpty(e['name']),
            'thumbnail': jsonNonEmpty(e['previewUrl']),
            if (jsonInt(e['dateUpload']) case final ms? when ms > 0)
              'airDate': DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true).toIso8601String(),
            if (e['fillermark'] == true) 'filler': true,
          },
    ];
  }

  /// The `anime.videos` answer as the prelude's normalised streams (`MediaStreamMapping.streams` reads them).
  static List<Object?> streams(Object? videos) {
    final seen = <String>{};
    return [
      if (videos is List)
        for (final video in videos)
          if (stream(jsonObject(video)) case final s? when seen.add(s['url'] as String)) s,
    ];
  }

  /// Native `LocalAnimeBackend.videos`: the shared host contract's `{url, quality, headers, subtitles: [{url, lang}],
  /// hoster}`. The label is [label] when there is a quality; subtitle languages become three-letter codes
  /// (`LocalAniyomiAddons.languageCode`). Android's host also sends `title` (a quality fallback only).
  static Map<String, Object?>? stream(Map<String, Object?>? video) {
    final url = jsonNonEmpty(video?['url']);
    if (video == null || url == null || url == 'null') return null;
    final title = jsonNonEmpty(video['title']);
    final quality = jsonNonEmpty(video['quality']) ?? (title == null ? null : _resolution.firstMatch(title)?.group(0)?.toLowerCase());
    return {
      'url': url,
      'quality': quality,
      'label': quality == null ? null : label(hoster: jsonNonEmpty(video['hoster']), quality: quality),
      'headers': {
        for (final MapEntry(:key, :value) in (jsonObject(video['headers']) ?? const {}).entries) key: ?jsonString(value),
      },
      'subtitles': [
        for (final track in _list(video['subtitles']))
          if (jsonNonEmpty(track['url']) case final u?)
            {
              'url': u,
              'label': jsonNonEmpty(track['lang']) ?? 'Subtitles',
              'lang': LocalAniyomiAddons.languageCode(jsonString(track['lang']) ?? ''),
            },
      ],
      'skips': [
        for (final stamp in _list(video['timestamps']))
          if (_skipType(jsonString(stamp['type'])) case final type?)
            {'type': type, 'start': jsonDouble(stamp['start']), 'end': jsonDouble(stamp['end'])},
      ],
    };
  }

  /// Native `LocalAnimeBackend.label`: many extensions already start the quality with the hoster ("HD-2 - Sub -
  /// 1080p"), so it is not said twice; else "Hoster 1080p".
  static String label({required String? hoster, required String quality}) {
    if (hoster == null || quality.toLowerCase().startsWith(hoster.toLowerCase())) return quality;
    return '$hoster $quality';
  }

  static List<Map<String, Object?>> _list(Object? value) =>
      value is List ? [for (final item in value) ?jsonObject(item)] : const [];

  static String? _skipType(String? type) => switch (type) {
        'Opening' || 'MixedOp' => 'intro',
        'Ending' => 'outro',
        _ => null,
      };

  static List<String> _genres(Map<String, Object?> anime) => [
        for (final genre in (jsonString(anime['genre']) ?? '').split(','))
          if (genre.trim().isNotEmpty) genre.trim(),
      ];

  /// Native `LocalAnimeBackend.details`: 2 and 4 (publishing finished) are Completed; 3 (licensed) says nothing.
  static String? _status(int? status) => switch (status) {
        1 => 'Ongoing',
        2 || 4 => 'Completed',
        5 => 'Cancelled',
        6 => 'On hiatus',
        _ => null,
      };
}

/// An installed Aniyomi source's catalogue entry. Its id is the source's own (the one Aniyomi backups store), so
/// restored titles reconnect to it.
class AniyomiRepoEntry extends MediaRepoEntry {
  AniyomiRepoEntry(MihonSourceInfo info)
      : sourceId = info.id,
        super(
          repository: Uri(scheme: 'aniyomi', host: info.pkgName ?? 'unknown'),
          format: MediaRepoFormat.shiori,
          scriptId: info.hostId,
          name: info.name,
          lang: info.lang,
          pkg: info.pkgName,
          scriptUrl: Uri(scheme: 'aniyomi', host: info.pkgName ?? 'unknown'),
          baseUrl: info.baseUrl,
        );

  final int sourceId;

  @override
  int get id => sourceId;
}

/// The installed Aniyomi sources as media sources: Browse, title pages, episodes and the player use them like
/// script sources. Empty where extensions don't run.
final aniyomiMediaSourcesProvider = FutureProvider<List<InstalledMediaSource>>((ref) async {
  final infos = await ref.watch(mihonSourceInfosProvider.future);
  final host = ref.watch(extensionHostProvider);
  return [
    for (final info in infos)
      if (info.isAnime)
        InstalledMediaSource(
          entry: AniyomiRepoEntry(info),
          sha256: '',
          host: AniyomiMediaBackend(info, host).mediaHost(),
        ),
  ];
});
