/// Details from catalogs for a title page (iOS `NovelDetailsService`, `NovelDetailsClient`, `NovelCatalogCovers`):
/// Open Library and Google Books for books, AniList for light and web novels. The link lives in `novel_external_id`
/// (provider `details`), the answers in cache files that never go into a backup, the per-source "Covers" setting on
/// this device. The rules are the domain's (`domain/novels/novel_details.dart`, pinned by the shared fixtures).
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../../data/db/novel_records.dart';
import '../../../data/db/providers.dart';
import '../../../data/db/repositories/novel_repository.dart';
import '../../../data/settings/setting_keys.dart';
import '../../../data/settings/setting_value.dart';
import '../../../domain/novels/book_catalogs.dart';
import '../../../domain/novels/novel_details.dart';
import '../../browse/browse_prefs.dart' show stringsSettingProvider;
import '../browse/novel_hub.dart';
import '../../../l10n/l10n.dart';

/// What the title page shows for the catalog details.
sealed class NovelDetailsStatus {
  const NovelDetailsStatus();
}

class DetailsStatusLinked extends NovelDetailsStatus {
  const DetailsStatusLinked(this.details, {required this.manual, this.stale = false});
  final NovelCatalogDetails details;
  final bool manual;
  final bool stale;
}

/// Nothing matched well enough: "Find details".
class DetailsStatusNone extends NovelDetailsStatus {
  const DetailsStatusNone();
}

/// The user unlinked: no auto-match again.
class DetailsStatusUnlinked extends NovelDetailsStatus {
  const DetailsStatusUnlinked();
}

/// A catalog did not answer: a quiet retry.
class DetailsStatusError extends NovelDetailsStatus {
  const DetailsStatusError(this.message);
  final String message;
}

class NovelDetailsResults {
  const NovelDetailsResults({required this.results, required this.failed});

  /// The likeliest first.
  final List<NovelCatalogDetails> results;
  final List<String> failed;
}

class NovelDetailsException implements Exception {
  const NovelDetailsException(this.message);
  final String message;

  static NovelDetailsException get noCatalogAnswered => NovelDetailsException(currentL10n().novelsDetailsNoCatalogAnswered);
  static NovelDetailsException get gone => NovelDetailsException(currentL10n().novelsDetailsGone);

  @override
  String toString() => message;
}

/// The requests: normal HTTP with the generic user agent, no cookies, never a plugin's session or headers.
class NovelDetailsClient {
  NovelDetailsClient([Dio? dio])
      : _dio = dio ??
            Dio(BaseOptions(
              connectTimeout: const Duration(seconds: 20),
              receiveTimeout: const Duration(seconds: 20),
              headers: {'User-Agent': BookCatalogs.userAgent},
              responseType: ResponseType.json,
            ));

  final Dio _dio;

  Future<Object?> _get(String url) async {
    final response = await _dio.get<Object?>(url, options: Options(validateStatus: (s) => s != null && s >= 200 && s < 300));
    return _decode(response.data);
  }

  Future<Object?> _aniList(String query, Map<String, Object?> variables) async {
    final response = await _dio.post<Object?>(
      'https://graphql.anilist.co',
      data: jsonEncode({'query': query, 'variables': variables}),
      options: Options(
        contentType: 'application/json',
        headers: {'Accept': 'application/json'},
        validateStatus: (s) => s != null && s >= 200 && s < 300,
      ),
    );
    return _decode(response.data);
  }

  static Object? _decode(Object? data) => data is String ? jsonDecode(data) : data;

  /// Searches the given catalogs; a catalog that fails is named, the rest still count.
  Future<({List<NovelCatalogDetails> found, List<String> failed})> search({
    required List<DetailsCatalog> catalogs,
    required String title,
    String? author,
  }) async {
    Future<Object?> ask(DetailsCatalog catalog) async {
      try {
        return switch (catalog) {
          DetailsCatalog.openLibrary => await _get(NovelDetailsRequests.openLibrarySearch(title: title, author: author, limit: 10)),
          DetailsCatalog.googleBooks => await _get(NovelDetailsRequests.googleBooksSearch(title: title, author: author, limit: 10)),
          DetailsCatalog.aniList => await _aniList(NovelDetailsRequests.aniListSearch, {'search': title}),
        };
      } catch (_) {
        return null;
      }
    }

    final answers = await Future.wait([for (final c in catalogs) ask(c)]);
    final lists = <List<NovelCatalogDetails>>[];
    final failed = <String>[];
    for (var i = 0; i < catalogs.length; i++) {
      final answer = answers[i];
      if (answer == null) {
        failed.add(catalogs[i].label);
        continue;
      }
      lists.add(switch (catalogs[i]) {
        DetailsCatalog.openLibrary => NovelDetailsParser.openLibrary(answer),
        DetailsCatalog.googleBooks => NovelDetailsParser.googleBooks(answer),
        DetailsCatalog.aniList => NovelDetailsParser.aniList(answer),
      });
    }
    if (lists.isEmpty) throw NovelDetailsException.noCatalogAnswered;
    // Interleave so both book catalogs show their best first.
    final out = <NovelCatalogDetails>[];
    final longest = lists.fold<int>(0, (a, l) => l.length > a ? l.length : a);
    for (var index = 0; index < longest; index++) {
      for (final list in lists) {
        if (index < list.length) out.add(list[index]);
      }
    }
    return (found: out, failed: failed);
  }

  /// One work by id, complete (Open Library's description is a second request).
  Future<NovelCatalogDetails> fetch(DetailsCatalog catalog, String id) async {
    switch (catalog) {
      case DetailsCatalog.openLibrary:
        final answer = await _get(NovelDetailsRequests.openLibraryById(id));
        final found = NovelDetailsParser.openLibrary(answer).where((d) => d.id == id).firstOrNull;
        if (found == null) throw NovelDetailsException.gone;
        await enrich(found);
        return found;
      case DetailsCatalog.googleBooks:
        final found = NovelDetailsParser.googleVolumeDetails(await _get(NovelDetailsRequests.googleBooksVolume(id)));
        if (found == null) throw NovelDetailsException.gone;
        return found;
      case DetailsCatalog.aniList:
        final number = int.tryParse(id);
        final found = number == null
            ? null
            : NovelDetailsParser.aniListSingle(await _aniList(NovelDetailsRequests.aniListMedia, {'id': number}));
        if (found == null) throw NovelDetailsException.gone;
        return found;
    }
  }

  /// Open Library's search has no description: read the work's own page (best effort).
  Future<void> enrich(NovelCatalogDetails details) async {
    if (details.catalog != DetailsCatalog.openLibrary || details.description != null) return;
    try {
      details.description = NovelDetailsParser.openLibraryWork(await _get(NovelDetailsRequests.openLibraryWork(details.id)));
    } catch (_) {}
  }
}

final novelDetailsClientProvider = Provider<NovelDetailsClient>((ref) => NovelDetailsClient());

/// `<caches>/novels`: the details and covers caches. Tests override it.
final novelCacheDirectoryProvider = FutureProvider<Directory>((ref) async {
  final root = await getTemporaryDirectory();
  return Directory(p.join(root.path, 'novels'));
});

/// What a card needs to ask for its catalog cover: the novel's source, url and what the match query uses.
class NovelCoverLookup {
  const NovelCoverLookup({required this.sourceId, required this.url, required this.title, this.author, this.kind});

  /// A card of a source's browse or search grid (no database row yet).
  factory NovelCoverLookup.card({required int sourceId, required String path, required String name}) =>
      NovelCoverLookup(sourceId: sourceId, url: path, title: name);

  final int sourceId;
  final String url;
  final String title;
  final String? author;
  final NovelKind? kind;

  String get key => '$sourceId|$url';

  @override
  bool operator ==(Object other) => other is NovelCoverLookup && other.key == key;

  @override
  int get hashCode => key.hashCode;
}

/// The link, the file caches and the per-source Covers setting.
class NovelDetailsService {
  NovelDetailsService({
    required this.repository,
    required this.client,
    required this.cacheRoot,
    required this.offersBookFiles,
    required this.catalogFirst,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  final NovelRepository repository;
  final NovelDetailsClient client;
  final Directory cacheRoot;

  /// Whether a source's `describe()` has `bookFiles` (a catalogue of books, whatever the user's kind tag says).
  final Future<bool> Function(int sourceId) offersBookFiles;

  /// The sources set to "Catalog first".
  final Set<int> Function() catalogFirst;
  final DateTime Function() _clock;

  int _now() => _clock().millisecondsSinceEpoch;

  /// The catalogs tried first: the book catalogs for books and for novels of book-file sources, AniList for the rest.
  Future<List<List<DetailsCatalog>>> _groups(int sourceId, NovelKind? kind, String url) async {
    var book = kind == NovelKind.book || url.startsWith('sha256:');
    if (!book) book = await offersBookFiles(sourceId);
    final books = DetailsCatalog.searched(book: true);
    final lists = DetailsCatalog.searched(book: false);
    return book ? [books, lists] : [lists, books];
  }

  /// The best confident match in the first catalogs, then in the others, and whether every catalog asked answered
  /// (only then may "no match" be remembered). Throws when no catalog answered at all.
  Future<({NovelCatalogDetails? best, bool complete})> _bestInGroups(
    List<List<DetailsCatalog>> groups,
    NovelDetailsQuery query,
  ) async {
    var complete = true;
    var answered = false;
    for (final group in groups) {
      final ({List<NovelCatalogDetails> found, List<String> failed}) result;
      try {
        result = await client.search(catalogs: group, title: query.title, author: query.author);
      } catch (_) {
        complete = false;
        continue;
      }
      answered = true;
      complete = complete && result.failed.isEmpty;
      final best = NovelDetailsMatch.best(query, result.found)?.details;
      if (best != null) return (best: best, complete: complete);
    }
    if (!answered) throw NovelDetailsException.noCatalogAnswered;
    return (best: null, complete: complete);
  }

  // Files

  File _cacheFile(int novelId) => File(p.join(cacheRoot.path, 'details', '$novelId.json'));

  NovelDetailsCacheEntry? readCache(int novelId) {
    try {
      final file = _cacheFile(novelId);
      if (!file.existsSync()) return null;
      return NovelDetailsCacheEntry.fromJson(jsonDecode(file.readAsStringSync()) as Map<String, dynamic>);
    } catch (_) {
      return null;
    }
  }

  void _writeCache(int novelId, NovelCatalogDetails? details) {
    try {
      final file = _cacheFile(novelId);
      file.parent.createSync(recursive: true);
      file.writeAsStringSync(jsonEncode(NovelDetailsCacheEntry(fetchedAt: _now(), details: details).toJson()));
    } catch (_) {}
  }

  // The link

  DetailsLinkState link(int novelId) => NovelDetailsLink.parse(repository.externalIds(novelId)[NovelDetailsLink.provider]);

  void _write(DetailsLinkState state, int novelId) =>
      repository.setExternalIds(novelId, {NovelDetailsLink.provider: NovelDetailsLink.format(state)});

  static NovelDetailsQuery queryFor(NovelRecord novel) {
    final author = novel.author?.trim();
    return NovelDetailsQuery(title: novel.title, author: author == null || author.isEmpty ? null : author);
  }

  // The page

  /// The details for a title page: from the cache when fresh; otherwise the linked entry is fetched, or, when nothing
  /// was ever linked, the entry is matched automatically (only a good match is linked). [force] fetches even when the
  /// cache is fresh and never changes a manual link.
  Future<NovelDetailsStatus> view(NovelRecord novel, {required bool force}) async {
    final id = novel.id;
    if (id == null) return const DetailsStatusNone();
    final state = link(id);
    final cache = readCache(id);
    final freshness = NovelDetailsCache.freshness(cache, state, _now());
    switch (state) {
      case DetailsUnlinked():
        return const DetailsStatusUnlinked();
      case DetailsLinked(:final link):
        final cachedDetails = cache?.details;
        final cached = cachedDetails != null && cachedDetails.catalog == link.catalog && cachedDetails.id == link.id ? cachedDetails : null;
        if (!force && freshness == DetailsFreshness.fresh && cached != null) {
          return DetailsStatusLinked(cached, manual: link.manual);
        }
        if (!force && freshness == DetailsFreshness.stale && cached != null) {
          return DetailsStatusLinked(cached, manual: link.manual, stale: true);
        }
        try {
          final details = await client.fetch(link.catalog, link.id);
          _writeCache(id, details);
          return DetailsStatusLinked(details, manual: link.manual);
        } catch (error) {
          // A failed refresh keeps showing what was cached.
          if (cached != null) return DetailsStatusLinked(cached, manual: link.manual);
          return DetailsStatusError('$error');
        }
      case DetailsUnset():
        if (!force && freshness == DetailsFreshness.fresh) return const DetailsStatusNone();
        try {
          return await _autoMatch(novel, id);
        } catch (error) {
          return DetailsStatusError('$error');
        }
    }
  }

  Future<NovelDetailsStatus> _autoMatch(NovelRecord novel, int id) async {
    final query = queryFor(novel);
    final first = await _groups(novel.sourceId, novel.kind, novel.url);
    final (:best, :complete) = await _bestInGroups(first, query);
    if (best == null) {
      // Only a complete "no match" is remembered; a catalog that failed is asked again next time.
      if (complete) _writeCache(id, null);
      return const DetailsStatusNone();
    }
    final chosen = DetailsLink(catalog: best.catalog, id: best.id, manual: false);
    // The user may have chosen while the search ran: the stored link is read again before writing.
    final next = NovelDetailsLink.afterAuto(link(id), chosen);
    if (next == null) return const DetailsStatusNone();
    await client.enrich(best);
    _write(next, id);
    _writeCache(id, best);
    return DetailsStatusLinked(best, manual: false);
  }

  /// The "Change match" search: results of all three catalogs, the likeliest first.
  Future<NovelDetailsResults> search(NovelRecord novel, String text) async {
    final wanted = text.trim();
    if (wanted.isEmpty) return const NovelDetailsResults(results: [], failed: []);
    var query = queryFor(novel);
    // The entry's author narrows the book catalogs only while the search is still the entry's own title.
    if (!NovelDetailsMatch.sameTitle(wanted, query.title)) query = NovelDetailsQuery(title: wanted);
    final (:found, :failed) = await client.search(catalogs: DetailsCatalog.values, title: query.title, author: query.author);
    final scored = [for (final (i, d) in found.indexed) (i, NovelDetailsMatch.score(query, d), d)]
      ..sort((a, b) => a.$2 != b.$2 ? b.$2.compareTo(a.$2) : a.$1.compareTo(b.$1));
    return NovelDetailsResults(results: [for (final s in scored) s.$3], failed: failed);
  }

  /// Links the chosen catalog entry by hand (never overridden by auto-match) and returns its details.
  Future<NovelDetailsStatus> choose(NovelRecord novel, DetailsCatalog catalog, String catalogId) async {
    final novelId = novel.id;
    if (novelId == null) return const DetailsStatusNone();
    final details = await client.fetch(catalog, catalogId);
    _write(NovelDetailsLink.afterManual(DetailsLink(catalog: catalog, id: catalogId, manual: true)), novelId);
    _writeCache(novelId, details);
    return DetailsStatusLinked(details, manual: true);
  }

  /// Forgets the link and the cached details; the page does not auto-match again.
  void unlink(NovelRecord novel) {
    final novelId = novel.id;
    if (novelId == null) return;
    _write(NovelDetailsLink.afterUnlink, novelId);
    try {
      _cacheFile(novelId).deleteSync();
    } catch (_) {}
  }

  // Covers: "Catalog first" per source

  File get _coversFile => File(p.join(cacheRoot.path, 'covers.json'));

  Map<String, NovelCoverEntry> _readCovers() {
    try {
      if (!_coversFile.existsSync()) return {};
      final json = jsonDecode(_coversFile.readAsStringSync()) as Map<String, dynamic>;
      return {for (final e in json.entries) e.key: NovelCoverEntry.fromJson(e.value as Map<String, dynamic>)};
    } catch (_) {
      return {};
    }
  }

  void _rememberCover(String key, String? cover) {
    final all = _readCovers();
    all[key] = NovelCoverEntry(fetchedAt: _now(), cover: cover);
    try {
      _coversFile.parent.createSync(recursive: true);
      _coversFile.writeAsStringSync(jsonEncode({for (final e in all.entries) e.key: e.value.toJson()}));
    } catch (_) {}
  }

  /// The matched catalog cover of a novel of a "Catalog first" source, or null: no match, or the user unlinked. Uses
  /// the linked details' cache when there is one; otherwise one lookup (the auto-match rules), remembered per
  /// `<source id>|<url>` including "no match". A failed lookup throws (not remembered).
  Future<String?> catalogCover(NovelCoverLookup lookup) async {
    if (!catalogFirst().contains(lookup.sourceId)) return null;
    final novel = repository.bySource(lookup.sourceId, lookup.url);
    final id = novel?.id;
    if (id != null) {
      switch (link(id)) {
        case DetailsUnlinked():
          return null;
        case DetailsLinked(:final link):
          final cached = readCache(id)?.details;
          if (cached != null && cached.catalog == link.catalog && cached.id == link.id && cached.coverUrl != null) {
            return cached.coverUrl;
          }
        case DetailsUnset():
          break;
      }
    }
    final entry = _readCovers()[lookup.key];
    if (entry != null && NovelDetailsCache.coverFresh(entry, _now())) return entry.cover;
    final author = lookup.author;
    final query = NovelDetailsQuery(title: lookup.title, author: author == null || author.isEmpty ? null : author);
    final first = await _groups(lookup.sourceId, lookup.kind, lookup.url);
    final (:best, :complete) = await _bestInGroups(first, query);
    final cover = best?.coverUrl;
    // A miss is remembered only when every catalog answered.
    if (cover != null || complete) _rememberCover(lookup.key, cover);
    return cover;
  }
}

/// The sources set to "Covers: Catalog first", as source ids (a device setting, not in backups).
abstract final class NovelCoverKeys {
  static const catalogFirstSources = StringsKey('novel_catalog_first_sources', SettingKind.strings, [], synced: false);
}

final novelDetailsServiceProvider = FutureProvider<NovelDetailsService>((ref) async {
  final root = await ref.watch(novelCacheDirectoryProvider.future);
  return NovelDetailsService(
    repository: ref.watch(novelRepositoryProvider),
    client: ref.watch(novelDetailsClientProvider),
    cacheRoot: root,
    offersBookFiles: (sourceId) => ref.read(novelHubProvider).offersBookFiles(sourceId),
    catalogFirst: () => ref.read(novelCatalogFirstProvider),
  );
});

/// The sources on "Catalog first".
final novelCatalogFirstProvider = Provider<Set<int>>((ref) => {
      for (final s in ref.watch(stringsSettingProvider(NovelCoverKeys.catalogFirstSources))) ?int.tryParse(s),
    });

/// "Catalog first" lookups for cards: two at a time, in the order asked, each novel once per session.
class NovelCatalogCovers extends Notifier<Map<String, String?>> {
  late final LookupQueue<String?> _queue;
  final _lookups = <String, NovelCoverLookup>{};

  @override
  Map<String, String?> build() {
    _queue = LookupQueue<String?>(
      run: (key) async {
        final lookup = _lookups[key];
        if (lookup == null) throw StateError('unknown lookup');
        final service = await ref.read(novelDetailsServiceProvider.future);
        return service.catalogCover(lookup);
      },
      done: (key, cover) {
        if (ref.mounted) state = {...state, key: cover};
      },
    );
    // A change of the Covers setting forgets the answers.
    ref.listen(novelCatalogFirstProvider, (_, _) => state = {});
    return const {};
  }

  /// The card appeared: asks for its catalog cover when its source is Catalog first.
  void visible(NovelCoverLookup lookup) {
    if (!ref.read(novelCatalogFirstProvider).contains(lookup.sourceId)) return;
    _lookups[lookup.key] = lookup;
    _queue.ask(lookup.key);
  }

  /// `match` (a cover), `none` (answered without one) or `pending`.
  ({CoverCatalogState catalog, String? cover}) stateOf(NovelCoverLookup lookup) {
    if (!ref.read(novelCatalogFirstProvider).contains(lookup.sourceId) || !state.containsKey(lookup.key)) {
      return (catalog: CoverCatalogState.pending, cover: null);
    }
    final cover = state[lookup.key];
    return cover == null ? (catalog: CoverCatalogState.none, cover: null) : (catalog: CoverCatalogState.match, cover: cover);
  }
}

final novelCatalogCoversProvider = NotifierProvider<NovelCatalogCovers, Map<String, String?>>(NovelCatalogCovers.new);
