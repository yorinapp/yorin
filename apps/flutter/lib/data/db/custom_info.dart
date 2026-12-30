/// Edited manga details, ported from iOS `AppDatabase+CustomInfo.swift` (J2K's `CustomMangaManager`). The `mangas`
/// row holds the edited values, so every screen shows them; `manga_custom_info` keeps the edits and what the source
/// last said, so a refresh keeps the edits and "Reset" brings the source's back. No Flutter imports.
library;

import '../../domain/manga.dart';
import 'records.dart';

/// What the user typed in J2K's "Edit" dialog: null or blank fields keep the source's value (J2K's `trimOrNull`).
class MangaInfoEdit {
  const MangaInfoEdit({this.title, this.author, this.artist, this.description, this.genres, this.status});

  final String? title;
  final String? author;
  final String? artist;
  final String? description;
  final List<String>? genres;
  final MangaStatus? status;

  /// Whether nothing differs from the source, which J2K treats as removing the edits.
  bool get isEmpty =>
      title == null && author == null && artist == null && description == null && genres == null && status == null;

  /// Only the fields that differ from what the source says, trimmed; the rest become null so later source changes to
  /// them still show. Mirrors J2K's `updateManga` for non-local manga.
  MangaInfoEdit changesFrom(MangaRecord source) {
    String? changed(String? value, String? original) {
      final trimmed = value?.trim();
      if (trimmed == null || trimmed.isEmpty || trimmed == original) return null;
      return trimmed;
    }

    final tags = [for (final g in genres ?? const <String>[]) if (g.trim().isNotEmpty) g.trim()];
    final originalTags = source.genres;
    final sameTags = tags.length == originalTags.length &&
        Iterable<int>.generate(tags.length).every((i) => tags[i] == originalTags[i]);
    return MangaInfoEdit(
      title: changed(title, source.title),
      author: changed(author, source.author),
      artist: changed(artist, source.artist),
      description: changed(description, source.description),
      genres: tags.isEmpty || sameTags ? null : tags,
      status: status == null || status!.code == source.status ? null : status,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is MangaInfoEdit &&
      other.title == title &&
      other.author == author &&
      other.artist == artist &&
      other.description == description &&
      _listEquals(other.genres, genres) &&
      other.status == status;

  @override
  int get hashCode => Object.hash(title, author, artist, description, genres?.join('\u0000'), status);

  static bool _listEquals(List<String>? a, List<String>? b) {
    if (a == null || b == null) return a == b;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}

/// A row of `manga_custom_info`: a manga's edited details and what the source last said (J2K's `edits.json` entry).
class MangaCustomInfo {
  const MangaCustomInfo({
    required this.mangaId,
    this.title,
    this.author,
    this.artist,
    this.description,
    this.genre,
    this.status,
    required this.sourceTitle,
    this.sourceAuthor,
    this.sourceArtist,
    this.sourceDescription,
    this.sourceGenre,
    required this.sourceStatus,
  });

  /// A new entry for [manga] (holding the source's values) with [edit].
  factory MangaCustomInfo.create(int mangaId, MangaRecord manga, MangaInfoEdit edit) => MangaCustomInfo(
        mangaId: mangaId,
        sourceTitle: manga.title,
        sourceAuthor: manga.author,
        sourceArtist: manga.artist,
        sourceDescription: manga.description,
        sourceGenre: manga.genre,
        sourceStatus: manga.status,
      ).withEdit(edit);

  factory MangaCustomInfo.fromRow(Map<String, Object?> r) => MangaCustomInfo(
        mangaId: (r['manga_id']! as num).toInt(),
        title: r['title'] as String?,
        author: r['author'] as String?,
        artist: r['artist'] as String?,
        description: r['description'] as String?,
        genre: r['genre'] as String?,
        status: (r['status'] as num?)?.toInt(),
        sourceTitle: r['source_title']! as String,
        sourceAuthor: r['source_author'] as String?,
        sourceArtist: r['source_artist'] as String?,
        sourceDescription: r['source_description'] as String?,
        sourceGenre: r['source_genre'] as String?,
        sourceStatus: (r['source_status']! as num).toInt(),
      );

  static const columns = [
    'manga_id', 'title', 'author', 'artist', 'description', 'genre', 'status', 'source_title', 'source_author', //
    'source_artist', 'source_description', 'source_genre', 'source_status',
  ];

  List<Object?> get values => [
        mangaId, title, author, artist, description, genre, status, sourceTitle, sourceAuthor, sourceArtist, //
        sourceDescription, sourceGenre, sourceStatus,
      ];

  final int mangaId;
  final String? title;
  final String? author;
  final String? artist;
  final String? description;
  final String? genre;
  final int? status;
  final String sourceTitle;
  final String? sourceAuthor;
  final String? sourceArtist;
  final String? sourceDescription;
  final String? sourceGenre;
  final int sourceStatus;

  /// The entry with its edited fields replaced by [edit].
  MangaCustomInfo withEdit(MangaInfoEdit edit) => MangaCustomInfo(
        mangaId: mangaId,
        title: edit.title,
        author: edit.author,
        artist: edit.artist,
        description: edit.description,
        genre: edit.genres?.join(', '),
        status: edit.status?.code,
        sourceTitle: sourceTitle,
        sourceAuthor: sourceAuthor,
        sourceArtist: sourceArtist,
        sourceDescription: sourceDescription,
        sourceGenre: sourceGenre,
        sourceStatus: sourceStatus,
      );

  /// The edit as the dialog shows it.
  MangaInfoEdit get edit => MangaInfoEdit(
        title: title,
        author: author,
        artist: artist,
        description: description,
        genres: genre == null
            ? null
            : [for (final g in genre!.split(',')) if (g.trim().isNotEmpty) g.trim()],
        status: status == null || !MangaStatus.values.any((s) => s.code == status) ? null : MangaStatus.fromCode(status),
      );

  /// The manga with the source's values put back.
  MangaRecord restoreSource(MangaRecord manga) => manga.withInfo(
        title: sourceTitle,
        author: sourceAuthor,
        artist: sourceArtist,
        description: sourceDescription,
        genre: sourceGenre,
        status: sourceStatus,
      );

  /// Remembers what the source now says, from a manga holding the source's values.
  MangaCustomInfo recordSource(MangaRecord manga) => MangaCustomInfo(
        mangaId: mangaId,
        title: title,
        author: author,
        artist: artist,
        description: description,
        genre: genre,
        status: status,
        sourceTitle: manga.title,
        sourceAuthor: manga.author,
        sourceArtist: manga.artist,
        sourceDescription: manga.description,
        sourceGenre: manga.genre,
        sourceStatus: manga.status,
      );

  /// The manga with the edits laid over its source values.
  MangaRecord applyEdits(MangaRecord manga) => manga.withInfo(
        title: title ?? sourceTitle,
        author: author ?? sourceAuthor,
        artist: artist ?? sourceArtist,
        description: description ?? sourceDescription,
        genre: genre ?? sourceGenre,
        status: status ?? sourceStatus,
      );

  /// The manga as the source has it, without the edits.
  MangaRecord sourceManga(MangaRecord manga) => restoreSource(manga);
}
