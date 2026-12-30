/// Details from catalogs for a novel's title page (docs/NOVELS_PLAN.md, "Details from catalogs"): Open Library and
/// Google Books for books, AniList (format NOVEL) for light and web novels. Pure logic, pinned by
/// `contracts/fixtures/novels/details/`: the auto-match score (integer maths, so every platform gets the same
/// number), the stored link, the parsers of the catalogs' answers, the cache rules, how the page fills gaps and which
/// cover a card shows. The app makes the requests.
library;

import 'dart:async';

import 'book_catalogs.dart';
import 'markup.dart';
import 'opds.dart';
import '../../l10n/l10n.dart';

enum DetailsCatalog {
  openLibrary('openlibrary', 'Open Library'),
  googleBooks('googlebooks', 'Google Books'),
  aniList('anilist', 'AniList');

  const DetailsCatalog(this.raw, this.label);

  /// The stored name.
  final String raw;

  /// What the page says: "From Open Library".
  final String label;

  static DetailsCatalog? fromRaw(String? raw) {
    for (final c in values) {
      if (c.raw == raw) return c;
    }
    return null;
  }

  /// The catalogs searched for an entry: books (a book file or a plugin novel tagged book) use the book catalogs,
  /// everything else AniList's light novels.
  static List<DetailsCatalog> searched({required bool book}) =>
      book ? const [openLibrary, googleBooks] : const [aniList];
}

class DetailsSeries {
  const DetailsSeries({required this.name, this.position});
  final String name;
  final double? position;

  Map<String, Object?> toJson() => {'name': name, if (position != null) 'position': position};

  factory DetailsSeries.fromJson(Map<String, dynamic> json) =>
      DetailsSeries(name: json['name'] as String, position: (json['position'] as num?)?.toDouble());

  @override
  bool operator ==(Object other) => other is DetailsSeries && other.name == name && other.position == position;

  @override
  int get hashCode => Object.hash(name, position);
}

/// What a catalog knows about one work. Search results fill what the search gives; the by-id fetch fills the rest.
class NovelCatalogDetails {
  NovelCatalogDetails({required this.catalog, required this.id, required this.title});

  final DetailsCatalog catalog;
  final String id;
  final String title;

  /// Other titles of the work (AniList's romaji, english, native); only used to match.
  List<String> altTitles = [];
  List<String> authors = [];
  int? year;
  String? coverUrl;
  String? description;
  List<String> genres = [];

  /// 0 to 5, one decimal.
  double? rating;
  int? ratingCount;
  int? pages;
  String? publisher;
  DetailsSeries? series;
  String? isbn;
  String? linkUrl;

  factory NovelCatalogDetails.fromJson(Map<String, dynamic> json) {
    List<String> list(String key) => [for (final v in (json[key] as List? ?? const [])) v as String];
    return NovelCatalogDetails(
      catalog: DetailsCatalog.fromRaw(json['catalog'] as String?) ?? DetailsCatalog.openLibrary,
      id: json['id'] as String,
      title: json['title'] as String,
    )
      ..altTitles = list('altTitles')
      ..authors = list('authors')
      ..year = (json['year'] as num?)?.toInt()
      ..coverUrl = json['coverUrl'] as String?
      ..description = json['description'] as String?
      ..genres = list('genres')
      ..rating = (json['rating'] as num?)?.toDouble()
      ..ratingCount = (json['ratingCount'] as num?)?.toInt()
      ..pages = (json['pages'] as num?)?.toInt()
      ..publisher = json['publisher'] as String?
      ..series = json['series'] is Map<String, dynamic> ? DetailsSeries.fromJson(json['series'] as Map<String, dynamic>) : null
      ..isbn = json['isbn'] as String?
      ..linkUrl = json['linkUrl'] as String?;
  }

  Map<String, Object?> toJson() => {
        'catalog': catalog.raw,
        'id': id,
        'title': title,
        if (altTitles.isNotEmpty) 'altTitles': altTitles,
        'authors': authors,
        if (year != null) 'year': year,
        if (coverUrl != null) 'coverUrl': coverUrl,
        if (description != null) 'description': description,
        'genres': genres,
        if (rating != null) 'rating': rating,
        if (ratingCount != null) 'ratingCount': ratingCount,
        if (pages != null) 'pages': pages,
        if (publisher != null) 'publisher': publisher,
        if (series != null) 'series': series!.toJson(),
        if (isbn != null) 'isbn': isbn,
        if (linkUrl != null) 'linkUrl': linkUrl,
      };
}

// MARK: - The stored link

class DetailsLink {
  const DetailsLink({required this.catalog, required this.id, required this.manual});
  final DetailsCatalog catalog;
  final String id;
  final bool manual;

  @override
  bool operator ==(Object other) =>
      other is DetailsLink && other.catalog == catalog && other.id == id && other.manual == manual;

  @override
  int get hashCode => Object.hash(catalog, id, manual);
}

/// The link of a novel to a catalog entry: unset (no row), unlinked (`none:manual`) or linked.
sealed class DetailsLinkState {
  const DetailsLinkState();
}

/// No row: nothing was ever matched; the page may auto-match.
class DetailsUnset extends DetailsLinkState {
  const DetailsUnset();

  @override
  bool operator ==(Object other) => other is DetailsUnset;

  @override
  int get hashCode => 1;
}

/// `none:manual`: the user unlinked; never auto-match again.
class DetailsUnlinked extends DetailsLinkState {
  const DetailsUnlinked();

  @override
  bool operator ==(Object other) => other is DetailsUnlinked;

  @override
  int get hashCode => 2;
}

class DetailsLinked extends DetailsLinkState {
  const DetailsLinked(this.link);
  final DetailsLink link;

  @override
  bool operator ==(Object other) => other is DetailsLinked && other.link == link;

  @override
  int get hashCode => link.hashCode;
}

/// Kept in `novel_external_id` under provider `details` (`<catalog>:<id>:<auto|manual>`, or `none:manual`).
abstract final class NovelDetailsLink {
  static const provider = 'details';

  /// Split on the first two `:`. A value that does not parse counts as no row.
  static DetailsLinkState parse(String? value) {
    if (value == null) return const DetailsUnset();
    if (value == 'none:manual') return const DetailsUnlinked();
    final first = value.indexOf(':');
    if (first < 0) return const DetailsUnset();
    final second = value.indexOf(':', first + 1);
    if (second < 0) return const DetailsUnset();
    final catalog = DetailsCatalog.fromRaw(value.substring(0, first));
    final id = value.substring(first + 1, second);
    final mode = value.substring(second + 1);
    if (catalog == null || (mode != 'auto' && mode != 'manual') || id.isEmpty) return const DetailsUnset();
    return DetailsLinked(DetailsLink(catalog: catalog, id: id, manual: mode == 'manual'));
  }

  static String format(DetailsLinkState state) => switch (state) {
        DetailsUnset() || DetailsUnlinked() => 'none:manual',
        DetailsLinked(:final link) => '${link.catalog.raw}:${link.id}:${link.manual ? 'manual' : 'auto'}',
      };

  /// What an auto-match may write: only where there is no row. A manual choice (or an unlink) is never overridden.
  static DetailsLinkState? afterAuto(DetailsLinkState state, DetailsLink found) {
    if (state is! DetailsUnset) return null;
    return DetailsLinked(DetailsLink(catalog: found.catalog, id: found.id, manual: false));
  }

  /// A manual choice always wins.
  static DetailsLinkState afterManual(DetailsLink chosen) =>
      DetailsLinked(DetailsLink(catalog: chosen.catalog, id: chosen.id, manual: true));

  static const afterUnlink = DetailsUnlinked();
}

// MARK: - Matching

/// What the page knows about the entry.
class NovelDetailsQuery {
  const NovelDetailsQuery({required this.title, this.author, this.year});
  final String title;

  /// The entry's author field as saved ("A & B", "Last, First").
  final String? author;
  final int? year;
}

abstract final class NovelDetailsMatch {
  /// A candidate is accepted when its score (0 to 100) reaches this.
  static const threshold = 80;

  static const _markers = [
    'summary', 'study guide', 'analysis', 'workbook', 'companion', 'omnibus', 'box set', 'boxed set', 'boxset', //
    'collection', 'trivia', 'cliffsnotes', 'sparknotes', 'critical essays',
  ];

  /// Splits an author field into names: `;`, `&`, ` and `, ` / `. A comma stays ("Last, First").
  static List<String> splitAuthors(String author) => author
      .replaceAll(' and ', ';')
      .replaceAll(' & ', ';')
      .replaceAll('&', ';')
      .replaceAll(' / ', ';')
      .split(';')
      .map((s) => s.trim())
      .where((s) => s.isNotEmpty)
      .toList();

  /// Whether two titles read the same once normalised (lowercase, letters and digits only).
  static bool sameTitle(String lhs, String rhs) => BookCatalogs.normalise(lhs) == BookCatalogs.normalise(rhs);

  static List<String> _words(String text) => BookCatalogs.normalise(text).split(' ').where((w) => w.isNotEmpty).toList();

  static bool _isVolumeWord(String word) => const ['vol', 'volume', 'book', 'part', 'bk', 'no'].contains(word);

  static int? _uint32(String s) {
    final v = int.tryParse(s);
    return v != null && v >= 0 && v <= 0xFFFFFFFF ? v : null;
  }

  /// The words of a title that matter (main title, no leading article, no volume marker) and its volume number.
  static ({List<String> words, int? volume}) titleWords(String title) {
    var list = _words(BookCatalogs.mainTitle(title));
    int? volume;
    final count = list.length;
    if (count >= 3 && _isVolumeWord(list[count - 2])) {
      final value = _uint32(list[count - 1]);
      if (value != null) {
        volume = value;
        list = list.sublist(0, count - 2);
      }
    } else if (count >= 2) {
      final value = _uint32(list[count - 1]);
      if (value != null && value <= 99) {
        volume = value;
        list = list.sublist(0, count - 1);
      }
    }
    if (list.length > 1 && const ['the', 'a', 'an'].contains(list[0])) list = list.sublist(1);
    return (words: list, volume: volume);
  }

  static bool _sameList(List<String> a, List<String> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  /// 0 to 100: how much two titles are the same work.
  static int titlePoints(String query, String candidate) {
    final wantedT = titleWords(query);
    final foundT = titleWords(candidate);
    final wanted = wantedT.words;
    final found = foundT.words;
    if (wanted.isEmpty || found.isEmpty) return 0;
    if (wantedT.volume != null && foundT.volume != null && wantedT.volume != foundT.volume) return 0;
    final short = wanted.length <= found.length ? wanted : found;
    final long = wanted.length <= found.length ? found : wanted;
    var contained = false;
    for (var s = 0; s <= long.length - short.length; s++) {
      if (_sameList(long.sublist(s, s + short.length), short)) {
        contained = true;
        break;
      }
    }
    final int base;
    if (_sameList(wanted, found)) {
      base = 100;
    } else if (contained) {
      base = 95 * short.length ~/ long.length;
    } else {
      final shared = wanted.where(found.contains).length;
      final union = wanted.length + found.length - shared;
      base = 60 * shared ~/ union;
    }
    return (wantedT.volume == null) != (foundT.volume == null) ? base * 90 ~/ 100 : base;
  }

  /// Surnames of "Last, First" and "First Last" names alike; words of one letter dropped (by bytes, as desktop).
  static List<String> surnames(List<String> authors) {
    final out = <String>[];
    for (final author in authors) {
      final comma = author.indexOf(',');
      final name = comma >= 0 ? author.substring(0, comma) : author.split(' ').last;
      out.addAll(_words(name));
    }
    return out.where((w) => _utf8Length(w) > 1).toList();
  }

  static int _utf8Length(String s) => s.runes.fold(0, (a, r) => a + (r < 0x80 ? 1 : (r < 0x800 ? 2 : (r < 0x10000 ? 3 : 4))));

  /// The score of one candidate, 0 to 100: `(60 title + 30 author + 10 year) / 100`, minus 50 for a candidate whose
  /// title carries a marker such as "study guide" or "omnibus" that the entry's title does not.
  static int score(NovelDetailsQuery query, NovelCatalogDetails candidate) {
    var title = 0;
    for (final t in [candidate.title, ...candidate.altTitles]) {
      final p = titlePoints(query.title, t);
      if (p > title) title = p;
    }
    final wanted = query.author == null ? <String>[] : splitAuthors(query.author!);
    final ours = surnames(wanted);
    final theirs = surnames(candidate.authors);
    final int author;
    if (ours.isEmpty || theirs.isEmpty) {
      author = 50;
    } else if (ours.any(theirs.contains)) {
      author = 100;
    } else {
      author = 0;
    }
    final x = query.year;
    final y = candidate.year;
    final int year = x != null && y != null && (x - y).abs() <= 1 ? 100 : 50;
    var points = (60 * title + 30 * author + 10 * year) ~/ 100;
    final queryText = BookCatalogs.normalise(query.title);
    final candidateText = BookCatalogs.normalise(candidate.title);
    if (_markers.any((m) => candidateText.contains(m) && !queryText.contains(m))) {
      points = points - 50 < 0 ? 0 : points - 50;
    }
    return points;
  }

  /// The best candidate at or above the threshold (the first of equal scores), with its score.
  static ({NovelCatalogDetails details, int score})? best(NovelDetailsQuery query, List<NovelCatalogDetails> candidates) {
    ({NovelCatalogDetails details, int score})? best;
    for (final candidate in candidates) {
      final points = score(query, candidate);
      if (points >= threshold && (best == null || points > best.score)) best = (details: candidate, score: points);
    }
    return best;
  }
}

// MARK: - Cache

/// The file `<caches>/novels/details/<novel id>.json`: the last answer, never in a backup.
class NovelDetailsCacheEntry {
  const NovelDetailsCacheEntry({required this.fetchedAt, this.details});
  final int fetchedAt;

  /// null: the search found no match.
  final NovelCatalogDetails? details;

  factory NovelDetailsCacheEntry.fromJson(Map<String, dynamic> json) => NovelDetailsCacheEntry(
        fetchedAt: (json['fetchedAt'] as num).toInt(),
        details: json['details'] is Map<String, dynamic>
            ? NovelCatalogDetails.fromJson(json['details'] as Map<String, dynamic>)
            : null,
      );

  Map<String, Object?> toJson() => {'fetchedAt': fetchedAt, 'details': details?.toJson()};
}

enum DetailsFreshness {
  /// Show it, ask nothing.
  fresh,

  /// Show it, refresh in the background.
  stale,

  /// Nothing usable: fetch (or auto-match).
  missing,
}

class NovelCoverEntry {
  const NovelCoverEntry({required this.fetchedAt, this.cover});
  final int fetchedAt;

  /// null: no match.
  final String? cover;

  factory NovelCoverEntry.fromJson(Map<String, dynamic> json) =>
      NovelCoverEntry(fetchedAt: (json['fetchedAt'] as num).toInt(), cover: json['cover'] as String?);

  Map<String, Object?> toJson() => {'fetchedAt': fetchedAt, 'cover': cover};
}

abstract final class NovelDetailsCache {
  /// A linked novel's details are refreshed in the background after this many days.
  static const ttlDays = 30;

  /// "No match found" is remembered this many days, so a page open does not search again.
  static const noMatchTtlDays = 1;
  static const dayMs = 86400000;

  static DetailsFreshness freshness(NovelDetailsCacheEntry? entry, DetailsLinkState link, int now) {
    if (entry == null) return DetailsFreshness.missing;
    final age = now - entry.fetchedAt;
    final details = entry.details;
    if (link is DetailsLinked && details != null && details.catalog == link.link.catalog && details.id == link.link.id) {
      return age < ttlDays * dayMs ? DetailsFreshness.fresh : DetailsFreshness.stale;
    }
    if (link is DetailsUnset && details == null && age < noMatchTtlDays * dayMs) return DetailsFreshness.fresh;
    return DetailsFreshness.missing;
  }

  /// Looked-up covers (hits and misses) are kept for [ttlDays] days, so each novel is looked up once.
  static bool coverFresh(NovelCoverEntry entry, int now) => now - entry.fetchedAt < ttlDays * dayMs;
}

// MARK: - The page

enum DetailsOrigin { entry, catalog }

class DetailsRow {
  const DetailsRow(this.label, this.value);
  final String label;
  final String value;

  @override
  bool operator ==(Object other) => other is DetailsRow && other.label == label && other.value == value;

  @override
  int get hashCode => Object.hash(label, value);
}

class DetailsStars {
  const DetailsStars({required this.full, required this.half});
  final int full;
  final bool half;

  @override
  bool operator ==(Object other) => other is DetailsStars && other.full == full && other.half == half;

  @override
  int get hashCode => Object.hash(full, half);
}

class NovelEntryFields {
  const NovelEntryFields({this.description, this.genres = const [], this.coverUrl});
  final String? description;
  final List<String> genres;
  final String? coverUrl;
}

class NovelDetailsMerged {
  const NovelDetailsMerged({
    this.description,
    this.descriptionFrom,
    required this.genres,
    this.genresFrom,
    this.coverUrl,
    this.coverFrom,
    this.coverFallback,
    required this.rows,
    this.stars,
    this.source,
    this.sourceUrl,
  });

  final String? description;
  final DetailsOrigin? descriptionFrom;
  final List<String> genres;
  final DetailsOrigin? genresFrom;
  final String? coverUrl;
  final DetailsOrigin? coverFrom;

  /// Shown when the entry's cover fails to load.
  final String? coverFallback;
  final List<DetailsRow> rows;
  final DetailsStars? stars;
  final String? source;
  final String? sourceUrl;
}

/// How the title page fills gaps from the catalog and what the Details block says. The entry's own fields are never
/// overwritten; the catalog only fills what is missing (`fill-cases.json`).
abstract final class NovelDetailsPage {
  /// An entry description shorter than this (trimmed) gives way to a longer catalog one.
  static const shortDescription = 60;
  static const maxGenres = 8;

  /// The rating rounded to the nearest half star.
  static DetailsStars? stars(double? rating) {
    if (rating == null || rating <= 0) return null;
    final halves = ((rating > 5 ? 5.0 : rating) * 2).round();
    return DetailsStars(full: halves ~/ 2, half: halves % 2 == 1);
  }

  static String _grouped(int number) {
    final digits = number.toString();
    final out = StringBuffer();
    var offset = 0;
    for (final digit in digits.split('').reversed) {
      if (offset > 0 && offset % 3 == 0 && digit != '-') out.write(',');
      out.write(digit);
      offset++;
    }
    return out.toString().split('').reversed.join();
  }

  static String _positionText(double value) => value == value.roundToDouble() ? value.toInt().toString() : value.toString();

  static String seriesLine(DetailsSeries series) {
    final position = series.position;
    if (position == null) return currentL10n().coreBookSeries(series.name);
    return currentL10n().coreBookOfSeries(_positionText(position), series.name);
  }

  static List<DetailsRow> rows(NovelCatalogDetails details) {
    final rows = <DetailsRow>[];
    final l10n = currentL10n();
    final rating = details.rating;
    if (rating != null && rating > 0) {
      var value = rating.toStringAsFixed(1);
      final count = details.ratingCount;
      if (count != null && count > 0) value += ' · ${l10n.coreBookRatingCount(count, _grouped(count))}';
      rows.add(DetailsRow(l10n.coreBookRowRating, value));
    }
    if ((details.pages ?? 0) > 0) rows.add(DetailsRow(l10n.coreBookRowPages, details.pages.toString()));
    if (details.year != null && details.year != 0) rows.add(DetailsRow(l10n.coreBookRowFirstPublished, details.year.toString()));
    if (details.publisher != null && details.publisher!.isNotEmpty) rows.add(DetailsRow(l10n.coreBookRowPublisher, details.publisher!));
    if (details.series != null) rows.add(DetailsRow(l10n.coreBookRowSeries, seriesLine(details.series!)));
    if (details.isbn != null && details.isbn!.isNotEmpty) rows.add(DetailsRow('ISBN', details.isbn!));
    return rows;
  }

  static NovelDetailsMerged merge(NovelEntryFields entry, NovelCatalogDetails? details) {
    final own = entry.description?.trim() ?? '';
    final theirs = details?.description?.trim() ?? '';
    String? description = own.isEmpty ? null : own;
    DetailsOrigin? descriptionFrom = own.isEmpty ? null : DetailsOrigin.entry;
    if (theirs.isNotEmpty && own.runes.length < shortDescription && theirs.runes.length > own.runes.length) {
      description = theirs;
      descriptionFrom = DetailsOrigin.catalog;
    }
    final hasGenres = entry.genres.isNotEmpty;
    final catalogGenres = details?.genres ?? const <String>[];
    final genres = hasGenres ? entry.genres : catalogGenres.take(maxGenres).toList();
    final cover = entry.coverUrl == null || entry.coverUrl!.isEmpty ? null : entry.coverUrl;
    final theirCover = details?.coverUrl == null || details!.coverUrl!.isEmpty ? null : details.coverUrl;
    return NovelDetailsMerged(
      description: description,
      descriptionFrom: descriptionFrom,
      genres: genres,
      genresFrom: genres.isEmpty ? null : (hasGenres ? DetailsOrigin.entry : DetailsOrigin.catalog),
      coverUrl: cover ?? theirCover,
      coverFrom: cover != null ? DetailsOrigin.entry : (theirCover != null ? DetailsOrigin.catalog : null),
      coverFallback: cover != null ? theirCover : null,
      rows: details == null ? const [] : rows(details),
      stars: details == null ? null : stars(details.rating),
      source: details == null ? null : currentL10n().coreBookFrom(details.catalog.label),
      sourceUrl: details?.linkUrl,
    );
  }
}

// MARK: - Covers per source

enum CoverMode { source, catalog }

enum CoverEntryState { ok, missing, failed }

enum CoverCatalogState { match, matchFailed, none, pending }

enum CoverShown { entry, catalog, placeholder }

abstract final class NovelCoverPick {
  /// Which cover a novel shows (`cover-cases.json`). `source` (default): the plugin's, the catalog's only when the
  /// plugin's is missing or failed to load. `catalog` (Catalog first): the matched catalog cover, else the plugin's.
  static CoverShown pick(CoverMode mode, {required CoverEntryState entry, required CoverCatalogState catalog}) {
    if (mode == CoverMode.catalog) {
      if (catalog == CoverCatalogState.match) return CoverShown.catalog;
      return entry == CoverEntryState.ok ? CoverShown.entry : CoverShown.placeholder;
    }
    if (entry == CoverEntryState.ok) return CoverShown.entry;
    return catalog == CoverCatalogState.match ? CoverShown.catalog : CoverShown.placeholder;
  }

  /// At most this many catalog lookups run at a time.
  static const maxInFlight = 2;
}

/// The lazy lookup of catalog covers: at most [limit] lookups in flight, in the order they were asked; a key is
/// looked up once (a result, null included, is kept); a failure is not kept, so a later ask tries again.
class LookupQueue<V> {
  LookupQueue({this.limit = NovelCoverPick.maxInFlight, required this.run, required this.done});

  final int limit;
  final Future<V> Function(String key) run;
  final void Function(String key, V value) done;

  final Map<String, V> _results = {};
  final Set<String> _asked = {};
  final List<String> _waiting = [];
  int _flying = 0;

  bool has(String key) => _results.containsKey(key);

  V? value(String key) => _results[key];

  int get inFlight => _flying;

  /// Asks for [key]: nothing happens when it is known, waiting or running.
  void ask(String key) {
    if (_results.containsKey(key) || _asked.contains(key)) return;
    _asked.add(key);
    _waiting.add(key);
    _pump();
  }

  void _pump() {
    while (_flying < limit && _waiting.isNotEmpty) {
      final key = _waiting.removeAt(0);
      _flying++;
      unawaited(() async {
        try {
          final value = await run(key);
          _results[key] = value;
          done(key, value);
        } catch (_) {
          // A failure is not kept.
        }
        _flying--;
        _asked.remove(key);
        _pump();
      }());
    }
  }
}

// MARK: - Requests

abstract final class NovelDetailsRequests {
  static const openLibraryFields = 'key,title,subtitle,author_name,first_publish_year,cover_i,isbn,ratings_average,'
      'ratings_count,number_of_pages_median,publisher,subject';

  static String openLibrarySearch({required String title, String? author, required int limit}) {
    var url = 'https://openlibrary.org/search.json?title=${Opds.encodeComponent(BookCatalogs.mainTitle(title).trim())}';
    final first = author == null ? null : NovelDetailsMatch.splitAuthors(author).firstOrNull;
    if (first != null) url += '&author=${Opds.encodeComponent(first.trim())}';
    return '$url&limit=$limit&fields=$openLibraryFields';
  }

  /// One work by id (the search with `key:`; the description comes from [openLibraryWork]).
  static String openLibraryById(String id) =>
      'https://openlibrary.org/search.json?q=key%3A%2Fworks%2F${Opds.encodeComponent(id.trim())}&limit=1'
      '&fields=$openLibraryFields';

  static String openLibraryWork(String id) => 'https://openlibrary.org/works/${Opds.encodeComponent(id.trim())}.json';

  static String googleBooksSearch({required String title, String? author, required int limit}) {
    var query = 'intitle:"${BookCatalogs.mainTitle(title)}"';
    final first = author == null ? null : NovelDetailsMatch.splitAuthors(author).firstOrNull;
    if (first != null) query += ' inauthor:"$first"';
    return 'https://www.googleapis.com/books/v1/volumes?q=${Opds.encodeComponent(query.trim())}'
        '&maxResults=$limit&printType=books';
  }

  static String googleBooksVolume(String id) =>
      'https://www.googleapis.com/books/v1/volumes/${Opds.encodeComponent(id.trim())}';

  static const _aniListFields = 'id title { userPreferred romaji english native } coverImage { large extraLarge } '
      'description(asHtml: false) genres averageScore volumes chapters startDate { year } siteUrl '
      'staff(perPage: 4, sort: RELEVANCE) { edges { role node { name { full } } } }';

  /// Variables: `{"search": "<title>"}`. Public, no token; adult titles left out like Discover.
  static const aniListSearch = 'query (\$search: String) { Page(page: 1, perPage: 10) { media(type: MANGA, '
      'format: NOVEL, search: \$search, isAdult: false) { $_aniListFields } } }';

  /// Variables: `{"id": <number>}`.
  static const aniListMedia = 'query (\$id: Int) { Media(id: \$id, type: MANGA) { $_aniListFields } }';
}

// MARK: - Parsers

abstract final class NovelDetailsParser {
  static String? _text(Object? value) {
    if (value is! String) return null;
    final t = value.trim();
    return t.isEmpty ? null : t;
  }

  static List<String> _strings(Object? value) =>
      value is List ? [for (final v in value) ?_text(v)] : const [];

  static int? _integer(Object? value) => value is num ? value.toInt() : null;

  static double? _double(Object? value) => value is num ? value.toDouble() : null;

  static double _oneDecimal(double value) => (value * 10).round() / 10;

  /// Dedupes in order (ASCII case-insensitive) and keeps at most 8.
  static List<String> _genres(List<String> list) {
    final out = <String>[];
    for (final genre in list) {
      if (!out.any((o) => _asciiLower(o) == _asciiLower(genre))) out.add(genre);
    }
    return out.take(8).toList();
  }

  static String _asciiLower(String text) =>
      String.fromCharCodes([for (final c in text.runes) c >= 65 && c <= 90 ? c + 32 : c]);

  static String _https(String url) => url.startsWith('http://') ? 'https://${url.substring(7)}' : url;

  static String _titled(String title, Object? subtitle) {
    final main = title.trim();
    final sub = _text(subtitle);
    if (sub != null && !title.toLowerCase().contains(sub.toLowerCase())) return '$main: $sub';
    return main;
  }

  // MARK: Text

  static String _trimEnd(String line) {
    final runes = line.runes.toList();
    var end = runes.length;
    while (end > 0 && isSpaceRune(runes[end - 1])) {
      end--;
    }
    return String.fromCharCodes(runes.sublist(0, end));
  }

  static bool _isAsciiLetter(int c) => (c >= 65 && c <= 90) || (c >= 97 && c <= 122);

  /// Plain text from a catalog's description: `<br>` and `</p>` become line breaks, other tags go, entities decode,
  /// blank runs shrink to one blank line.
  static String cleanText(String raw) {
    final normalised = raw.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    final chars = normalised.runes.toList();
    final out = StringBuffer();
    var index = 0;
    while (index < chars.length) {
      final char = chars[index];
      final next = index + 1 < chars.length ? chars[index + 1] : null;
      final tagStart = char == 0x3C && next != null && (_isAsciiLetter(next) || next == 0x2F || next == 0x21);
      final end = tagStart ? chars.indexOf(0x3E, index) : -1;
      if (tagStart && end >= 0) {
        final tag = String.fromCharCodes(chars.sublist(index + 1, end)).toLowerCase();
        final closing = tag.startsWith('/');
        var i = 0;
        while (i < tag.length && tag[i] == '/') {
          i++;
        }
        var j = i;
        while (j < tag.length && (_isAsciiLetter(tag.codeUnitAt(j)) || (tag.codeUnitAt(j) >= 48 && tag.codeUnitAt(j) <= 57))) {
          j++;
        }
        final name = tag.substring(i, j);
        if (name == 'br') {
          out.write('\n');
        } else if (closing && const ['p', 'div', 'h1', 'h2', 'h3', 'blockquote'].contains(name)) {
          out.write('\n\n');
        } else if (closing && name == 'li') {
          out.write('\n');
        }
        index = end + 1;
      } else {
        out.writeCharCode(char);
        index++;
      }
    }
    final decoded = out
        .toString()
        .replaceAll('&nbsp;', ' ')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&quot;', '"')
        .replaceAll('&#39;', "'")
        .replaceAll('&apos;', "'")
        .replaceAll('&amp;', '&');
    final cleaned = <String>[];
    for (final line in decoded.split('\n').map(_trimEnd)) {
      if (line.isEmpty && (cleaned.isEmpty || cleaned.last.isEmpty)) continue;
      cleaned.add(line);
    }
    return cleaned.join('\n').trim();
  }

  // MARK: Series

  /// `Name (Series #2)`, `(Series, Book 2)`, `(Series Vol. 2)`: the series and the position, from a trailing bracket.
  static DetailsSeries? seriesFromTitle(String title) {
    final trimmed = title.trim();
    if (!trimmed.endsWith(')')) return null;
    final withoutClose = trimmed.substring(0, trimmed.length - 1);
    final open = withoutClose.lastIndexOf('(');
    if (open < 0) return null;
    final inner = withoutClose.substring(open + 1);
    String name;
    String number;
    final hash = inner.indexOf('#');
    if (hash >= 0) {
      name = inner.substring(0, hash);
      number = inner.substring(hash + 1);
    } else {
      final list = inner.split(RegExp(r'\s+')).where((s) => s.isNotEmpty).toList();
      if (list.length < 3) return null;
      var marker = list[list.length - 2].toLowerCase();
      while (marker.endsWith('.')) {
        marker = marker.substring(0, marker.length - 1);
      }
      if (!const ['vol', 'volume', 'book', 'part', 'bk', 'no'].contains(marker)) return null;
      final at = inner.lastIndexOf(list[list.length - 2]);
      if (at < 0) return null;
      name = inner.substring(0, at);
      number = list.last;
    }
    var cleanName = name.trim();
    while (cleanName.isNotEmpty && ',;:'.contains(cleanName[cleanName.length - 1])) {
      cleanName = cleanName.substring(0, cleanName.length - 1);
    }
    cleanName = cleanName.trim();
    final position = double.tryParse(number.trim());
    if (position == null || cleanName.isEmpty) return null;
    return DetailsSeries(name: cleanName, position: position);
  }

  /// A subtitle that is only a series position ("Wayfarers, Book 2").
  static DetailsSeries? _subtitleSeries(String subtitle) => seriesFromTitle('(${subtitle.trim()})');

  // MARK: Open Library

  static NovelCatalogDetails? _openLibraryDoc(Object? any) {
    if (any is! Map<String, dynamic>) return null;
    final key = any['key'];
    if (key is! String || !key.startsWith('/works/') || key.length <= '/works/'.length) return null;
    final title = _text(any['title']);
    if (title == null) return null;
    final id = key.substring('/works/'.length);
    final out = NovelCatalogDetails(catalog: DetailsCatalog.openLibrary, id: id, title: _titled(title, any['subtitle']));
    out.authors = _strings(any['author_name']);
    out.year = _integer(any['first_publish_year']);
    final cover = _integer(any['cover_i']);
    out.coverUrl = cover != null && cover > 0 ? 'https://covers.openlibrary.org/b/id/$cover-L.jpg' : null;
    out.genres = _genres(_strings(any['subject']));
    final rating = _double(any['ratings_average']);
    out.rating = rating != null && rating > 0 ? _oneDecimal(rating) : null;
    final count = _integer(any['ratings_count']);
    out.ratingCount = count != null && count > 0 ? count : null;
    final pages = _integer(any['number_of_pages_median']);
    out.pages = pages != null && pages > 0 ? pages : null;
    out.publisher = _strings(any['publisher']).firstOrNull;
    out.isbn = BookCatalogs.bestIsbn(_strings(any['isbn']));
    out.series = seriesFromTitle(out.title);
    out.linkUrl = 'https://openlibrary.org/works/$id';
    return out;
  }

  /// Open Library's `search.json`: one candidate per work.
  static List<NovelCatalogDetails> openLibrary(Object? json) {
    final docs = json is Map<String, dynamic> && json['docs'] is List ? json['docs'] as List : const [];
    return [for (final d in docs) ?_openLibraryDoc(d)];
  }

  /// The description of `/works/<id>.json` (a string, or `{"value": ...}`).
  static String? openLibraryWork(Object? json) {
    final root = json is Map<String, dynamic> ? json : null;
    final d = root?['description'];
    final raw = _text(d) ?? _text(d is Map<String, dynamic> ? d['value'] : null);
    if (raw == null) return null;
    final cleaned = cleanText(raw);
    return cleaned.isEmpty ? null : cleaned;
  }

  // MARK: Google Books

  static NovelCatalogDetails? _googleVolume(Object? any) {
    if (any is! Map<String, dynamic>) return null;
    final info = any['volumeInfo'];
    if (info is! Map<String, dynamic>) return null;
    final id = _text(any['id']);
    final title = _text(info['title']);
    if (id == null || title == null) return null;
    final out = NovelCatalogDetails(catalog: DetailsCatalog.googleBooks, id: id, title: _titled(title, info['subtitle']));
    out.authors = _strings(info['authors']);
    final published = info['publishedDate'];
    out.year = published is String ? int.tryParse(published.substring(0, published.length < 4 ? published.length : 4)) : null;
    final images = info['imageLinks'];
    if (images is Map<String, dynamic>) {
      for (final k in const ['extraLarge', 'large', 'medium', 'thumbnail', 'smallThumbnail']) {
        final t = _text(images[k]);
        if (t != null) {
          out.coverUrl = _https(t).replaceAll('&edge=curl', '');
          break;
        }
      }
    }
    final description = _text(info['description']);
    if (description != null) {
      final cleaned = cleanText(description);
      out.description = cleaned.isEmpty ? null : cleaned;
    }
    out.genres = _genres([
      for (final category in _strings(info['categories'])) for (final part in category.split('/')) part.trim(),
    ].where((s) => s.isNotEmpty).toList());
    final rating = _double(info['averageRating']);
    out.rating = rating != null && rating > 0 ? _oneDecimal(rating) : null;
    final count = _integer(info['ratingsCount']);
    out.ratingCount = count != null && count > 0 ? count : null;
    final pages = _integer(info['pageCount']);
    out.pages = pages != null && pages > 0 ? pages : null;
    out.publisher = _text(info['publisher']);
    final ids = <String>[];
    final identifiers = info['industryIdentifiers'];
    if (identifiers is List) {
      for (final e in identifiers) {
        if (e is Map<String, dynamic> && (e['type'] == 'ISBN_13' || e['type'] == 'ISBN_10')) {
          final v = _text(e['identifier']);
          if (v != null) ids.add(v);
        }
      }
    }
    out.isbn = BookCatalogs.bestIsbn(ids);
    final subtitle = info['subtitle'];
    out.series = seriesFromTitle(title) ?? (subtitle is String ? _subtitleSeries(subtitle) : null);
    final link = _text(info['infoLink']);
    out.linkUrl = link != null ? _https(link) : 'https://books.google.com/books?id=$id';
    return out;
  }

  /// Google Books `volumes?q=`: one candidate per item.
  static List<NovelCatalogDetails> googleBooks(Object? json) {
    final items = json is Map<String, dynamic> && json['items'] is List ? json['items'] as List : const [];
    return [for (final i in items) ?_googleVolume(i)];
  }

  /// Google Books `volumes/<id>`.
  static NovelCatalogDetails? googleVolumeDetails(Object? json) => json == null ? null : _googleVolume(json);

  // MARK: AniList

  static NovelCatalogDetails? _aniListMedia(Object? any) {
    if (any is! Map<String, dynamic>) return null;
    final id = _integer(any['id']);
    if (id == null || id <= 0) return null;
    final titles = any['title'];
    final names = <String>[];
    if (titles is Map<String, dynamic>) {
      for (final k in const ['userPreferred', 'english', 'romaji', 'native']) {
        final t = _text(titles[k]);
        if (t != null) names.add(t);
      }
    }
    if (names.isEmpty) return null;
    final title = names.removeAt(0);
    names.removeWhere((n) => n == title);
    final alt = <String>[];
    for (final name in names) {
      if (alt.isEmpty || alt.last != name) alt.add(name);
    }
    final out = NovelCatalogDetails(catalog: DetailsCatalog.aniList, id: id.toString(), title: title);
    out.altTitles = alt;
    final staff = any['staff'];
    final edges = staff is Map<String, dynamic> && staff['edges'] is List ? staff['edges'] as List : const [];
    for (final edge in edges) {
      if (edge is! Map<String, dynamic>) continue;
      final node = edge['node'];
      final name = node is Map<String, dynamic> && node['name'] is Map<String, dynamic>
          ? _text((node['name'] as Map<String, dynamic>)['full'])
          : null;
      final role = edge['role'];
      if (name != null && (role is String ? role : '').toLowerCase().contains('story')) out.authors.add(name);
    }
    final start = any['startDate'];
    out.year = start is Map<String, dynamic> ? _integer(start['year']) : null;
    final cover = any['coverImage'];
    if (cover is Map<String, dynamic>) out.coverUrl = _text(cover['extraLarge']) ?? _text(cover['large']);
    final description = _text(any['description']);
    if (description != null) {
      final cleaned = cleanText(description);
      out.description = cleaned.isEmpty ? null : cleaned;
    }
    out.genres = _genres(_strings(any['genres']));
    final score = _double(any['averageScore']);
    out.rating = score != null && score > 0 ? _oneDecimal(score / 20) : null;
    out.linkUrl = _text(any['siteUrl']) ?? 'https://anilist.co/manga/$id';
    return out;
  }

  /// AniList `data.Page.media`.
  static List<NovelCatalogDetails> aniList(Object? json) {
    final data = json is Map<String, dynamic> ? json['data'] : null;
    final page = data is Map<String, dynamic> ? data['Page'] : null;
    final media = page is Map<String, dynamic> && page['media'] is List ? page['media'] as List : const [];
    return [for (final m in media) ?_aniListMedia(m)];
  }

  /// AniList `data.Media`.
  static NovelCatalogDetails? aniListSingle(Object? json) {
    final data = json is Map<String, dynamic> ? json['data'] : null;
    return _aniListMedia(data is Map<String, dynamic> ? data['Media'] : null);
  }
}
