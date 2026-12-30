import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/manga.dart';
import 'demo/demo_source.dart';
import 'js/js_sources_provider.dart';
import 'mihon/mihon_sources.dart';
import 'runtime/aix/aix_sources.dart';
import 'local/local_source.dart' show LocalMangaSource, localSourcesProvider;

/// Where a source runs. Browse groups and badges sources by it, as the iOS Browse tab does.
enum SourceKind { js, mihon, builtIn, yorinServer, suwayomi, demo, aidoku }

extension SourceKindGroups on SourceKind {
  /// A source run by a server the user added (a Yorin server or a Suwayomi server): listed under one heading in
  /// every language, as iOS lists a server's sources.
  bool get isRemoteServer => this == SourceKind.yorinServer || this == SourceKind.suwayomi;
}

/// A manga source, whatever runs it: JS (QuickJS), a Mihon extension (the `yorin_extensions` plugin), a Yorin
/// server, or a built-in one. The reader and details screens only see this interface.
abstract interface class MangaSource {
  /// Mihon's source id where there is one, so backups match Android and iOS.
  int get id;
  String get name;
  String get lang;
  SourceKind get kind;
  bool get supportsLatest;

  Future<MangasPage> popular(int page);
  Future<MangasPage> latest(int page);
  Future<MangasPage> search(String query, int page);

  /// Full details for [manga] (merged with what the listing already had by the caller).
  Future<SourceManga> details(SourceManga manga);
  Future<List<SourceChapter>> chapters(SourceManga manga);
  Future<List<ReaderPage>> pages(SourceChapter chapter);

  /// The image URL for [page]: [ReaderPage.imageUrl] when set, otherwise resolved by the source.
  Future<String> imageUrl(ReaderPage page);

  /// Headers every image and request of this source needs (Referer, User-Agent, cookies).
  Map<String, String> get headers;
}

/// A source that has filters and can search with them (iOS `FilterSheet`). JS sources implement it.
abstract interface class FilterableSource implements MangaSource {
  /// The filters at their defaults, as JSON maps.
  Future<List<Object?>> filters();

  Future<MangasPage> searchWithFilters(String query, int page, List<Object?> filters);
}

/// A source whose API has its own "related titles" list (Komikku's `fetchRelatedMangaList`). Nothing implements it
/// yet: the Mihon extension ABI the Android plugin loads has no such call and JS sources have no host function for
/// it. A source that does answers first in the Suggestions row; one that throws [UnsupportedError] is not asked again.
abstract interface class RelatedListSource implements MangaSource {
  Future<List<SourceManga>> relatedList(SourceManga manga);
}

/// One of a source's own listings ("Hot", "Completed"…), as an Aidoku source declares them (iOS `AixListing`).
typedef SourceListingInfo = ({String id, String name});

/// A source with listings of its own besides Popular and Latest (iOS `BrowseSourceModel.listings`: Aidoku sources).
abstract interface class ListingsSource implements MangaSource {
  Future<List<SourceListingInfo>> listings();

  /// One page of the listing [id].
  Future<MangasPage> listing(String id, int page);
}

/// A source whose declared settings live in its runtime (iOS `ConfigurableSource.preferenceDefinitions` read and
/// written through `SourcePreferences`): Aidoku sources. Each setting comes in the JS sources' JSON shape
/// (`type`, `key`, `title`, `summary`, `default`, `entries`) with its current `value`.
abstract interface class RuntimeSettingsSource implements MangaSource {
  Future<List<Map<String, Object?>>> preferences();

  Future<void> setPreference(String key, Object? value);
}

/// A source with a website (iOS `SourceItem.baseURL`): JS sources and Mihon extensions. Open in WebView, the
/// title page's WebView and share links build on it.
abstract interface class WebsiteSource {
  /// The site's root (`https://example.org`), or null when the source has none.
  String? get baseUrl;
}

/// A source that knows a title's own page (a shim's `web_url`, Paperback's `shareUrl`), learned while the app runs.
abstract interface class MangaWebLinks {
  /// The title's page for [mangaUrl], or null when the source has not said one.
  String? webUrlFor(String mangaUrl);
}

/// [source]'s website as an http(s) address, or null.
Uri? sourceWebsite(MangaSource? source) {
  final base = switch (source) {
    final WebsiteSource site => site.baseUrl?.trim(),
    _ => null,
  };
  if (base == null || base.isEmpty) return null;
  final url = Uri.tryParse(base);
  return url != null && (url.scheme == 'http' || url.scheme == 'https') && url.host.isNotEmpty ? url : null;
}

/// iOS `AppModel.referer(sourceID)`: the site with a trailing slash (`"\(baseURL)/"`), as Open in WebView and the
/// source page's error footer open it. Null when the source has no site.
Uri? sourceReferer(MangaSource? source) {
  final site = sourceWebsite(source);
  if (site == null) return null;
  final text = site.toString();
  return text.endsWith('/') ? site : Uri.parse('$text/');
}

/// iOS `MangaDetailsView.webURL(for:)`: a title's page on its source's site. An absolute `http` URL is used as it is;
/// a relative one is joined to the site. Null when the source has no site.
Uri? mangaWebUrl(MangaSource? source, String mangaUrl) {
  if (!mangaUrl.startsWith('http') && source is MangaWebLinks) {
    final link = Uri.tryParse((source as MangaWebLinks).webUrlFor(mangaUrl) ?? '');
    if (link != null && (link.scheme == 'http' || link.scheme == 'https') && link.host.isNotEmpty) return link;
  }
  final site = sourceWebsite(source);
  if (site == null) return null;
  final base = (source! as WebsiteSource).baseUrl?.trim() ?? '';
  // A url that is an id rather than a path (Mana) must not run into the host name.
  final slash = mangaUrl.startsWith('/') ? '' : '/';
  final text = mangaUrl.startsWith('http') ? mangaUrl : '${base.replaceFirst(RegExp(r'/+$'), '')}$slash$mangaUrl';
  final url = Uri.tryParse(text);
  return url != null && url.hasScheme ? url : null;
}

/// Sources of the servers the user added (Suwayomi servers, a Yorin server's Suwayomi engine). Empty until the
/// servers feature, which keeps the saved servers, overrides it.
final serverSourcesProvider = Provider<List<MangaSource>>((ref) => const []);

/// Every source the app can use. Each source family adds its own provider into this list (Phase 1: demo + Mihon on
/// Android; Phase 2: JS sources).
final sourceFamiliesProvider = Provider<List<Provider<List<MangaSource>>>>(
  (ref) => [
    demoSourcesProvider,
    // iOS `app.localSource`: always there.
    localSourcesProvider,
    jsSourcesProvider,
    mihonSourcesProvider,
    aixSourcesProvider,
    serverSourcesProvider,
  ],
);

/// The merged, de-duplicated source list.
final sourcesProvider = Provider<List<MangaSource>>((ref) {
  final seen = <int>{};
  return [
    for (final family in ref.watch(sourceFamiliesProvider))
      for (final source in ref.watch(family))
        if (seen.add(source.id)) source,
  ];
});

/// iOS `app.sources` as Browse lists it: every source but the local one (the demo source stays, so demos and tests
/// browse it). Browse › Sources, Customize Browse, global search and Modern Browse list these; [sourcesProvider]
/// still has the local source so a title from it opens (`sourceByIdProvider`).
final browseSourcesProvider = Provider<List<MangaSource>>(
  (ref) => [
    for (final s in ref.watch(sourcesProvider))
      if (s is! LocalMangaSource) s,
  ],
);

/// iOS `app.sources`: the installed sources (`javaScript + aidokuSources + suwayomiSources + localExtensions`),
/// without the always-present Local source (`app.localSource`) and the demo source. Settings counts and lists these.
final installedSourcesProvider = Provider<List<MangaSource>>((ref) {
  final builtIn = {
    for (final s in ref.watch(demoSourcesProvider)) s.id,
    for (final s in ref.watch(localSourcesProvider)) s.id,
  };
  return [
    for (final s in ref.watch(sourcesProvider))
      if (!builtIn.contains(s.id)) s,
  ];
});

final sourceByIdProvider = Provider.family<MangaSource?, int>((ref, id) {
  for (final source in ref.watch(sourcesProvider)) {
    if (source.id == id) return source;
  }
  return null;
});
