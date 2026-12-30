import 'dart:convert';

import '../../../domain/manga.dart';
import 'suwayomi_models.dart';
import 'suwayomi_rules.dart';

/// The GraphQL documents Yorin sends, checked against Suwayomi-Server (stable v2.4.2373 and master, 2026-11). Every
/// Kotlin `Long` is the `LongString` scalar: a JSON string both ways (source ids, upload dates).
abstract final class SuwayomiQueries {
  static const about = 'query { aboutServer { name version buildType } }';

  static const sources = 'query { sources { nodes { id name lang displayName iconUrl isNsfw supportsLatest } } }';

  static const mangaFields = 'id title thumbnailUrl author artist description genre status url realUrl initialized';

  static const browse = r'''
mutation Browse($source: LongString!, $type: FetchSourceMangaType!, $page: Int!, $query: String) {
  fetchSourceManga(input: { source: $source, type: $type, page: $page, query: $query }) {
    hasNextPage
    mangas { ''' '$mangaFields' r''' }
  }
}''';

  static const manga =
      r'mutation Manga($id: Int!) { fetchManga(input: { id: $id }) { manga { ' '$mangaFields' ' } } }';

  static const chapters = r'''
mutation Chapters($mangaId: Int!) {
  fetchChapters(input: { mangaId: $mangaId }) {
    chapters { id name chapterNumber scanlator uploadDate sourceOrder }
  }
}''';

  static const pages = r'mutation Pages($chapterId: Int!) { fetchChapterPages(input: { chapterId: $chapterId }) { pages } }';

  static const extensionFields = 'pkgName name lang versionName iconUrl isInstalled hasUpdate isObsolete isNsfw';

  static const extensionRepos = 'query { settings { extensionRepos } }';
  static const setExtensionRepos =
      r'mutation($repos: [String!]!) { setSettings(input: {settings: {extensionRepos: $repos}}) '
      '{ settings { extensionRepos } } }';
  static const extensions = 'query { extensions { nodes { $extensionFields } } }';
  static const fetchExtensions = 'mutation { fetchExtensions(input: {}) { extensions { $extensionFields } } }';

  static const updateExtension = r'''
mutation Update($id: String!, $install: Boolean, $update: Boolean, $uninstall: Boolean) {
  updateExtension(input: { id: $id, patch: { install: $install, update: $update, uninstall: $uninstall } }) {
    extension { pkgName isInstalled hasUpdate }
  }
}''';
}

/// Reads the server's answers. Pure, so `contracts/fixtures/suwayomi` tests it.
abstract final class SuwayomiParse {
  /// The local source's id on the server: the server's own folder, not something to browse from here.
  static const localSourceId = '0';

  /// `data` of a GraphQL answer: 401/403 → unauthorized; another status or a non-GraphQL body → notSuwayomi; `errors`
  /// without `data` → their first message.
  static Map<String, Object?> response(int status, List<int> body) {
    if (status == 401 || status == 403) throw const SuwayomiException(SuwayomiFailure.unauthorized);
    Object? decoded;
    try {
      decoded = jsonDecode(utf8.decode(body, allowMalformed: true));
    } on FormatException {
      decoded = null;
    }
    if (decoded is! Map<String, Object?>) throw SuwayomiException(SuwayomiFailure.notSuwayomi, status: status);
    final data = decoded['data'];
    final errors = decoded['errors'];
    if (data is Map<String, Object?> && data.isNotEmpty && data.values.any((v) => v != null)) return data;
    if (errors is List && errors.isNotEmpty && errors.first is Map && (errors.first as Map)['message'] is String) {
      throw SuwayomiException(SuwayomiFailure.server, message: (errors.first as Map)['message'] as String);
    }
    throw SuwayomiException(SuwayomiFailure.notSuwayomi, status: status);
  }

  static SuwayomiAbout about(Map<String, Object?> data) {
    final about = data['aboutServer'];
    if (about is! Map) throw const FormatException('aboutServer');
    return SuwayomiAbout(
      name: (about['name'] as String?) ?? 'Suwayomi-Server',
      version: (about['version'] as String?) ?? '',
    );
  }

  /// Installed sources without the Local source, sorted by name then language.
  static List<SuwayomiSourceInfo> sources(Map<String, Object?> data) {
    final nodes = (data['sources'] as Map?)?['nodes'];
    if (nodes is! List) throw const FormatException('sources');
    final list = <SuwayomiSourceInfo>[];
    for (final node in nodes.whereType<Map>()) {
      final id = string(node['id']);
      final name = node['name'];
      if (id == null || id == localSourceId || name is! String) continue;
      list.add(SuwayomiSourceInfo(
        id: id,
        name: name,
        lang: (node['lang'] as String?) ?? 'all',
        displayName: (node['displayName'] as String?) ?? name,
        iconUrl: node['iconUrl'] as String?,
        isNsfw: node['isNsfw'] == true,
        supportsLatest: node['supportsLatest'] == true,
      ));
    }
    list.sort((a, b) {
      final byName = a.name.toLowerCase().compareTo(b.name.toLowerCase());
      return byName != 0 ? byName : a.lang.compareTo(b.lang);
    });
    return list;
  }

  static MangasPage browse(Map<String, Object?> data, String base) {
    final payload = data['fetchSourceManga'];
    final mangas = payload is Map ? payload['mangas'] : null;
    if (payload is! Map || mangas is! List) throw const FormatException('fetchSourceManga');
    return MangasPage(
      [for (final m in mangas.whereType<Map>()) ?mangaFrom(m, base)],
      hasNextPage: payload['hasNextPage'] == true,
    );
  }

  static SourceManga manga(Map<String, Object?> data, String base) {
    final object = (data['fetchManga'] as Map?)?['manga'];
    final manga = object is Map ? mangaFrom(object, base) : null;
    if (manga == null) throw const FormatException('fetchManga');
    return manga;
  }

  /// One `MangaType`: `url` = the server's manga id; status by name.
  static SourceManga? mangaFrom(Map<Object?, Object?> object, String base) {
    final id = integer(object['id']);
    final title = object['title'];
    if (id == null || title is! String) return null;
    final genres = [
      for (final g in (object['genre'] as List?) ?? const [])
        if (g is String && g.isNotEmpty) g,
    ];
    return SourceManga(
      url: '$id',
      title: title,
      artist: nonEmpty(object['artist']),
      author: nonEmpty(object['author']),
      description: nonEmpty(object['description']),
      genres: genres,
      status: status(object['status'] as String?),
      thumbnailUrl: SuwayomiRules.absolute(object['thumbnailUrl'] as String?, base),
      initialized: object['initialized'] == true,
    );
  }

  /// `MangaStatus` names to J2K's numbers.
  static MangaStatus status(String? name) => switch (name) {
        'ONGOING' => MangaStatus.ongoing,
        'COMPLETED' => MangaStatus.completed,
        'LICENSED' => MangaStatus.licensed,
        'PUBLISHING_FINISHED' => MangaStatus.publishingFinished,
        'CANCELLED' => MangaStatus.cancelled,
        'ON_HIATUS' => MangaStatus.onHiatus,
        _ => MangaStatus.unknown,
      };

  /// Chapters newest first (the highest `sourceOrder` first); `url` = the server's chapter id; `uploadDate` is epoch
  /// milliseconds as text ("0" = unknown).
  static List<SourceChapter> chapters(Map<String, Object?> data) {
    final list = (data['fetchChapters'] as Map?)?['chapters'];
    if (list is! List) throw const FormatException('fetchChapters');
    final parsed = <(int, SourceChapter)>[];
    for (final object in list.whereType<Map>()) {
      final id = integer(object['id']);
      if (id == null) continue;
      parsed.add((
        integer(object['sourceOrder']) ?? 0,
        SourceChapter(
          url: '$id',
          name: (object['name'] as String?) ?? 'Chapter',
          dateUpload: int.tryParse(string(object['uploadDate']) ?? '') ?? 0,
          chapterNumber: (object['chapterNumber'] as num?)?.toDouble() ?? -1,
          scanlator: nonEmpty(object['scanlator']),
        ),
      ));
    }
    parsed.sort((a, b) => b.$1.compareTo(a.$1));
    return [for (final (_, chapter) in parsed) chapter];
  }

  /// Page image URLs: the server answers paths.
  static List<String> pages(Map<String, Object?> data, String base) {
    final pages = (data['fetchChapterPages'] as Map?)?['pages'];
    if (pages is! List) throw const FormatException('fetchChapterPages');
    return [for (final p in pages.whereType<String>()) ?SuwayomiRules.absolute(p, base)];
  }

  /// `settings.extensionRepos` (the query) or `setSettings.settings.extensionRepos` (the mutation's answer).
  static List<String> extensionRepos(Map<String, Object?> data) {
    final settings = (data['settings'] as Map?) ?? ((data['setSettings'] as Map?)?['settings'] as Map?);
    return [...((settings?['extensionRepos'] as List?) ?? const []).whereType<String>()];
  }

  /// `extensions.nodes` or `fetchExtensions.extensions`, sorted by name; icons made absolute.
  static List<SuwayomiExtension> extensions(Map<String, Object?> data, String base) {
    final list = ((data['extensions'] as Map?)?['nodes'] as List?) ??
        ((data['fetchExtensions'] as Map?)?['extensions'] as List?);
    if (list == null) throw const FormatException('extensions');
    final out = <SuwayomiExtension>[];
    for (final object in list.whereType<Map>()) {
      final pkg = object['pkgName'];
      final name = object['name'];
      if (pkg is! String || name is! String) continue;
      out.add(SuwayomiExtension(
        pkgName: pkg,
        name: name,
        lang: (object['lang'] as String?) ?? 'all',
        versionName: (object['versionName'] as String?) ?? '',
        iconUrl: SuwayomiRules.absolute(object['iconUrl'] as String?, base),
        isInstalled: object['isInstalled'] == true,
        hasUpdate: object['hasUpdate'] == true,
        isObsolete: object['isObsolete'] == true,
        isNsfw: object['isNsfw'] == true,
      ));
    }
    out.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return out;
  }

  static String? string(Object? value) => switch (value) {
        final String text => text,
        final num number => number is int || number == number.truncateToDouble() ? '${number.toInt()}' : '$number',
        _ => null,
      };

  static int? integer(Object? value) => switch (value) {
        final num number => number.toInt(),
        final String text => int.tryParse(text),
        _ => null,
      };

  static String? nonEmpty(Object? value) => value is String && value.trim().isNotEmpty ? value : null;
}
