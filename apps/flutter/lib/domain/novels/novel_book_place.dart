/// The book takes the page's place (iOS `NovelBookPlace`, `docs/NOVELS_PLAN.md` "Book files" > "Import"; fixture
/// `contracts/fixtures/novels/download/replace-cases.json`): after a book file is downloaded from a plugin entry that
/// has no chapters of its own, the book entry replaces it in the library (categories, date added, tracks, the
/// `details` link) and the entry leaves. A web novel with chapters keeps everything. The same rules run once at
/// startup over books downloaded before this existed.
library;

/// One tracker binding as the rules see it.
class NovelBookPlaceTrack {
  const NovelBookPlaceTrack({required this.tracker, required this.remoteId});
  final int tracker;
  final int remoteId;

  @override
  bool operator ==(Object other) => other is NovelBookPlaceTrack && other.tracker == tracker && other.remoteId == remoteId;
  @override
  int get hashCode => Object.hash(tracker, remoteId);
  @override
  String toString() => 'Track($tracker, $remoteId)';
}

/// What the rules look at in one `novel` row.
class NovelBookPlaceEntry {
  NovelBookPlaceEntry({
    required this.id,
    required this.sourceId,
    required this.url,
    required this.downloaded,
    required this.chapterCount,
    required this.favorite,
    required this.dateAdded,
    required List<int> categories,
    required List<NovelBookPlaceTrack> tracks,
    this.details,
  })  : categories = [...categories],
        tracks = [...tracks];

  final int id;
  final int sourceId;
  final String url;

  /// The row holds a stored book file.
  final bool downloaded;
  final int chapterCount;
  bool favorite;
  int dateAdded;

  /// Sorted ascending.
  List<int> categories;

  /// Sorted by tracker.
  List<NovelBookPlaceTrack> tracks;

  /// The `details` link row's value, if any.
  String? details;

  NovelBookPlaceEntry copy() => NovelBookPlaceEntry(
        id: id,
        sourceId: sourceId,
        url: url,
        downloaded: downloaded,
        chapterCount: chapterCount,
        favorite: favorite,
        dateAdded: dateAdded,
        categories: categories,
        tracks: tracks,
        details: details,
      );
}

/// Where the title page goes after a download.
enum NovelBookNavigate {
  /// The book opens in the entry's place in the navigation history.
  replace,

  /// The entry's page stays.
  stay,
}

abstract final class NovelBookPlace {
  /// `novel_external_id` provider of the catalog details link.
  static const detailsProvider = 'details';

  /// No stored file and no chapters: a catalogue entry that only offers files.
  static bool filesOnly(NovelBookPlaceEntry entry) => !entry.downloaded && entry.chapterCount == 0;

  /// Whether [book] was downloaded from [web]: same source, a stored file, url `<web url>#file:...`.
  static bool isFile(NovelBookPlaceEntry book, NovelBookPlaceEntry web) =>
      book.id != web.id && book.sourceId == web.sourceId && book.downloaded && book.url.startsWith('${web.url}#file:');

  /// The books take [web]'s place (the fixture's `takePlace`). Mutates both.
  static void takePlace(NovelBookPlaceEntry web, List<NovelBookPlaceEntry> books) {
    books.sort((a, b) => a.id.compareTo(b.id));
    for (final book in books) {
      book.favorite = true;
      if (web.favorite) {
        book.categories = ({...book.categories, ...web.categories}.toList()..sort());
        book.dateAdded = web.dateAdded;
      }
      book.details ??= web.details;
    }
    final kept = <NovelBookPlaceTrack>[];
    final webTracks = [...web.tracks]..sort((a, b) => a.tracker.compareTo(b.tracker));
    for (final track in webTracks) {
      final index = books.indexWhere((b) => !b.tracks.any((t) => t.tracker == track.tracker));
      if (index >= 0) {
        books[index].tracks = [...books[index].tracks, track]..sort((a, b) => a.tracker.compareTo(b.tracker));
      } else {
        kept.add(track);
      }
    }
    web.tracks = kept;
    if (web.favorite) {
      web.favorite = false;
      web.categories = [];
    }
  }

  /// After [book] was downloaded from [web]'s page at [now]: the book is in the library, and it takes a files-only
  /// entry's place.
  static NovelBookNavigate afterDownload(NovelBookPlaceEntry web, NovelBookPlaceEntry book, {required int now}) {
    if (!book.favorite) {
      book.favorite = true;
      book.dateAdded = now;
    }
    if (!filesOnly(web)) return NovelBookNavigate.stay;
    takePlace(web, [book]);
    return NovelBookNavigate.replace;
  }

  /// The startup pass: every files-only entry in the library with downloaded books gives them its place.
  static void cleanup(List<NovelBookPlaceEntry> entries) {
    entries.sort((a, b) => a.id.compareTo(b.id));
    for (final web in entries) {
      if (!web.favorite || !filesOnly(web)) continue;
      final books = [for (final e in entries) if (isFile(e, web)) e];
      if (books.isEmpty) continue;
      takePlace(web, books);
    }
  }
}
