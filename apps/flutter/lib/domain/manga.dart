/// Plain models shared by sources, the database and the UI. No Flutter imports (docs/flutter-rewrite.md section 2).
///
/// Field names follow Mihon's source API (`SManga`, `SChapter`, `Page`), which every source family maps onto, so
/// the Mihon plugin, JS sources and the backup codec convert without renaming.
library;

enum MangaStatus {
  unknown(0),
  ongoing(1),
  completed(2),
  licensed(3),
  publishingFinished(4),
  cancelled(5),
  onHiatus(6);

  const MangaStatus(this.code);
  final int code;

  static MangaStatus fromCode(int? code) =>
      MangaStatus.values.firstWhere((s) => s.code == code, orElse: () => MangaStatus.unknown);
}

/// A title as a source lists it (Mihon `SManga`). [url] is the source-relative key.
class SourceManga {
  const SourceManga({
    required this.url,
    required this.title,
    this.thumbnailUrl,
    this.author,
    this.artist,
    this.description,
    this.genres = const [],
    this.status = MangaStatus.unknown,
    this.initialized = false,
  });

  final String url;
  final String title;
  final String? thumbnailUrl;
  final String? author;
  final String? artist;
  final String? description;
  final List<String> genres;
  final MangaStatus status;

  /// True once details were fetched (Mihon's `initialized`).
  final bool initialized;

  SourceManga merge(SourceManga details) => SourceManga(
        url: url,
        title: details.title.isNotEmpty ? details.title : title,
        thumbnailUrl: details.thumbnailUrl ?? thumbnailUrl,
        author: details.author ?? author,
        artist: details.artist ?? artist,
        description: details.description ?? description,
        genres: details.genres.isNotEmpty ? details.genres : genres,
        status: details.status != MangaStatus.unknown ? details.status : status,
        initialized: true,
      );

  factory SourceManga.fromJson(Map<String, Object?> json) => SourceManga(
        url: json['url']! as String,
        title: (json['title'] as String?) ?? '',
        thumbnailUrl: json['thumbnailUrl'] as String?,
        author: json['author'] as String?,
        artist: json['artist'] as String?,
        description: json['description'] as String?,
        genres: _genres(json['genre'] ?? json['genres']),
        status: MangaStatus.fromCode(json['status'] as int?),
        initialized: (json['initialized'] as bool?) ?? false,
      );

  Map<String, Object?> toJson() => {
        'url': url,
        'title': title,
        'thumbnailUrl': thumbnailUrl,
        'author': author,
        'artist': artist,
        'description': description,
        'genres': genres,
        'status': status.code,
        'initialized': initialized,
      };

  static List<String> _genres(Object? value) => switch (value) {
        final List<Object?> list => list.whereType<String>().toList(),
        final String text => text.split(',').map((g) => g.trim()).where((g) => g.isNotEmpty).toList(),
        _ => const [],
      };
}

/// One page of a listing (Mihon `MangasPage`).
class MangasPage {
  const MangasPage(this.mangas, {required this.hasNextPage});
  final List<SourceManga> mangas;
  final bool hasNextPage;
}

/// A chapter as a source lists it (Mihon `SChapter`).
class SourceChapter {
  const SourceChapter({
    required this.url,
    required this.name,
    this.dateUpload = 0,
    this.chapterNumber = -1,
    this.scanlator,
  });

  final String url;
  final String name;

  /// Milliseconds since the epoch, 0 when unknown.
  final int dateUpload;
  final double chapterNumber;
  final String? scanlator;

  factory SourceChapter.fromJson(Map<String, Object?> json) => SourceChapter(
        url: json['url']! as String,
        name: (json['name'] as String?) ?? '',
        dateUpload: (json['dateUpload'] as num?)?.toInt() ?? 0,
        chapterNumber: (json['chapterNumber'] as num?)?.toDouble() ?? -1,
        scanlator: json['scanlator'] as String?,
      );
}

/// One reader page (Mihon `Page`): either a direct [imageUrl] or a [url] the source resolves first.
class ReaderPage {
  const ReaderPage({required this.index, this.url = '', this.imageUrl});
  final int index;
  final String url;
  final String? imageUrl;

  factory ReaderPage.fromJson(Map<String, Object?> json) => ReaderPage(
        index: (json['index'] as num?)?.toInt() ?? 0,
        url: (json['url'] as String?) ?? '',
        imageUrl: json['imageUrl'] as String?,
      );
}
