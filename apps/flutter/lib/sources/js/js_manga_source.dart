import '../../domain/manga.dart';
import '../manga_source.dart';
import 'js_http.dart';
import 'js_models.dart';
import 'js_runtime.dart';
import 'host_js_transport.dart' show JsCookieAccess;

/// A source that lives in a JS extension. To the app it is an ordinary [MangaSource]; every call goes to the script
/// through its [JsExtensionRuntime] (Android's `JsSource`, the iOS `JSSource`).
class JsMangaSource implements FilterableSource, WebsiteSource, MangaWebLinks {
  JsMangaSource(this.runtime, this.loaded, {required this.pkg});

  final JsExtensionRuntime runtime;
  final JsLoadedSource loaded;

  /// Package of the extension the source comes from, such as `en.mangahere`.
  final String pkg;

  List<Object?>? _filters;

  int get _index => loaded.index;

  @override
  int get id => loaded.id;

  @override
  String get name => loaded.info.name;

  @override
  String get lang => loaded.info.lang;

  @override
  SourceKind get kind => SourceKind.js;

  @override
  bool get supportsLatest => loaded.info.supportsLatest;

  @override
  String get baseUrl => loaded.info.baseUrl;

  /// Title pages the source reported (`web_url`) while the app ran, by the title's url.
  final Map<String, String> _webLinks = {};

  @override
  String? webUrlFor(String mangaUrl) => _webLinks[mangaUrl];

  /// The source's settings, for a settings screen (`{type, key, title, summary, default, entries}`).
  List<Map<String, Object?>> get preferenceDescriptions => loaded.info.preferences;

  @override
  Map<String, String> get headers => {
        ...loaded.headers,
        if (!loaded.headers.keys.any((k) => k.toLowerCase() == 'user-agent'))
          'User-Agent': loaded.info.userAgent ?? runtime.environment.userAgent,
      };

  @override
  Future<MangasPage> popular(int page) async =>
      jsMangasPageFromJson(await _object('getPopularManga', [page]));

  @override
  Future<MangasPage> latest(int page) async {
    if (!supportsLatest) throw UnsupportedError('$name has no latest updates');
    return jsMangasPageFromJson(await _object('getLatestUpdates', [page]));
  }

  /// Searches with the script's default filters.
  @override
  Future<MangasPage> search(String query, int page) async =>
      jsMangasPageFromJson(await _object('getSearchManga', [page, query, await filters()]));

  /// Searches with filters edited in the filter sheet.
  @override
  Future<MangasPage> searchWithFilters(String query, int page, List<Object?> filters) async =>
      jsMangasPageFromJson(await _object('getSearchManga', [page, query, filters]));

  /// The script's filter list as JSON (`{type, name, values, state}`), states at their defaults.
  @override
  Future<List<Object?>> filters() async {
    final cached = _filters;
    if (cached != null) return cached;
    try {
      return _filters = (await runtime.invoke(_index, 'getFilterList', const [])) as List<Object?>? ?? const [];
    } on Exception {
      return const [];
    }
  }

  @override
  Future<SourceManga> details(SourceManga manga) async {
    final update = await _object('getMangaUpdate', [jsMangaJson(manga), const <Object?>[], true, false]);
    final json = (update['manga']! as Map).cast<String, Object?>();
    final link = json['web_url'];
    if (link is String && link.isNotEmpty) _webLinks[manga.url] = link;
    final fetched = jsMangaFromJson(json);
    return manga.merge(fetched);
  }

  @override
  Future<List<SourceChapter>> chapters(SourceManga manga) async {
    final update = await _object('getMangaUpdate', [jsMangaJson(manga), const <Object?>[], false, true]);
    return [
      for (final chapter in (update['chapters'] as List<Object?>?) ?? const [])
        jsChapterFromJson((chapter! as Map).cast()),
    ];
  }

  @override
  Future<List<ReaderPage>> pages(SourceChapter chapter) async {
    final result = await _invoke('getPageList', [jsChapterJson(chapter)]);
    return [
      for (final page in (result as List<Object?>?) ?? const [])
        ReaderPage.fromJson((page! as Map).cast()),
    ];
  }

  @override
  Future<String> imageUrl(ReaderPage page) async {
    final direct = page.imageUrl;
    if (direct != null && direct.isNotEmpty) return direct;
    return (await runtime.invoke(_index, 'getImageUrl', [jsPageJson(page)]))! as String;
  }

  /// The request to load [page]'s image with: the script's URL and headers, browser image metadata, the cookies its
  /// rules add and the site's stored cookies. Image transforms (`getImageTransform`, host API 2) are not applied yet.
  Future<JsImageRequest> imageRequest(ReaderPage page) async {
    final spec = JsImageRequest.fromJson(
      ((await runtime.invoke(_index, 'getImageRequest', [jsPageJson(page)]))! as Map).cast(),
    );
    final url = Uri.parse(spec.url);
    final request = JsHttpRequest(url: url, headers: {...spec.headers});
    JsFetch.image.apply(request, site: Uri.tryParse(baseUrl), acceptLanguage: runtime.environment.acceptLanguage);
    final cookies = runtime.cookies(_index, spec.url);
    // The jar the source's requests use holds the site's session cookies too, as OkHttp's jar does on Android.
    final transport = runtime.environment.transport;
    final JsCookieAccess? jar = switch (transport) {
      final JsCookieAccess access => access,
      _ => null,
    };
    await jar?.saveAll(url, cookies);
    final stored = (jar == null ? null : await jar.header(url)) ?? [for (final (name, value) in cookies) '$name=$value'].join('; ');
    if (stored.isNotEmpty) {
      final scripted = request.header('Cookie');
      request.headers.removeWhere((key, _) => key.toLowerCase() == 'cookie');
      request.headers['Cookie'] = [?scripted, stored].join('; ');
    }
    if (request.header('User-Agent') == null) {
      request.headers['User-Agent'] = loaded.info.userAgent ?? runtime.environment.userAgent;
    }
    return JsImageRequest(spec.url, request.headers);
  }

  /// Whether the source has a settings form of its own (a shim source: Paperback, Mana, Suwatte, Seanime).
  bool get hasSettingsForm => loaded.info.hasSettingsForm;

  /// The form (`{sections: [{title, footer, rows}]}`, README "Manga context"): rows are `select`, `multiSelect`,
  /// `toggle`, `text`, `stepper`, `label` and `unsupported`.
  Future<Map<String, Object?>> settingsForm() => _object('getSettingsForm', const []);

  /// Sets one row and returns the refreshed form (values change other rows).
  Future<Map<String, Object?>> setSetting(String key, Object? value) => _object('setSetting', [key, value]);

  Future<Map<String, Object?>> _object(String method, List<Object?> arguments) async =>
      ((await _invoke(method, arguments))! as Map).cast<String, Object?>();

  /// [JsExtensionRuntime.invoke], and for a shim source that asks for it, one Cloudflare step on a Cloudflare failure:
  /// the page the source names is shown to the user, the cookies it ends with go back to the source, and the call runs
  /// again once.
  Future<Object?> _invoke(String method, List<Object?> arguments) async {
    try {
      return await runtime.invoke(_index, method, arguments);
    } catch (e) {
      final solver = runtime.environment.solveCloudflare;
      if (solver == null || !loaded.info.hasCloudflareRequest || !'$e'.toLowerCase().contains('cloudflare')) rethrow;
      final spec = await runtime.invoke(_index, 'getCloudflareRequest', const []);
      if (spec is! Map || spec['url'] is! String) rethrow;
      final headers = {for (final h in ((spec['headers'] as Map?) ?? const {}).entries) '${h.key}': '${h.value}'};
      final cookies = await solver(Uri.parse(spec['url']! as String), headers);
      await runtime.invoke(_index, 'saveCloudflareCookies', [cookies]);
      return runtime.invoke(_index, method, arguments);
    }
  }
}
