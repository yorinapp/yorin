/// [AixRuntime] over the `yorin_aix` plugin (iOS): MangaKit's `AixSourceManager` and `AixSource` (WasmKit) in Swift,
/// called through the `yorin/aix` channel. Nothing about Aidoku runs in Dart; this only maps JSON.
library;

import 'package:yorin_aix/yorin_aix.dart';

import '../../../domain/manga.dart';
import '../../manga_source.dart';
import 'aix_runtime.dart';
import '../../../l10n/l10n.dart';

class MethodChannelAixRuntime implements AixRuntime {
  const MethodChannelAixRuntime({this.channel = const AixChannel()});

  final AixChannel channel;

  @override
  bool get isSupported => true;

  @override
  Future<List<AixListEntry>> fetchList(Uri url, {bool reload = false}) async {
    final result = _object(await channel.result('fetchList', {'url': url.toString(), 'reload': reload}));
    final listUrl = Uri.tryParse((result['url'] as String?) ?? '') ?? url;
    final name = result['name'] as String?;
    return [
      for (final json in _objects(result['sources']))
        ?AixJson.entry(json, listUrl: listUrl, listName: name),
    ];
  }

  @override
  Future<List<AixSourceInfo>> install(AixListEntry entry, {void Function(double fraction)? onProgress}) async {
    final json = entry.json.isNotEmpty ? entry.json : AixJson.entryJson(entry);
    final args = <String, Object?>{
      'entry': json,
      'list': (entry.listUrl ?? entry.packageUrl).toString(),
    };
    final result = onProgress == null
        ? await channel.result('install', args)
        : await channel.resultWithProgress('install', args, onProgress);
    return [AixJson.info(_object(result))];
  }

  @override
  Future<void> uninstall(String sourceId) async {
    await channel.result('uninstall', {'id': sourceId});
  }

  @override
  Future<AixInstalled> installed() async {
    final result = _object(await channel.result('installed'));
    return AixInstalled(
      sources: [for (final json in _objects(result['installed'])) AixJson.info(json)],
      broken: [
        for (final json in _objects(result['broken']))
          (id: (json['id'] as String?) ?? '', reason: (json['reason'] as String?) ?? ''),
      ],
    );
  }

  @override
  Future<List<MangaSource>> loadInstalled() async => [
        for (final info in (await installed()).sources)
          if (info.appId != null) AixMangaSource(info, channel),
      ];
}

/// An installed Aidoku source as a [MangaSource] (iOS: `AixSource` is the app's `Source` directly).
class AixMangaSource implements FilterableSource, WebsiteSource, ListingsSource, RuntimeSettingsSource {
  AixMangaSource(this.info, this.channel);

  final AixSourceInfo info;
  final AixChannel channel;

  @override
  int get id => info.appId!;

  @override
  String get name => info.name;

  @override
  String get lang => info.lang;

  @override
  SourceKind get kind => SourceKind.aidoku;

  @override
  bool get supportsLatest => info.supportsLatest;

  @override
  String? get baseUrl => info.baseUrl;

  /// Aidoku sources set their own request headers in Swift; images go through [imageUrl], which downloads them there.
  @override
  Map<String, String> get headers => const {};

  @override
  Future<MangasPage> popular(int page) => _mangas('popular', {'page': page});

  @override
  Future<MangasPage> latest(int page) => _mangas('latest', {'page': page});

  @override
  Future<MangasPage> search(String query, int page) => _mangas('search', {'page': page, 'query': query});

  @override
  Future<List<Object?>> filters() async {
    final result = await _call('filters');
    return result is List ? [for (final f in result) f] : const [];
  }

  @override
  Future<MangasPage> searchWithFilters(String query, int page, List<Object?> filters) =>
      _mangas('search', {'page': page, 'query': query, 'filters': filters});

  @override
  Future<SourceManga> details(SourceManga manga) async {
    final result = _object(await _call('details', {'manga': manga.toJson()}));
    return manga.merge(SourceManga.fromJson({...result, 'url': manga.url}));
  }

  @override
  Future<List<SourceChapter>> chapters(SourceManga manga) async =>
      [for (final json in _objects(await _call('chapters', {'manga': manga.toJson()}))) SourceChapter.fromJson(json)];

  @override
  Future<List<ReaderPage>> pages(SourceChapter chapter) async => [
        for (final json in _objects(await _call('pages', {'chapter': AixJson.chapter(chapter)})))
          ReaderPage.fromJson(json),
      ];

  /// The page's image downloaded (and descrambled, when the source processes images) by the source in Swift, as a
  /// `file://` URI.
  @override
  Future<String> imageUrl(ReaderPage page) async {
    final result = _object(await _call('image', {'page': AixJson.page(page)}));
    final path = result['path'] as String?;
    if (path == null) throw AixHostException('failed', currentL10n().coreSourceNoImage);
    return Uri.file(path).toString();
  }

  /// The request the source builds for [page]'s image (`get_image_request`): its address and headers.
  Future<({String? url, Map<String, String> headers})> imageRequest(ReaderPage page) async {
    final result = _object(await _call('imageRequest', {'page': AixJson.page(page)}));
    final headers = result['headers'];
    return (
      url: result['url'] as String?,
      headers: headers is Map ? {for (final MapEntry(:key, :value) in headers.entries) '$key': '$value'} : const <String, String>{},
    );
  }

  @override
  Future<List<SourceListingInfo>> listings() async => [
        for (final json in _objects(await _call('listings')))
          if (json['id'] is String) (id: json['id']! as String, name: (json['name'] as String?) ?? json['id']! as String),
      ];

  @override
  Future<MangasPage> listing(String id, int page) => _mangas('listing', {'id': id, 'page': page});

  @override
  Future<List<Map<String, Object?>>> preferences() async => _objects(await _call('preferences'));

  @override
  Future<void> setPreference(String key, Object? value) async {
    await _call('setPreference', {'key': key, 'value': value is Set ? value.toList() : value});
  }

  Future<MangasPage> _mangas(String method, Map<String, Object?> args) async {
    final result = _object(await _call(method, args));
    return MangasPage(
      [for (final json in _objects(result['mangas'])) SourceManga.fromJson(json)],
      hasNextPage: (result['hasNextPage'] as bool?) ?? false,
    );
  }

  Future<Object?> _call(String method, [Map<String, Object?> args = const {}]) =>
      channel.result(method, {'source': id, ...args});
}

/// The host's JSON for lists, sources, chapters and pages.
abstract final class AixJson {
  /// A list entry (`index.min.json`'s fields plus `packageUrl`, `iconUrl`, `lang`, `nsfw`); null without an id or
  /// package address.
  static AixListEntry? entry(Map<String, Object?> json, {required Uri listUrl, String? listName}) {
    final id = json['id'];
    final name = json['name'];
    final package = Uri.tryParse((json['packageUrl'] as String?) ?? '') ??
        (json['downloadURL'] is String ? listUrl.resolve(json['downloadURL']! as String) : null);
    if (id is! String || name is! String || package == null) return null;
    final languages = [for (final l in (json['languages'] as List? ?? const [])) if (l is String) l];
    final icon = (json['iconUrl'] as String?) ??
        (json['iconURL'] is String ? listUrl.resolve(json['iconURL']! as String).toString() : null);
    return AixListEntry(
      info: AixSourceInfo(
        id: id,
        name: name,
        lang: (json['lang'] as String?) ?? (languages.length == 1 ? languages.first : 'all'),
        version: (json['version'] as num?)?.toInt() ?? 0,
        iconUrl: icon,
        nsfw: (json['nsfw'] as bool?) ?? ((json['contentRating'] as num?) ?? 0) >= 2,
        baseUrl: json['baseURL'] as String?,
        languages: languages,
        listUrl: listUrl.toString(),
      ),
      packageUrl: package,
      listUrl: listUrl,
      listName: listName,
      json: {
        for (final MapEntry(:key, :value) in json.entries)
          if (!const {'packageUrl', 'iconUrl', 'lang', 'nsfw'}.contains(key)) key: value,
      },
    );
  }

  /// An entry built without its list's JSON: the fields MangaKit's `AixSourceList.Entry` needs.
  static Map<String, Object?> entryJson(AixListEntry entry) => {
        'id': entry.info.id,
        'name': entry.info.name,
        'version': entry.info.version,
        'downloadURL': entry.packageUrl.toString(),
        'languages': entry.info.languages.isEmpty ? [entry.info.lang] : entry.info.languages,
        'contentRating': entry.info.nsfw ? 2 : 0,
        'iconURL': ?entry.info.iconUrl,
        'baseURL': ?entry.info.baseUrl,
      };

  /// An installed source.
  static AixSourceInfo info(Map<String, Object?> json) => AixSourceInfo(
        id: (json['id'] as String?) ?? '',
        name: (json['name'] as String?) ?? '',
        lang: (json['lang'] as String?) ?? 'all',
        version: (json['version'] as num?)?.toInt() ?? 0,
        iconUrl: json['iconUrl'] as String?,
        nsfw: (json['nsfw'] as bool?) ?? false,
        baseUrl: json['baseUrl'] as String?,
        appId: (json['appId'] as num?)?.toInt(),
        languages: [for (final l in (json['languages'] as List? ?? const [])) if (l is String) l],
        supportsLatest: (json['supportsLatest'] as bool?) ?? false,
        listUrl: json['list'] as String?,
      );

  static Map<String, Object?> chapter(SourceChapter chapter) => {
        'url': chapter.url,
        'name': chapter.name,
        'dateUpload': chapter.dateUpload,
        'chapterNumber': chapter.chapterNumber,
        'scanlator': chapter.scanlator,
      };

  static Map<String, Object?> page(ReaderPage page) => {'index': page.index, 'url': page.url, 'imageUrl': page.imageUrl};
}

Map<String, Object?> _object(Object? value) => value is Map ? value.cast<String, Object?>() : const {};

List<Map<String, Object?>> _objects(Object? value) =>
    value is List ? [for (final item in value) if (item is Map) item.cast<String, Object?>()] : const [];
