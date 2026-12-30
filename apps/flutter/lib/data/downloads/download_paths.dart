/// Where chapter downloads live (port of `App/Downloads/DownloadManager.swift`'s `DownloadPaths`):
/// `Downloads/<Source (LANG)>/<manga>/<chapter>/`, names cleaned as J2K's `DiskUtil.buildValidFilename`. The same
/// folder layout as the iOS app, so a downloads folder moves between the apps. A chapter is a folder of page
/// images, or a `<chapter>.cbz` when the CBZ option is on.
library;

import 'dart:io';

import 'package:path/path.dart' as p;

import '../db/records.dart';

/// Matches the names Yorin looks for against the names found on disk, for folders and chapter files that another app
/// (or a newer Mihon) saved with a numeric id in brackets after the name: `Title [53]`, `Chapter 39 [169933].cbz`
/// (Android `DownloadNameMatcher`).
///
/// The exact name always wins; only when it isn't there is the name with that one trailing ` [digits]` removed
/// compared, ignoring case. Nothing is ever renamed: the files keep the name they have.
abstract final class DownloadNameMatcher {
  static final _idSuffix = RegExp(r'[ _]*\[\d+\](?=(\.[A-Za-z0-9]{1,5})?$)');

  /// [name] without its trailing ` [id]` (before any extension), or null when it has none.
  static String? stripIdSuffix(String name) {
    final match = _idSuffix.firstMatch(name);
    if (match == null) return null;
    final stripped = name.replaceRange(match.start, match.end, '');
    return stripped.trim().isEmpty || stripped.startsWith('.') ? null : stripped;
  }

  /// The key a disk [name] is matched by when its exact name isn't wanted: stripped, lower case.
  static String? aliasKey(String name) => stripIdSuffix(name)?.toLowerCase();

  /// Maps the alias key of every name that has an id suffix to that name. The first one in sort order wins.
  static Map<String, String> aliases(Iterable<String> names) {
    final result = <String, String>{};
    for (final name in names.toList()..sort()) {
      final key = aliasKey(name);
      if (key != null) result.putIfAbsent(key, () => name);
    }
    return result;
  }

  /// The name in [available] for the first of [wanted] that exists, trying every exact name before any alias, or null.
  static String? resolve(List<String> wanted, Iterable<String> available) {
    final set = available is Set<String> ? available : available.toSet();
    for (final name in wanted) {
      if (set.contains(name)) return name;
    }
    final byKey = aliases(set);
    for (final name in wanted) {
      final found = byKey[name.toLowerCase()];
      if (found != null) return found;
    }
    return null;
  }
}

abstract final class DownloadPaths {
  static const imageExtensions = {'jpg', 'jpeg', 'png', 'webp', 'gif', 'avif', 'heic'};

  /// Unfinished chapters end in this; they never count as downloaded.
  static const temporarySuffix = '_tmp';
  static const cbzExtension = 'cbz';

  /// `Downloads` inside [applicationSupport].
  static Directory rootIn(Directory applicationSupport) => Directory(p.join(applicationSupport.path, 'Downloads'));

  /// J2K's `buildValidFilename`: trims dots and spaces, replaces `"*/:<>?\|` and control characters with `_`,
  /// at most 240 characters; "(invalid)" for nothing left.
  static String validFilename(String name) {
    final trimmed = name.replaceAll(RegExp(r'^[. ]+|[. ]+$'), '');
    if (trimmed.isEmpty) return '(invalid)';
    final cleaned = String.fromCharCodes(
      trimmed.runes.map((r) => '"*/:<>?\\|'.contains(String.fromCharCode(r)) || r < 0x20 || (r >= 0x7f && r < 0xa0) ? 0x5f : r),
    );
    final runes = cleaned.runes.toList();
    return runes.length <= 240 ? cleaned : String.fromCharCodes(runes.take(240));
  }

  /// `<scanlator>_<name>` when the chapter has a scanlator, else the name.
  static String chapterDirectoryName(ChapterRecord chapter) {
    final scanlator = chapter.scanlator;
    if (scanlator != null && scanlator.trim().isNotEmpty) return validFilename('${scanlator}_${chapter.name}');
    return validFilename(chapter.name);
  }

  static Directory mangaDirectory(Directory root, {required String sourceName, required MangaRecord manga}) =>
      Directory(p.join(root.path, validFilename(sourceName), validFilename(manga.title)));

  /// The manga's folder as it is on disk: the exact name, else a folder with a trailing ` [id]` after it (another app's
  /// naming), else the exact name again (where a new one is made). Nothing is renamed.
  static Future<Directory> resolvedMangaDirectory(Directory root, {required String sourceName, required MangaRecord manga}) async {
    final exact = mangaDirectory(root, sourceName: sourceName, manga: manga);
    if (await exact.exists()) return exact;
    final sourceDir = exact.parent;
    if (!await sourceDir.exists()) return exact;
    final names = <String>[
      await for (final entry in sourceDir.list(followLinks: false))
        if (entry is Directory) p.basename(entry.path),
    ];
    final found = DownloadNameMatcher.resolve([p.basename(exact.path)], names);
    return found == null ? exact : Directory(p.join(sourceDir.path, found));
  }

  /// A chapter's entry (folder or `.cbz`) in [mangaDirectory] that is named [wanted] exactly, else with a ` [id]`
  /// after the name; null when there is none. Unfinished (`_tmp`) entries never count.
  static Future<FileSystemEntity?> findChapterEntry(Directory mangaDirectory, String wanted) async {
    if (!await mangaDirectory.exists()) return null;
    final entries = <String, FileSystemEntity>{};
    await for (final entry in mangaDirectory.list(followLinks: false)) {
      final name = p.basename(entry.path);
      if (name.endsWith(temporarySuffix) || name.startsWith('.')) continue;
      entries.putIfAbsent(chapterNameOfEntry(name), () => entry);
    }
    final name = DownloadNameMatcher.resolve([wanted], entries.keys);
    return name == null ? null : entries[name];
  }

  static Directory chapterDirectory(
    Directory root, {
    required String sourceName,
    required MangaRecord manga,
    required ChapterRecord chapter,
    Directory? within,
  }) => Directory(p.join((within ?? mangaDirectory(root, sourceName: sourceName, manga: manga)).path, chapterDirectoryName(chapter)));

  /// The `.cbz` next to where the chapter folder would be.
  static File chapterArchive(
    Directory root, {
    required String sourceName,
    required MangaRecord manga,
    required ChapterRecord chapter,
    Directory? within,
  }) => File(
    p.join((within ?? mangaDirectory(root, sourceName: sourceName, manga: manga)).path, '${chapterDirectoryName(chapter)}.$cbzExtension'),
  );

  /// The folder of a chapter while it downloads.
  static Directory temporaryOf(Directory target) => Directory('${target.path}$temporarySuffix');

  static bool isImageFile(String path) => imageExtensions.contains(p.extension(path).replaceFirst('.', '').toLowerCase());

  /// The name a chapter has in a manga folder listing: the folder name, or the archive without `.cbz`.
  static String chapterNameOfEntry(String entryName) =>
      entryName.toLowerCase().endsWith('.$cbzExtension') ? entryName.substring(0, entryName.length - 4) : entryName;

  /// A file extension from an image's first bytes (png, gif, webp, else jpg).
  static String imageExtension(List<int> data) {
    bool starts(List<int> prefix, [int at = 0]) {
      if (data.length < at + prefix.length) return false;
      for (var i = 0; i < prefix.length; i++) {
        if (data[at + i] != prefix[i]) return false;
      }
      return true;
    }

    if (starts(const [0x89, 0x50, 0x4E, 0x47])) return 'png';
    if (starts(const [0x47, 0x49, 0x46])) return 'gif';
    if (starts(const [0x52, 0x49, 0x46, 0x46]) && starts(const [0x57, 0x45, 0x42, 0x50], 8)) return 'webp';
    return 'jpg';
  }

  /// `001.jpg` for the page at [index] (0-based), as the iOS downloader names files (`DownloadManager.pageFileName`):
  /// the place in the chapter, zero-padded to at least three digits, more when the chapter has [count] pages past 999,
  /// so sorting the names keeps the order.
  static String pageFileName(int index, String extension, {int count = 0}) {
    final digits = count.toString().length < 3 ? 3 : count.toString().length;
    return '${(index + 1).toString().padLeft(digits, '0')}.$extension';
  }

  /// A manga folder holds a finished chapter: any entry that is not `_tmp` or hidden.
  static Future<bool> hasChapters(Directory mangaDirectory) async {
    if (!await mangaDirectory.exists()) return false;
    await for (final entry in mangaDirectory.list(followLinks: false)) {
      final name = p.basename(entry.path);
      if (!name.endsWith(temporarySuffix) && !name.startsWith('.')) return true;
    }
    return false;
  }

  /// Page images of a downloaded chapter folder in order, or null when it is not fully downloaded.
  static Future<List<File>?> pages(Directory directory) async {
    if (!await directory.exists()) return null;
    final files = <File>[];
    await for (final entry in directory.list(followLinks: false)) {
      if (entry is! File) continue;
      final name = p.basename(entry.path);
      if (name.endsWith('.tmp')) return null;
      if (isImageFile(name)) files.add(entry);
    }
    if (files.isEmpty) return null;
    files.sort((a, b) => p.basename(a.path).compareTo(p.basename(b.path)));
    return files;
  }
}
