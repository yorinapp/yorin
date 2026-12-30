import 'dart:convert';

import '../../../domain/manga.dart';
import '../../manga_source.dart';
import '../cookie_store.dart';
import '../http_client.dart';
import 'suwayomi_models.dart';
import 'suwayomi_parse.dart';
import 'suwayomi_rules.dart';

export 'suwayomi_models.dart';

/// The HTTP calls the Suwayomi client makes, injectable so tests answer from the fixtures.
abstract interface class SuwayomiTransport {
  /// The status code and body; network failures throw.
  Future<(int, List<int>)> send(SourceHttpRequest request);
}

/// No shared cookies or cache: the server's answers stay out of the app's other stores. The server is the user's
/// own, so no network guard.
class HttpSuwayomiTransport implements SuwayomiTransport {
  HttpSuwayomiTransport({SourceHttpClient? client})
      : _client = client ?? SourceHttpClient(cookies: CookieStore.memory(), timeout: const Duration(seconds: 30));

  final SourceHttpClient _client;

  @override
  Future<(int, List<int>)> send(SourceHttpRequest request) async {
    final response = await _client.send(request, ensureSuccess: false);
    return (response.status, response.bytes);
  }
}

/// A Suwayomi-Server's GraphQL API (`POST <base>/api/graphql`): who the server is, its installed sources, browse and
/// search, details, chapters, page images and its extensions. Every request carries Basic auth when the server has
/// an account. A port of MangaKit's `SuwayomiClient`.
class SuwayomiClient {
  SuwayomiClient({required this.base, String user = '', String password = '', SuwayomiTransport? transport})
      : headers = SuwayomiRules.headers(user, password),
        transport = transport ?? HttpSuwayomiTransport();

  final String base;
  final Map<String, String> headers;
  final SuwayomiTransport transport;

  String get graphQlUrl => '$base/api/graphql';

  Future<SuwayomiAbout> about() async => SuwayomiParse.about(await run(SuwayomiQueries.about));

  Future<List<SuwayomiSourceInfo>> sources() async => SuwayomiParse.sources(await run(SuwayomiQueries.sources));

  Future<MangasPage> browse(String source, SuwayomiBrowseType type, int page, {String? query}) async =>
      SuwayomiParse.browse(
        await run(SuwayomiQueries.browse, {'source': source, 'type': type.value, 'page': page, 'query': ?query}),
        base,
      );

  /// The manga's details, refreshed from the source by the server.
  Future<SourceManga> manga(int id) async => SuwayomiParse.manga(await run(SuwayomiQueries.manga, {'id': id}), base);

  /// The chapter list, refreshed by the server; newest first.
  Future<List<SourceChapter>> chapters(int mangaId) async =>
      SuwayomiParse.chapters(await run(SuwayomiQueries.chapters, {'mangaId': mangaId}));

  /// Absolute image URLs of a chapter's pages, in order.
  Future<List<String>> pages(int chapterId) async =>
      SuwayomiParse.pages(await run(SuwayomiQueries.pages, {'chapterId': chapterId}), base);

  /// The server's extensions; [refresh] asks the server to re-read its repositories first.
  Future<List<SuwayomiExtension>> extensions({bool refresh = false}) async => SuwayomiParse.extensions(
        await run(refresh ? SuwayomiQueries.fetchExtensions : SuwayomiQueries.extensions),
        base,
      );

  /// Installs, updates or uninstalls an extension on the server.
  Future<void> setExtension(String pkgName, SuwayomiExtensionAction action) async {
    await run(SuwayomiQueries.updateExtension, {'id': pkgName, action.name: true});
  }

  /// The extension repositories (Mihon repository links) the server reads.
  Future<List<String>> extensionRepos() async => SuwayomiParse.extensionRepos(await run(SuwayomiQueries.extensionRepos));

  /// Adds a repository link (kept once) and returns the server's list. Ask for `extensions(refresh: true)` after.
  Future<List<String>> addExtensionRepo(String url) async {
    final repos = await extensionRepos();
    final link = url.trim();
    if (!repos.contains(link)) repos.add(link);
    return SuwayomiParse.extensionRepos(await run(SuwayomiQueries.setExtensionRepos, {'repos': repos}));
  }

  /// One GraphQL call; returns `data`.
  Future<Map<String, Object?>> run(String query, [Map<String, Object?> variables = const {}]) async {
    final url = Uri.tryParse(graphQlUrl);
    if (url == null || url.host.isEmpty) throw const SuwayomiException(SuwayomiFailure.invalidAddress);
    final (status, body) = await transport.send(SourceHttpRequest(
      url: url,
      method: 'POST',
      headers: {'Content-Type': 'application/json', 'Accept': 'application/json', ...headers},
      body: utf8.encode(jsonEncode({'query': query, 'variables': variables})),
    ));
    return SuwayomiParse.response(status, body);
  }
}

/// One source installed on a Suwayomi server, as a normal manga source: everything goes to the user's server, which
/// runs the Android extension. `SourceManga.url` is the server's manga id and `SourceChapter.url` its chapter id.
class SuwayomiSource implements MangaSource, WebsiteSource {
  SuwayomiSource({
    required this.serverId,
    required this.serverName,
    required this.info,
    required this.client,
    this.kind = SourceKind.suwayomi,
  });

  final int serverId;
  final String serverName;
  final SuwayomiSourceInfo info;
  final SuwayomiClient client;

  /// [SourceKind.suwayomi]; a Yorin server's Suwayomi engine passes [SourceKind.yorinServer].
  @override
  final SourceKind kind;

  @override
  int get id => SuwayomiRules.sourceId(serverId, info.id);

  @override
  String get name => info.name;

  @override
  String get lang => info.lang;

  @override
  bool get supportsLatest => info.supportsLatest;

  /// iOS `SuwayomiSource.baseURL`: the server's address, which Open in WebView opens.
  @override
  String? get baseUrl => client.base;

  String? get iconUrl => SuwayomiRules.absolute(info.iconUrl, client.base);

  bool get isNsfw => info.isNsfw;

  String get runtimeName => 'Suwayomi';

  @override
  Map<String, String> get headers => client.headers;

  @override
  Future<MangasPage> popular(int page) => client.browse(info.id, SuwayomiBrowseType.popular, page);

  @override
  Future<MangasPage> latest(int page) => client.browse(info.id, SuwayomiBrowseType.latest, page);

  @override
  Future<MangasPage> search(String query, int page) =>
      client.browse(info.id, SuwayomiBrowseType.search, page, query: query);

  @override
  Future<SourceManga> details(SourceManga manga) async => manga.merge(await client.manga(_id(manga.url, 'manga')));

  @override
  Future<List<SourceChapter>> chapters(SourceManga manga) => client.chapters(_id(manga.url, 'manga'));

  @override
  Future<List<ReaderPage>> pages(SourceChapter chapter) async => [
        for (final (index, url) in (await client.pages(_id(chapter.url, 'chapter'))).indexed)
          ReaderPage(index: index, url: url, imageUrl: url),
      ];

  @override
  Future<String> imageUrl(ReaderPage page) async =>
      page.imageUrl ?? (throw StateError('Page ${page.index + 1} has no image address'));

  /// Page bytes from the server, with its Basic auth header when it has one.
  Future<List<int>> fetchImage(ReaderPage page) async {
    final url = Uri.parse(await imageUrl(page));
    final (status, body) = await client.transport.send(SourceHttpRequest(url: url, headers: client.headers));
    if (status < 200 || status >= 300) throw HttpStatusException(status, url);
    return body;
  }

  static int _id(String url, String what) =>
      int.tryParse(url) ?? (throw FormatException('Not a Suwayomi $what id: $url'));
}
