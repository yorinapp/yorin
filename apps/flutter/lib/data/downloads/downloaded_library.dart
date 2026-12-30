/// What is on disk, for the download manager (port of `DownloadedLibrary.swift`). The folders are the truth: every
/// manga folder is listed, and matched to a database manga (for its cover and chapter names) by the same cleaned names
/// the downloader writes.
library;

import 'dart:io';

import 'package:path/path.dart' as p;

import '../db/records.dart';
import 'download_paths.dart';

/// A downloaded chapter on disk: a folder of images or a `.cbz`.
class DownloadedChapter {
  const DownloadedChapter({
    required this.folderName,
    required this.path,
    required this.size,
    required this.pageCount,
    required this.isArchive,
    this.record,
  });

  /// The chapter folder's name, without `.cbz`.
  final String folderName;
  final String path;
  final int size;
  final int pageCount;
  final bool isArchive;

  /// The database chapter the folder belongs to, when it could be matched.
  final ChapterRecord? record;

  String get id => path;
  String get title => record?.name ?? folderName;

  DownloadedChapter withRecord(ChapterRecord? record) =>
      DownloadedChapter(folderName: folderName, path: path, size: size, pageCount: pageCount, isArchive: isArchive, record: record);
}

/// A manga folder on disk with its finished chapters (`Downloads/<source>/<manga>/<chapter>`).
class DownloadedManga {
  const DownloadedManga({
    required this.sourceFolder,
    required this.mangaFolder,
    required this.path,
    required this.chapters,
    this.manga,
    this.sourceName,
  });

  final String sourceFolder;
  final String mangaFolder;
  final String path;
  final List<DownloadedChapter> chapters;

  /// The database manga the folder belongs to, when it could be matched.
  final MangaRecord? manga;
  final String? sourceName;

  String get id => path;
  String get title => manga?.title ?? mangaFolder;
  int get size => chapters.fold(0, (sum, c) => sum + c.size);

  DownloadedManga copyWith({List<DownloadedChapter>? chapters, MangaRecord? manga, String? sourceName}) => DownloadedManga(
    sourceFolder: sourceFolder,
    mangaFolder: mangaFolder,
    path: path,
    chapters: chapters ?? this.chapters,
    manga: manga ?? this.manga,
    sourceName: sourceName ?? this.sourceName,
  );
}

/// A manga and its source's name, as the candidates of [DownloadedLibrary.match].
typedef MangaCandidate = ({MangaRecord manga, String sourceName});

abstract final class DownloadedLibrary {
  /// Every manga folder with at least one finished chapter, largest first. Unfinished chapters (`_tmp`) and hidden
  /// files are skipped.
  static Future<List<DownloadedManga>> scan(Directory root) async {
    final result = <DownloadedManga>[];
    for (final source in await _visible(root, directories: true)) {
      for (final manga in await _visible(source as Directory, directories: true)) {
        final chapters = <DownloadedChapter>[];
        for (final entry in await _visible(manga as Directory)) {
          final name = p.basename(entry.path);
          if (name.endsWith(DownloadPaths.temporarySuffix)) continue;
          if (entry is Directory) {
            final (size, pages) = await _contents(entry);
            chapters.add(DownloadedChapter(folderName: name, path: entry.path, size: size, pageCount: pages, isArchive: false));
          } else if (entry is File && name.toLowerCase().endsWith('.${DownloadPaths.cbzExtension}')) {
            final size = await entry.length();
            chapters.add(
              DownloadedChapter(
                folderName: DownloadPaths.chapterNameOfEntry(name),
                path: entry.path,
                size: size,
                pageCount: 0,
                isArchive: true,
              ),
            );
          }
        }
        if (chapters.isEmpty) continue;
        chapters.sort((a, b) => naturalCompare(a.folderName, b.folderName));
        result.add(
          DownloadedManga(sourceFolder: p.basename(source.path), mangaFolder: p.basename(manga.path), path: manga.path, chapters: chapters),
        );
      }
    }
    result.sort((a, b) => b.size.compareTo(a.size));
    return result;
  }

  /// Attaches database manga and chapters to scanned folders. [candidates] pairs each manga with its source's name,
  /// library manga first (they win over same-named others); [chapters] maps manga ids to their chapters.
  static List<DownloadedManga> match(
    List<DownloadedManga> folders, {
    required List<MangaCandidate> candidates,
    required Map<int, List<ChapterRecord>> chapters,
  }) {
    final byKey = <String, MangaCandidate>{};
    for (final c in candidates) {
      final key = _key(DownloadPaths.validFilename(c.sourceName), DownloadPaths.validFilename(c.manga.title));
      byKey.putIfAbsent(key, () => c);
    }
    return [
      for (final folder in folders)
        () {
          // A folder with an id after its name (`Title [53]`) belongs to the manga called `Title`.
          final alias = DownloadNameMatcher.stripIdSuffix(folder.mangaFolder);
          final found = byKey[_key(folder.sourceFolder, folder.mangaFolder)] ??
              (alias == null ? null : byKey[_key(folder.sourceFolder, alias)]);
          if (found == null) return folder;
          final records = chapters[found.manga.id ?? -1] ?? const <ChapterRecord>[];
          final byFolder = <String, ChapterRecord>{};
          for (final r in records) {
            byFolder.putIfAbsent(DownloadPaths.chapterDirectoryName(r), () => r);
          }
          final matched = [
            for (final c in folder.chapters)
              c.withRecord(
                byFolder[c.folderName] ??
                    () {
                      final key = DownloadNameMatcher.stripIdSuffix(c.folderName);
                      return key == null ? null : byFolder[key];
                    }(),
              ),
          ];
          // Newest first, as the details page lists chapters.
          matched.sort((a, b) {
            final l = a.record;
            final r = b.record;
            if (l != null && r != null) return l.sourceOrder.compareTo(r.sourceOrder);
            if (l != null) return -1;
            if (r != null) return 1;
            return naturalCompare(b.folderName, a.folderName);
          });
          return folder.copyWith(chapters: matched, manga: found.manga, sourceName: found.sourceName);
        }(),
    ];
  }

  static String _key(String source, String manga) => '$source/$manga';

  static Future<List<FileSystemEntity>> _visible(Directory directory, {bool directories = false}) async {
    if (!await directory.exists()) return const [];
    final result = <FileSystemEntity>[];
    await for (final entry in directory.list(followLinks: false)) {
      if (p.basename(entry.path).startsWith('.')) continue;
      if (directories && entry is! Directory) continue;
      result.add(entry);
    }
    return result;
  }

  /// Total bytes and page images of a chapter folder.
  static Future<(int, int)> _contents(Directory directory) async {
    var size = 0;
    var pages = 0;
    await for (final file in directory.list(followLinks: false)) {
      if (file is! File || p.basename(file.path).startsWith('.')) continue;
      size += await file.length();
      if (DownloadPaths.isImageFile(file.path)) pages++;
    }
    return (size, pages);
  }
}

/// `localizedStandardCompare` as far as it matters here: case-insensitive, digit runs compared as numbers.
int naturalCompare(String a, String b) {
  final left = RegExp(r'\d+|\D+').allMatches(a.toLowerCase()).map((m) => m[0]!).toList();
  final right = RegExp(r'\d+|\D+').allMatches(b.toLowerCase()).map((m) => m[0]!).toList();
  for (var i = 0; i < left.length && i < right.length; i++) {
    final x = left[i];
    final y = right[i];
    final nx = int.tryParse(x);
    final ny = int.tryParse(y);
    final cmp = nx != null && ny != null ? nx.compareTo(ny) : x.compareTo(y);
    if (cmp != 0) return cmp;
  }
  return left.length.compareTo(right.length);
}
