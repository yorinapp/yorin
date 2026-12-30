/// Importing comics from Files into the local source's folder (iOS `LocalImport`): whole series folders keep their
/// name; loose archives, chapter folders and images go into one series the user names. Mirrors how J2K's local
/// source lays series out on disk.
library;

import 'dart:io';

import 'package:archive/archive.dart';

import 'local_source.dart';

enum LocalImportKind {
  /// A .cbz or .zip: one chapter.
  archive,

  /// A folder of images: one chapter.
  chapterFolder,

  /// A folder holding chapters (archives or image folders): a whole series.
  seriesFolder,

  /// A single image; loose images become one chapter together.
  image,
}

class LocalImportItem {
  const LocalImportItem(this.path, this.kind);
  final String path;
  final LocalImportKind kind;

  String get name => LocalImport.nameOf(path);

  @override
  bool operator ==(Object other) => other is LocalImportItem && other.path == path && other.kind == kind;

  @override
  int get hashCode => Object.hash(path, kind);
}

class LocalImportPlan {
  /// Series folders, each imported under its own name.
  final seriesFolders = <LocalImportItem>[];

  /// Chapters and images grouped into the one series the user names.
  final loose = <LocalImportItem>[];

  /// What cannot be imported (other file types, empty folders).
  final unsupported = <String>[];

  /// The name offered for the loose items' series.
  var suggestedName = '';

  bool get needsName => loose.isNotEmpty;
  bool get isEmpty => seriesFolders.isEmpty && loose.isEmpty;

  /// Copy steps, for progress: one per item.
  int get stepCount => seriesFolders.length + loose.length;
}

typedef LocalImportFailure = ({String name, String message});

class LocalImportOutcome {
  /// Series folders written to, by folder name, in import order.
  final series = <String>[];
  var imported = 0;
  final failures = <LocalImportFailure>[];
}

abstract final class LocalImport {
  static String nameOf(String path) {
    final parts = path.split('/').where((p) => p.isNotEmpty);
    return parts.isEmpty ? path : parts.last;
  }

  static String _ext(String path) => LocalMangaSource.extensionOf(nameOf(path));

  static bool _isFolder(String path) => FileSystemEntity.isDirectorySync(path);

  static List<String> _children(String folder) => [
    for (final e in LocalMangaSource.visible(Directory(folder))) e.path.endsWith('/') ? e.path.substring(0, e.path.length - 1) : e.path,
  ];

  /// A chapter inside a series folder: an archive or a folder.
  static bool _isChapter(String path) => _isFolder(path) || LocalMangaSource.archiveExtensions.contains(_ext(path));

  /// What a picked path is, or null when it can't be imported.
  static LocalImportKind? classify(String path) {
    final type = FileSystemEntity.typeSync(path);
    if (type == FileSystemEntityType.notFound) return null;
    if (type != FileSystemEntityType.directory) {
      if (LocalMangaSource.archiveExtensions.contains(_ext(path))) return LocalImportKind.archive;
      return LocalMangaSource.imageExtensions.contains(_ext(path)) ? LocalImportKind.image : null;
    }
    final children = _children(path);
    if (children.any(_isChapter)) return LocalImportKind.seriesFolder;
    return children.any((c) => LocalMangaSource.imageExtensions.contains(_ext(c))) ? LocalImportKind.chapterFolder : null;
  }

  /// Sorts the picked paths into series folders, loose chapters and what is skipped.
  static LocalImportPlan plan(List<String> paths) {
    final plan = LocalImportPlan();
    for (final path in paths) {
      switch (classify(path)) {
        case LocalImportKind.seriesFolder:
          plan.seriesFolders.add(LocalImportItem(path, LocalImportKind.seriesFolder));
        case final kind?:
          plan.loose.add(LocalImportItem(path, kind));
        case null:
          plan.unsupported.add(path);
      }
    }
    plan.loose.sort((a, b) => LocalMangaSource.naturalCompare(a.name, b.name));
    plan.suggestedName = suggestedName([for (final item in plan.loose) item.path]);
    return plan;
  }

  /// A series name from file names: chapter and volume numbers, scanlator tags and the extension dropped; for
  /// several files, what their names share. Loose images are named after their folder.
  static String suggestedName(List<String> paths) {
    if (paths.isEmpty) return '';
    if (paths.every((p) => LocalMangaSource.imageExtensions.contains(_ext(p)))) {
      final parts = paths.first.split('/').where((p) => p.isNotEmpty).toList();
      return cleanTitle(parts.length >= 2 ? parts[parts.length - 2] : '');
    }
    final names = [for (final p in paths) cleanTitle(LocalMangaSource.withoutExtension(nameOf(p)))];
    if (names.toSet().length == 1) return names.first;
    var shared = names.first;
    for (final name in names.skip(1)) {
      var i = 0;
      while (i < shared.length && i < name.length && shared[i] == name[i]) {
        i++;
      }
      shared = shared.substring(0, i);
    }
    final trimmed = _trimSeparators(shared.replaceAll(RegExp(r'\d+$'), ''));
    return trimmed.length >= 2 ? trimmed : names.first;
  }

  /// "[Group] Berserk v01 c003 (2019)" → "Berserk".
  static String cleanTitle(String raw) {
    var name = raw.replaceAll('_', ' ');
    for (final pattern in [r'\[[^\]]*\]', r'\([^)]*\)', r'\{[^}]*\}']) {
      name = name.replaceAll(RegExp(pattern), ' ');
    }
    // Trailing "Vol. 1", "v01", "Chapter 12", "ch.3", "c001" or "#5", repeatedly; a bare trailing number only when
    // there was no such marker ("Mob Psycho 100 v01" keeps 100).
    final marker = RegExp(
      r'[\s\-–.,]*(?:\b(?:vol(?:ume)?|v|ch(?:apter)?|c|ep(?:isode)?)\.?\s*|#\s*)\d+(?:\.\d+)?[a-z]?\s*$',
      caseSensitive: false,
    );
    final bare = RegExp(r'[\s\-–.,]*\s\d+(?:\.\d+)?\s*$');
    var stripped = false;
    for (String? shorter; (shorter = _strip(marker, name)) != null;) {
      name = shorter!;
      stripped = true;
    }
    if (!stripped) {
      final shorter = _strip(bare, name);
      if (shorter != null) name = shorter;
    }
    final collapsed = name.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).join(' ');
    final result = _trimSeparators(collapsed);
    return result.isEmpty ? _trimSeparators(raw) : result;
  }

  /// A name that is safe as one folder or file name: no slashes or colons, no leading dot.
  static String sanitize(String name) {
    final cleaned = name.split(RegExp('[/\\\\:\u0000]')).join(' ').trim();
    final noDots = cleaned.replaceFirst(RegExp(r'^\.+'), '').trim();
    if (noDots.isEmpty) return 'Imported';
    return noDots.length > 200 ? noDots.substring(0, 200) : noDots;
  }

  /// [name] inside [folder], or "name (2).ext", "name (3).ext"… when it is taken.
  static String uniquePath(String name, String folder) {
    final candidate = '$folder/$name';
    if (FileSystemEntity.typeSync(candidate) == FileSystemEntityType.notFound) return candidate;
    final ext = LocalMangaSource.extensionOf(name);
    final base = ext.isEmpty ? name : name.substring(0, name.length - ext.length - 1);
    for (var number = 2;; number++) {
      final next = ext.isEmpty ? '$folder/$base ($number)' : '$folder/$base ($number).$ext';
      if (FileSystemEntity.typeSync(next) == FileSystemEntityType.notFound) return next;
    }
  }

  /// Copies everything in [plan] under [root]. Series folders that already exist get the new chapters added beside
  /// the old ones; nothing is overwritten. [progress] gets (done, total).
  static Future<LocalImportOutcome> perform(
    LocalImportPlan plan, {
    required String seriesName,
    required String root,
    void Function(int done, int total)? progress,
  }) async {
    final outcome = LocalImportOutcome();
    var done = 0;
    final total = plan.stepCount;
    progress?.call(0, total);
    Future<void> step(LocalImportItem item, String folder, Future<void> Function() body) async {
      try {
        await body();
        outcome.imported++;
        final name = nameOf(folder);
        if (!outcome.series.contains(name)) outcome.series.add(name);
      } on Object catch (error) {
        outcome.failures.add((name: item.name, message: '$error'));
      }
      done++;
      progress?.call(done, total);
    }

    Directory(root).createSync(recursive: true);
    final touched = <String>[];
    for (final item in plan.seriesFolders) {
      final folder = '$root/${sanitize(item.name)}';
      await step(item, folder, () => _mergeSeries(item.path, folder));
      touched.add(folder);
    }
    if (plan.loose.isNotEmpty) {
      final folder = '$root/${sanitize(seriesName)}';
      Directory(folder).createSync(recursive: true);
      final images = [for (final i in plan.loose) if (i.kind == LocalImportKind.image) i];
      String? imageChapter;
      for (final item in plan.loose) {
        await step(item, folder, () async {
          if (item.kind == LocalImportKind.image) {
            final target = imageChapter ??= uniquePath(nextChapterName(folder), folder);
            Directory(target).createSync(recursive: true);
            final number = images.indexOf(item) + 1;
            await File(item.path).copy('$target/${number.toString().padLeft(3, '0')}.${_ext(item.path)}');
          } else {
            await _copy(item.path, uniquePath(item.name, folder));
          }
        });
      }
      touched.add(folder);
    }
    for (final folder in touched) {
      await addCoverIfMissing(folder);
    }
    return outcome;
  }

  static Future<void> _copy(String from, String to) async {
    if (!_isFolder(from)) {
      await File(from).copy(to);
      return;
    }
    Directory(to).createSync(recursive: true);
    for (final child in LocalMangaSource.visible(Directory(from))) {
      await _copy(child.path, '$to/${nameOf(child.path)}');
    }
  }

  /// A whole series folder: copied as is when new, else its chapters are added to the one already there (a cover or
  /// details.json already there is kept).
  static Future<void> _mergeSeries(String source, String folder) async {
    if (!_isFolder(folder)) return _copy(source, folder);
    for (final child in _children(source)) {
      final target = '$folder/${nameOf(child)}';
      if (_isChapter(child)) {
        await _copy(child, uniquePath(nameOf(child), folder));
      } else if (FileSystemEntity.typeSync(target) == FileSystemEntityType.notFound) {
        await _copy(child, target);
      }
    }
  }

  /// "Chapter N" for loose images, after the chapters the series already has.
  static String nextChapterName(String folder) => 'Chapter ${_children(folder).where(_isChapter).length + 1}';

  /// J2K uses the first page as the cover when there is no cover file; this writes it as `cover.<ext>` so the
  /// library and details show it.
  static Future<void> addCoverIfMissing(String folder) async {
    final children = _children(folder);
    final hasCover = children.any((c) {
      final name = nameOf(c);
      return LocalMangaSource.withoutExtension(name).toLowerCase() == 'cover' &&
          LocalMangaSource.imageExtensions.contains(_ext(c));
    });
    if (hasCover) return;
    final chapters = children.where(_isChapter).toList()..sort((a, b) => LocalMangaSource.naturalCompare(nameOf(a), nameOf(b)));
    if (chapters.isEmpty) return;
    final first = chapters.first;
    try {
      if (_isFolder(first)) {
        final images = _children(first).where((c) => LocalMangaSource.imageExtensions.contains(_ext(c))).toList()
          ..sort((a, b) => LocalMangaSource.naturalCompare(nameOf(a), nameOf(b)));
        if (images.isEmpty) return;
        await File(images.first).copy('$folder/cover.${_ext(images.first)}');
        return;
      }
      final archive = ZipDecoder().decodeBytes(await File(first).readAsBytes());
      final names = [
        for (final f in archive.files)
          if (f.isFile && LocalMangaSource.imageExtensions.contains(LocalMangaSource.extensionOf(f.name)) && !f.name.startsWith('__MACOSX'))
            f.name,
      ]..sort(LocalMangaSource.naturalCompare);
      if (names.isEmpty) return;
      final bytes = archive.findFile(names.first)?.readBytes();
      if (bytes == null) return;
      await File('$folder/cover.${LocalMangaSource.extensionOf(names.first)}').writeAsBytes(bytes);
    } on Object {
      // No cover: the placeholder shows.
    }
  }

  /// [text] without the trailing match of [pattern], unless nothing would be left.
  static String? _strip(RegExp pattern, String text) {
    final match = pattern.firstMatch(text);
    if (match == null || match.start == match.end) return null;
    final shorter = text.substring(0, match.start);
    return _trimSeparators(shorter).isEmpty ? null : shorter;
  }

  static String _trimSeparators(String text) =>
      text.replaceAll(RegExp(r'^[\s\-–_.,:;~]+'), '').replaceAll(RegExp(r'[\s\-–_.,:;~]+$'), '');
}
