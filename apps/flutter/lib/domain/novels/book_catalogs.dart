/// Book search and metadata: Open Library, Google Books and AniList light novels merged into one [CatalogBook], and
/// the rule for "Find a copy". Ported from desktop's `yorin_novel::books` and Android's `BookCatalogs`, tested on the
/// same samples.
///
/// - Open Library: `search.json`, `trending/daily.json`, covers by cover id (no key).
/// - Google Books: its shared keyless quota answers HTTP 429 at times, so it is only a second source: a failure
///   leaves Open Library's answer alone.
library;

import 'opds.dart';
import 'text_fold.dart';

/// One book, merged over the catalogues that know it. Ids stay null where a catalogue does not list it.
class CatalogBook {
  const CatalogBook({
    required this.title,
    this.authors = const [],
    this.year,
    this.coverUrl,
    this.description,
    this.isbn,
    this.openLibrary,
    this.google,
    this.anilist,
    this.lightNovel = false,
  });

  final String title;
  final List<String> authors;
  final int? year;
  final String? coverUrl;
  final String? description;

  /// ISBN-13 where known, else ISBN-10.
  final String? isbn;

  /// The Open Library work id (`OL27482W`).
  final String? openLibrary;
  final String? google;
  final String? anilist;

  /// A light novel (AniList's format NOVEL): the library tags it as one.
  final bool lightNovel;

  /// A catalogue id with the title: a title alone repeats across editions.
  String get id => title + (openLibrary ?? anilist ?? google ?? isbn ?? '');

  /// The `novel_external_id` pairs this book gives (Google's id is not stored).
  Map<String, String> get externalIds => {
        'openlibrary': ?openLibrary,
        'isbn': ?isbn,
        'anilist': ?anilist,
      };

  CatalogBook copyWith({
    List<String>? authors,
    int? year,
    String? coverUrl,
    String? description,
    String? isbn,
    String? openLibrary,
    String? google,
    String? anilist,
    bool? lightNovel,
  }) =>
      CatalogBook(
        title: title,
        authors: authors ?? this.authors,
        year: year ?? this.year,
        coverUrl: coverUrl ?? this.coverUrl,
        description: description ?? this.description,
        isbn: isbn ?? this.isbn,
        openLibrary: openLibrary ?? this.openLibrary,
        google: google ?? this.google,
        anilist: anilist ?? this.anilist,
        lightNovel: lightNovel ?? this.lightNovel,
      );

  @override
  bool operator ==(Object other) =>
      other is CatalogBook &&
      other.title == title &&
      _listEq(other.authors, authors) &&
      other.year == year &&
      other.coverUrl == coverUrl &&
      other.description == description &&
      other.isbn == isbn &&
      other.openLibrary == openLibrary &&
      other.google == google &&
      other.anilist == anilist &&
      other.lightNovel == lightNovel;

  @override
  int get hashCode =>
      Object.hash(title, Object.hashAll(authors), year, coverUrl, description, isbn, openLibrary, google, anilist, lightNovel);

  static bool _listEq(List<String> a, List<String> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}

abstract final class BookCatalogs {
  /// Generic, nothing about the user.
  static const userAgent = 'Yorin (https://yorin.app)';

  static const _openLibrarySearch = 'https://openlibrary.org/search.json';
  static const _openLibraryTrending = 'https://openlibrary.org/trending/daily.json';
  static const _openLibraryCovers = 'https://covers.openlibrary.org';
  static const _googleBooks = 'https://www.googleapis.com/books/v1/volumes';

  static String openLibrarySearchUrl(String query, {required int limit}) {
    final text = Opds.encodeComponent(query.trim());
    return '$_openLibrarySearch?q=$text&limit=$limit'
        '&fields=key,title,subtitle,author_name,first_publish_year,cover_i,isbn';
  }

  static String openLibraryTrendingUrl({required int limit}) => '$_openLibraryTrending?limit=$limit';

  /// A cover by its Open Library cover id (`M` is about 180 px wide).
  static String openLibraryCover(int id) => '$_openLibraryCovers/b/id/$id-M.jpg';

  static String googleBooksUrl(String query, {required int limit}) {
    final text = Opds.encodeComponent(query.trim());
    return '$_googleBooks?q=$text&maxResults=$limit&printType=books'
        '&fields=items(id,volumeInfo(title,subtitle,authors,publishedDate,description,'
        'industryIdentifiers,imageLinks))';
  }

  // MARK: Parsing

  static List<String> _strings(Object? value) => value is List
      ? [
          for (final v in value)
            if (v is String && v.trim().isNotEmpty) v.trim(),
        ]
      : const [];

  static int? _integer(Object? value) => value is num ? value.toInt() : null;

  static String? _blankToNull(Object? value) => value is String && value.trim().isNotEmpty ? value : null;

  static bool _digits(String s) => s.isNotEmpty && s.codeUnits.every((c) => c >= 0x30 && c <= 0x39);

  /// An ISBN-13 from a list, else the first ISBN-10 (digits and a trailing X).
  static String? bestIsbn(List<String> list) {
    final clean = [for (final s in list) s.replaceAll('-', '')];
    for (final c in clean) {
      if (c.length == 13 && _digits(c)) return c;
    }
    for (final c in clean) {
      if (c.length == 10 && _digits(c.substring(0, 9))) return c;
    }
    return null;
  }

  static String? _workId(String key) =>
      key.startsWith('/works/') && key.length > '/works/'.length ? key.substring('/works/'.length) : null;

  /// "Title: Subtitle" unless the subtitle is already in the title.
  static String _titled(String title, Object? subtitle) {
    final sub = subtitle is String && subtitle.trim().isNotEmpty ? subtitle.trim() : null;
    final main = title.trim();
    if (sub != null && !title.toLowerCase().contains(sub.toLowerCase())) return '$main: $sub';
    return main;
  }

  /// The books in an Open Library answer: `docs` of `search.json`, or `works` of the trending lists.
  static List<CatalogBook> parseOpenLibrary(Object? json) {
    final root = json is Map<String, dynamic> ? json : const <String, dynamic>{};
    final list = root['docs'] is List ? root['docs'] as List : (root['works'] is List ? root['works'] as List : const []);
    final out = <CatalogBook>[];
    for (final element in list) {
      if (element is! Map<String, dynamic>) continue;
      final title = _blankToNull(element['title']);
      if (title == null) continue;
      final cover = _integer(element['cover_i']);
      final year = _integer(element['first_publish_year']);
      final key = element['key'];
      out.add(CatalogBook(
        title: _titled(title, element['subtitle']),
        authors: _strings(element['author_name']),
        year: year,
        coverUrl: cover != null && cover > 0 ? openLibraryCover(cover) : null,
        isbn: bestIsbn(_strings(element['isbn'])),
        openLibrary: key is String ? _workId(key) : null,
      ));
    }
    return out;
  }

  static String _https(String url) => url.startsWith('http://') ? 'https://${url.substring(7)}' : url;

  /// An answer without `items` (a quota error) is an empty list.
  static List<CatalogBook> parseGoogleBooks(Object? json) {
    final items = json is Map<String, dynamic> && json['items'] is List ? json['items'] as List : const [];
    final out = <CatalogBook>[];
    for (final element in items) {
      if (element is! Map<String, dynamic>) continue;
      final info = element['volumeInfo'];
      if (info is! Map<String, dynamic>) continue;
      final title = _blankToNull(info['title']);
      if (title == null) continue;
      final ids = <String>[];
      final identifiers = info['industryIdentifiers'];
      if (identifiers is List) {
        for (final e in identifiers) {
          if (e is Map<String, dynamic> && (e['type'] == 'ISBN_13' || e['type'] == 'ISBN_10') && e['identifier'] is String) {
            ids.add(e['identifier'] as String);
          }
        }
      }
      final images = info['imageLinks'];
      String? thumb;
      if (images is Map<String, dynamic>) {
        final t = images['thumbnail'] ?? images['smallThumbnail'];
        if (t is String) thumb = _https(t);
      }
      final published = info['publishedDate'];
      final description = info['description'];
      out.add(CatalogBook(
        title: _titled(title, info['subtitle']),
        authors: _strings(info['authors']),
        year: published is String ? int.tryParse(published.substring(0, published.length < 4 ? published.length : 4)) : null,
        coverUrl: thumb,
        description: description is String && description.trim().isNotEmpty ? description.trim() : null,
        isbn: bestIsbn(ids),
        google: element['id'] is String ? element['id'] as String : null,
      ));
    }
    return out;
  }

  // MARK: Merging

  static final _wordChar = RegExp(r'[\p{L}\p{N}]', unicode: true);

  /// Lower case, words of letters and digits only, single spaces (full-width forms folded).
  static String normalise(String text) {
    final words = <String>[];
    final current = StringBuffer();
    for (final rune in compatFold(text).toLowerCase().runes) {
      final ch = String.fromCharCode(rune);
      if (_wordChar.hasMatch(ch)) {
        current.write(ch);
      } else if (current.isNotEmpty) {
        words.add(current.toString());
        current.clear();
      }
    }
    if (current.isNotEmpty) words.add(current.toString());
    return words.join(' ');
  }

  /// The title without its subtitle ("Title: Subtitle", "Title (series)").
  static String mainTitle(String title) {
    var cut = title.length;
    for (var i = 0; i < title.length; i++) {
      if (title[i] == ':' || title[i] == '(') {
        cut = i;
        break;
      }
    }
    return title.substring(0, cut).trim();
  }

  static String _lastWord(String name) => name.split(' ').last;

  static String _key(CatalogBook book) {
    final surname = book.authors.isEmpty ? '' : normalise(_lastWord(book.authors.first));
    return '${normalise(mainTitle(book.title))}|$surname';
  }

  /// Merges lists of results, each in relevance order: lists interleave (every catalogue's best match first), a book
  /// two catalogues share becomes one (the first copy leads, gaps in it are filled from the others), and [limit] caps
  /// the result.
  static List<CatalogBook> merge(List<List<CatalogBook>> lists, {required int limit}) {
    final out = <CatalogBook>[];
    var longest = 0;
    for (final l in lists) {
      if (l.length > longest) longest = l.length;
    }
    for (var index = 0; index < longest; index++) {
      for (final list in lists) {
        if (index >= list.length) continue;
        final book = list[index];
        final bookKey = _key(book);
        final at = out.indexWhere((other) => _key(other) == bookKey || (other.isbn != null && other.isbn == book.isbn));
        if (at >= 0) {
          out[at] = _fill(out[at], book);
        } else {
          out.add(book);
        }
      }
    }
    return out.length > limit ? out.sublist(0, limit) : out;
  }

  static CatalogBook _fill(CatalogBook into, CatalogBook from) => CatalogBook(
        title: into.title,
        authors: into.authors.isEmpty ? from.authors : into.authors,
        year: into.year ?? from.year,
        coverUrl: into.coverUrl ?? from.coverUrl,
        description: into.description ?? from.description,
        isbn: into.isbn ?? from.isbn,
        openLibrary: into.openLibrary ?? from.openLibrary,
        google: into.google ?? from.google,
        anilist: into.anilist ?? from.anilist,
        lightNovel: into.lightNovel || from.lightNovel,
      );

  // MARK: Find a copy

  /// What to type in a source's search box for [book]: the title without its subtitle, plus the first author's
  /// surname for catalogues that search authors too ([withAuthor]).
  static String copyQuery(CatalogBook book, {required bool withAuthor}) {
    final title = mainTitle(book.title);
    if (!withAuthor || book.authors.isEmpty) return title;
    return '$title ${_lastWord(book.authors.first)}';
  }

  static List<String> _words(String text) => normalise(text).split(' ').where((w) => w.isNotEmpty).toList();

  /// Surnames of "Last, First" and "First Last" names alike (Gutenberg lists "Tolkien, J. R. R.").
  static List<String> _surnames(List<String> authors) {
    final out = <String>[];
    for (final author in authors) {
      final name = author.contains(',') ? author.substring(0, author.indexOf(',')) : _lastWord(author);
      out.addAll(_words(name));
    }
    return out.where((w) => w.runes.length > 1).toList();
  }

  /// Whether a source's result ([title], and [authors] where the source gives them) is the book looked for: the same
  /// title (after dropping a subtitle and the `a`/`an`/`the` lead), or one containing the other when the shorter has
  /// at least two words; and, when both sides name authors, a surname in common.
  static bool isCopy(CatalogBook book, {required String title, required List<String> authors}) {
    List<String> strip(String text) {
      final list = _words(mainTitle(text));
      return list.length > 1 && const ['the', 'a', 'an'].contains(list[0]) ? list.sublist(1) : list;
    }

    final want = strip(book.title);
    final got = strip(title);
    if (want.isEmpty || got.isEmpty) return false;
    final short = want.length <= got.length ? want : got;
    final long = want.length <= got.length ? got : want;
    var inside = false;
    if (short.length >= 2 && long.length >= short.length) {
      for (var start = 0; start <= long.length - short.length; start++) {
        var same = true;
        for (var i = 0; i < short.length; i++) {
          if (long[start + i] != short[i]) {
            same = false;
            break;
          }
        }
        if (same) {
          inside = true;
          break;
        }
      }
    }
    final equal = want.length == got.length && Iterable<int>.generate(want.length).every((i) => want[i] == got[i]);
    if (!(equal || inside)) return false;
    final wanted = _surnames(book.authors);
    final found = _surnames(authors);
    return wanted.isEmpty || found.isEmpty || wanted.any(found.contains);
  }
}

/// AniList's light novels (the MANGA type, format NOVEL) as book metadata: search and Discover's trending row. The
/// request goes through the app's AniList client; this holds the documents and reads the answer.
abstract final class AniListLightNovels {
  static const _fields = 'id title { userPreferred romaji english } coverImage { large } '
      'description(asHtml: false) startDate { year } format';

  static const search = 'query (\$search: String, \$perPage: Int) { Page(perPage: \$perPage) '
      '{ media(search: \$search, type: MANGA, format: NOVEL, isAdult: false) { $_fields } } }';

  static const trending = 'query (\$sort: [MediaSort], \$perPage: Int) { Page(page: 1, perPage: \$perPage) '
      '{ media(type: MANGA, sort: \$sort, isAdult: false, format: NOVEL) { $_fields } } }';

  /// The books in the `data` of an answer; AniList gives no authors.
  static List<CatalogBook> parse(Object? data) {
    final page = data is Map<String, dynamic> ? data['Page'] : null;
    final media = page is Map<String, dynamic> && page['media'] is List ? page['media'] as List : const [];
    final out = <CatalogBook>[];
    for (final element in media) {
      if (element is! Map<String, dynamic>) continue;
      final id = element['id'];
      if (id is! num || id.toInt() <= 0) continue;
      final titles = element['title'];
      String? title;
      if (titles is Map<String, dynamic>) {
        for (final k in const ['userPreferred', 'english', 'romaji']) {
          final t = titles[k];
          if (t is String && t.trim().isNotEmpty) {
            title = t;
            break;
          }
        }
      }
      if (title == null) continue;
      final raw = element['description'];
      final description = raw is String ? raw.replaceAll(RegExp('<[^>]*>'), '').trim() : '';
      final start = element['startDate'];
      final cover = element['coverImage'];
      out.add(CatalogBook(
        title: title,
        year: start is Map<String, dynamic> && start['year'] is num ? (start['year'] as num).toInt() : null,
        coverUrl: cover is Map<String, dynamic> && cover['large'] is String ? cover['large'] as String : null,
        description: description.isEmpty ? null : description,
        anilist: id.toInt().toString(),
        lightNovel: true,
      ));
    }
    return out;
  }
}
