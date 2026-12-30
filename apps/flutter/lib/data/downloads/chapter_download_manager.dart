/// The chapter download queue (port of `App/Downloads/DownloadManager.swift`, with per-source concurrency, pause and
/// resume and the CBZ option). Chapters of one source download one at a time (a source's server is not hit by several
/// chapters at once), chapters of different sources in parallel; pages of a chapter a few at a time, into a
/// temporary folder that is renamed when complete, so a half-finished chapter never looks downloaded.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:path/path.dart' as p;

import '../../domain/manga.dart';
import '../../sources/manga_source.dart';
import '../db/records.dart';
import 'download_paths.dart';
import 'download_settings.dart';
import 'downloaded_library.dart' show naturalCompare;
import '../../l10n/l10n.dart';

/// Fetches one image: its URL and the source's headers.
typedef PageFetcher = Future<Uint8List> Function(String url, Map<String, String> headers);

enum ChapterDownloadPhase { queued, downloading, paused, failed }

/// One chapter in the queue.
class ChapterDownloadItem {
  ChapterDownloadItem({
    required this.manga,
    required this.chapter,
    required this.sourceName,
    this.phase = ChapterDownloadPhase.queued,
    this.done = 0,
    this.total = 0,
    this.error,
  });

  final MangaRecord manga;
  final ChapterRecord chapter;
  final String sourceName;
  ChapterDownloadPhase phase;
  int done;
  int total;
  String? error;

  int get id => chapter.id ?? 0;
  int get sourceId => manga.source;
  double get progress => total <= 0 ? 0 : (done / total).clamp(0, 1).toDouble();

  ChapterDownloadItem copy() =>
      ChapterDownloadItem(manga: manga, chapter: chapter, sourceName: sourceName, phase: phase, done: done, total: total, error: error);
}

/// The queue and what is known to be on disk, as the UI reads it.
class ChapterDownloadSnapshot {
  const ChapterDownloadSnapshot({this.queue = const [], this.downloaded = const {}, this.pausedAll = false, this.version = 0});

  final List<ChapterDownloadItem> queue;

  /// Chapter ids known to be on disk, refreshed as downloads finish, are deleted or a manga folder is scanned.
  final Set<int> downloaded;
  final bool pausedAll;

  /// Counts every change, so equal-looking snapshots still notify.
  final int version;

  bool get running => queue.any((i) => i.phase == ChapterDownloadPhase.downloading);
  bool get isEmpty => queue.isEmpty;

  ChapterDownloadItem? itemFor(int chapterId) {
    for (final item in queue) {
      if (item.id == chapterId) return item;
    }
    return null;
  }
}

class ChapterDownloadManager {
  ChapterDownloadManager({
    required this.rootFactory,
    required this.sources,
    required this.fetch,
    DownloadSettings Function()? settings,
    this.onQueueFinished,
    this.readQueue,
    this.writeQueue,
    this.lookup,
  }) : _settings = settings ?? (() => const DownloadSettings(null));

  final Future<Directory> Function() rootFactory;
  final MangaSource? Function(int sourceId) sources;
  final PageFetcher fetch;
  final DownloadSettings Function() _settings;

  /// Called once when the queue drains after finishing at least one chapter (iOS plays a success tap).
  final void Function()? onQueueFinished;

  /// Where the queue is kept between runs: the stored text (null when none) and a way to replace it. Neither set
  /// means the queue lives in memory only.
  final String? Function()? readQueue;
  final void Function(String)? writeQueue;

  /// The manga and chapter records of a stored entry (manga id, chapter id), or null when either is gone.
  final (MangaRecord, ChapterRecord)? Function(int mangaId, int chapterId)? lookup;

  String? _storedQueue;

  final _items = <ChapterDownloadItem>[];
  final _downloaded = <int>{};
  final _controller = StreamController<ChapterDownloadSnapshot>.broadcast();
  final _running = <int>{};
  final _cancelled = <int>{};
  final _paused = <int>{};
  var _pausedAll = false;
  var _version = 0;
  var _finishedSinceIdle = 0;
  Directory? _rootDirectory;

  ChapterDownloadSnapshot get snapshot => ChapterDownloadSnapshot(
    queue: [for (final i in _items) i.copy()],
    downloaded: Set.unmodifiable(_downloaded),
    pausedAll: _pausedAll,
    version: _version,
  );

  Stream<ChapterDownloadSnapshot> get changes => _controller.stream;

  Future<Directory> get root async => _rootDirectory ??= await rootFactory();

  void _changed() {
    _version++;
    _storeQueue();
    if (!_controller.isClosed) _controller.add(snapshot);
  }

  // MARK: Kept queue

  /// Writes the queue when its entries or their pause state changed (progress alone writes nothing). Like the
  /// native app's download store, a failed or running chapter is kept and comes back queued; a paused one stays
  /// paused.
  void _storeQueue() {
    final write = writeQueue;
    if (write == null) return;
    final text = jsonEncode({
      'pausedAll': _pausedAll,
      'items': [
        for (final i in _items)
          {
            'mangaId': i.manga.id,
            'chapterId': i.id,
            'sourceName': i.sourceName,
            'paused': i.phase == ChapterDownloadPhase.paused,
          },
      ],
    });
    if (text == _storedQueue) return;
    _storedQueue = text;
    write(text);
  }

  /// Puts the kept queue back, in its order, skipping entries whose manga or chapter is gone, then starts it. Call
  /// once after creating the manager.
  void restore() {
    final read = readQueue;
    final find = lookup;
    final text = read?.call();
    if (text == null || find == null) return;
    _storedQueue = text;
    try {
      final decoded = jsonDecode(text);
      if (decoded is! Map) return;
      final queued = {for (final i in _items) i.id};
      if (decoded['pausedAll'] == true) _pausedAll = true;
      for (final entry in decoded['items'] is List ? decoded['items'] as List : const []) {
        if (entry is! Map || entry['mangaId'] is! int || entry['chapterId'] is! int) continue;
        final chapterId = entry['chapterId'] as int;
        if (queued.contains(chapterId) || _downloaded.contains(chapterId)) continue;
        final records = find(entry['mangaId'] as int, chapterId);
        if (records == null) continue;
        queued.add(chapterId);
        _items.add(
          ChapterDownloadItem(
            manga: records.$1,
            chapter: records.$2,
            sourceName: entry['sourceName'] is String ? entry['sourceName'] as String : '',
            phase: entry['paused'] == true ? ChapterDownloadPhase.paused : ChapterDownloadPhase.queued,
          ),
        );
      }
    } on FormatException {
      return;
    }
    _changed();
    _pump();
  }

  // MARK: What is on disk

  /// Reads which of a manga's chapters are on disk, in one pass over its folder.
  Future<void> scan(List<ChapterRecord> chapters, MangaRecord manga, String sourceName) async {
    if (chapters.isEmpty) return;
    final directory = await DownloadPaths.resolvedMangaDirectory(await root, sourceName: sourceName, manga: manga);
    final present = <String>{};
    // Chapters another app saved with an id after the name (`Chapter 39 [169933].cbz`) count under the name without it.
    final presentAliases = <String>{};
    if (await directory.exists()) {
      await for (final entry in directory.list(followLinks: false)) {
        final name = p.basename(entry.path);
        if (name.endsWith(DownloadPaths.temporarySuffix)) continue;
        final chapterName = DownloadPaths.chapterNameOfEntry(name);
        present.add(chapterName);
        final alias = DownloadNameMatcher.aliasKey(chapterName);
        if (alias != null) presentAliases.add(alias);
      }
    }
    var changed = false;
    for (final chapter in chapters) {
      final id = chapter.id;
      if (id == null) continue;
      final wanted = DownloadPaths.chapterDirectoryName(chapter);
      if (present.contains(wanted) || presentAliases.contains(wanted.toLowerCase())) {
        changed |= _downloaded.add(id);
      } else {
        changed |= _downloaded.remove(id);
      }
    }
    if (changed) _changed();
  }

  /// Whether a chapter is downloaded: the known set first, then the disk.
  Future<bool> isDownloaded(ChapterRecord chapter, MangaRecord manga, String sourceName) async {
    final id = chapter.id;
    if (id != null && _downloaded.contains(id)) return true;
    final found = await _chapterLocation(chapter, manga, sourceName) != null;
    if (found && id != null && _downloaded.add(id)) _changed();
    return found;
  }

  /// The chapter's folder or `.cbz`, when it is fully downloaded.
  Future<FileSystemEntity?> _chapterLocation(ChapterRecord chapter, MangaRecord manga, String sourceName) async {
    final rootDirectory = await root;
    final within = await DownloadPaths.resolvedMangaDirectory(rootDirectory, sourceName: sourceName, manga: manga);
    final archive = DownloadPaths.chapterArchive(rootDirectory, sourceName: sourceName, manga: manga, chapter: chapter, within: within);
    if (await archive.exists()) return archive;
    final directory = DownloadPaths.chapterDirectory(rootDirectory, sourceName: sourceName, manga: manga, chapter: chapter, within: within);
    if (await DownloadPaths.pages(directory) != null) return directory;
    // Saved with an id after the name: found by the name without it, never renamed.
    final loose = await DownloadPaths.findChapterEntry(within, DownloadPaths.chapterDirectoryName(chapter));
    return switch (loose) {
      File() => loose,
      final Directory dir when await DownloadPaths.pages(dir) != null => dir,
      _ => null,
    };
  }

  /// How many pages a chapter downloaded as a folder has (iOS `DownloadManager.localPages`, which reads folders, not
  /// `.cbz` files), or null.
  Future<int?> folderPageCount(ChapterRecord chapter, MangaRecord manga, String sourceName) async {
    final location = await _chapterLocation(chapter, manga, sourceName);
    return location is Directory ? (await DownloadPaths.pages(location))?.length : null;
  }

  /// The pages of a downloaded chapter as `file:` pages the reader loads, or null when it is not downloaded. A
  /// `.cbz` is unpacked into [cacheDirectory] first (kept until the system clears it).
  Future<List<ReaderPage>?> localPages(
    ChapterRecord chapter,
    MangaRecord manga,
    String sourceName, {
    required Directory cacheDirectory,
  }) async {
    final location = await _chapterLocation(chapter, manga, sourceName);
    if (location == null) return null;
    final List<File> files;
    if (location is File) {
      files = await extractArchive(location, cacheDirectory);
    } else {
      files = await DownloadPaths.pages(location as Directory) ?? const [];
    }
    if (files.isEmpty) return null;
    return [for (var i = 0; i < files.length; i++) ReaderPage(index: i, url: files[i].path, imageUrl: files[i].uri.toString())];
  }

  /// Unpacks a `.cbz` into `cacheDirectory/<name>` (reused when already there) and returns its images in order.
  static Future<List<File>> extractArchive(File archive, Directory cacheDirectory) async {
    final stamp = '${p.basenameWithoutExtension(archive.path)}_${(await archive.stat()).modified.millisecondsSinceEpoch}';
    final target = Directory(p.join(cacheDirectory.path, 'cbz_${stamp.hashCode.toRadixString(16)}'));
    final existing = await DownloadPaths.pages(target);
    if (existing != null) return existing;
    await target.create(recursive: true);
    final decoded = ZipDecoder().decodeBytes(await archive.readAsBytes());
    final names = <String>[
      for (final f in decoded.files)
        if (f.isFile && DownloadPaths.isImageFile(f.name)) f.name,
    ]..sort(naturalCompare);
    final files = <File>[];
    for (var i = 0; i < names.length; i++) {
      final entry = decoded.files.firstWhere((f) => f.name == names[i]);
      final out = File(p.join(target.path, DownloadPaths.pageFileName(i, p.extension(names[i]).replaceFirst('.', '').toLowerCase(), count: names.length)));
      await out.writeAsBytes(entry.content as List<int>, flush: true);
      files.add(out);
    }
    return files;
  }

  // MARK: Queue

  /// Adds chapters, oldest first (J2K downloads in reading order), skipping queued and downloaded ones.
  void enqueue(List<ChapterRecord> chapters, MangaRecord manga, String sourceName) {
    final queued = {for (final i in _items) i.id};
    final ordered = [...chapters]..sort((a, b) => b.sourceOrder.compareTo(a.sourceOrder));
    var added = false;
    for (final chapter in ordered) {
      final id = chapter.id;
      if (id == null || queued.contains(id) || _downloaded.contains(id)) continue;
      queued.add(id);
      _items.add(ChapterDownloadItem(manga: manga, chapter: chapter, sourceName: sourceName));
      added = true;
    }
    if (added) _changed();
    _pump();
  }

  void cancel(int chapterId) {
    final before = _items.length;
    _items.removeWhere((i) => i.id == chapterId);
    _paused.remove(chapterId);
    if (_running.contains(chapterId)) _cancelled.add(chapterId);
    if (_items.length != before) _changed();
    _pump();
  }

  void clearQueue() {
    _cancelled.addAll(_running);
    _items.clear();
    _paused.clear();
    _changed();
  }

  /// Failed or paused: starts the chapter over.
  void retry(int chapterId) {
    final item = _item(chapterId);
    if (item == null || _running.contains(chapterId)) return;
    item
      ..phase = ChapterDownloadPhase.queued
      ..error = null
      ..done = 0;
    _paused.remove(chapterId);
    _changed();
    _pump();
  }

  void pause(int chapterId) {
    final item = _item(chapterId);
    if (item == null) return;
    if (item.phase == ChapterDownloadPhase.downloading) {
      _paused.add(chapterId);
    } else if (item.phase == ChapterDownloadPhase.queued) {
      item.phase = ChapterDownloadPhase.paused;
      _changed();
    }
  }

  void resume(int chapterId) {
    final item = _item(chapterId);
    if (item == null) return;
    _paused.remove(chapterId);
    if (_pausedAll) {
      _pausedAll = false;
      for (final i in _items.where((i) => i.phase == ChapterDownloadPhase.paused && i.id != chapterId)) {
        i.phase = ChapterDownloadPhase.queued;
      }
    }
    if (item.phase == ChapterDownloadPhase.paused) item.phase = ChapterDownloadPhase.queued;
    _changed();
    _pump();
  }

  void pauseAll() {
    _pausedAll = true;
    for (final item in _items) {
      if (item.phase == ChapterDownloadPhase.queued) {
        item.phase = ChapterDownloadPhase.paused;
      } else if (item.phase == ChapterDownloadPhase.downloading) {
        _paused.add(item.id);
      }
    }
    _changed();
  }

  void resumeAll() {
    _pausedAll = false;
    _paused.clear();
    for (final item in _items) {
      if (item.phase == ChapterDownloadPhase.paused) item.phase = ChapterDownloadPhase.queued;
    }
    _changed();
    _pump();
  }

  ChapterDownloadItem? _item(int id) {
    for (final i in _items) {
      if (i.id == id) return i;
    }
    return null;
  }

  /// Deletes downloaded chapters (folders and archives).
  Future<void> delete(List<ChapterRecord> chapters, MangaRecord manga, String sourceName) async {
    final rootDirectory = await root;
    final within = await DownloadPaths.resolvedMangaDirectory(rootDirectory, sourceName: sourceName, manga: manga);
    for (final chapter in chapters) {
      final directory = DownloadPaths.chapterDirectory(rootDirectory, sourceName: sourceName, manga: manga, chapter: chapter, within: within);
      final archive = DownloadPaths.chapterArchive(rootDirectory, sourceName: sourceName, manga: manga, chapter: chapter, within: within);
      // Another app's entry with an id after the name is the chapter only when the exact name isn't there.
      final exact = await directory.exists() || await archive.exists();
      final loose = exact ? null : await DownloadPaths.findChapterEntry(within, DownloadPaths.chapterDirectoryName(chapter));
      await _deleteQuietly(directory);
      await _deleteQuietly(archive);
      if (loose != null) await _deleteQuietly(loose);
      final id = chapter.id;
      if (id != null) _downloaded.remove(id);
    }
    _changed();
  }

  /// Tells the manager chapters were deleted from disk elsewhere (the download manager screen).
  void forget(Iterable<int> chapterIds) {
    var changed = false;
    for (final id in chapterIds) {
      changed |= _downloaded.remove(id);
    }
    if (changed) _changed();
  }

  /// Marks chapters as on disk (after a scan of the whole downloads folder).
  void remember(Iterable<int> chapterIds) {
    var changed = false;
    for (final id in chapterIds) {
      changed |= _downloaded.add(id);
    }
    if (changed) _changed();
  }

  // MARK: Running

  /// The sources loaded or changed: queued chapters whose source was missing can start now.
  void sourcesChanged() => _pump();

  void _pump() {
    if (_pausedAll) return;
    final limit = _settings().parallelSources;
    final busySources = {
      for (final i in _items)
        if (_running.contains(i.id)) i.sourceId,
    };
    for (final item in _items.toList()) {
      if (_running.length >= limit) break;
      if (item.phase != ChapterDownloadPhase.queued || _running.contains(item.id) || busySources.contains(item.sourceId)) continue;
      // A source that hasn't loaded yet (an extension still starting, a server not connected, one being updated)
      // keeps its chapters queued; [sourcesChanged] starts them once it is there (Android 0.23.3).
      if (sources(item.sourceId) == null) continue;
      busySources.add(item.sourceId);
      _running.add(item.id);
      item.phase = ChapterDownloadPhase.downloading;
      item.done = 0;
      _changed();
      unawaited(_run(item));
    }
  }

  Future<void> _run(ChapterDownloadItem item) async {
    final id = item.id;
    Directory? temporary;
    try {
      final source = sources(item.sourceId);
      if (source == null) throw DownloadException(currentL10n().coreDownloadExtensionMissing);
      final rootDirectory = await root;
      // A folder the person already has for this manga, with an id after its name, takes the new chapters.
      final within = await DownloadPaths.resolvedMangaDirectory(rootDirectory, sourceName: item.sourceName, manga: item.manga);
      final target = DownloadPaths.chapterDirectory(rootDirectory, sourceName: item.sourceName, manga: item.manga, chapter: item.chapter, within: within);
      temporary = DownloadPaths.temporaryOf(target);
      await _deleteQuietly(temporary);
      await temporary.create(recursive: true);
      final pages = await source.pages(
        SourceChapter(
          url: item.chapter.url,
          name: item.chapter.name,
          dateUpload: item.chapter.dateUpload,
          chapterNumber: item.chapter.chapterNumber,
          scanlator: item.chapter.scanlator,
        ),
      );
      if (pages.isEmpty) throw DownloadException(currentL10n().coreDownloadNoPages);
      item.total = pages.length;
      _changed();
      final batch = _settings().parallelPages;
      for (var start = 0; start < pages.length; start += batch) {
        final slice = pages.sublist(start, (start + batch).clamp(0, pages.length));
        // Files are named by the page's place in the list, not the index the source gives it (iOS 0.22.24): some
        // sources give pages the same index, and equal pages must not share a name.
        await Future.wait([
          for (var i = 0; i < slice.length; i++) _savePage(source, slice[i], temporary, start + i, pages.length),
        ]);
        item.done += slice.length;
        if (_cancelled.contains(id) || _item(id) == null) {
          await _deleteQuietly(temporary);
          return;
        }
        if (_paused.contains(id)) {
          await _deleteQuietly(temporary);
          item
            ..phase = ChapterDownloadPhase.paused
            ..done = 0;
          return;
        }
        _changed();
      }
      await _finish(item, temporary, target, rootDirectory);
      _downloaded.add(id);
      _finishedSinceIdle++;
      _items.removeWhere((i) => i.id == id);
    } on Object catch (error) {
      if (temporary != null) await _deleteQuietly(temporary);
      if (!_cancelled.contains(id) && _item(id) != null) {
        item
          ..phase = ChapterDownloadPhase.failed
          ..error = error is DownloadException ? error.message : '$error';
      }
    } finally {
      _running.remove(id);
      _cancelled.remove(id);
      _paused.remove(id);
      _changed();
      _pump();
      if (_running.isEmpty && !_items.any((i) => i.phase == ChapterDownloadPhase.queued) && _finishedSinceIdle > 0) {
        _finishedSinceIdle = 0;
        onQueueFinished?.call();
      }
    }
  }

  Future<void> _savePage(MangaSource source, ReaderPage page, Directory directory, int index, int count) async {
    Object? last;
    for (var attempt = 0; attempt < 3; attempt++) {
      try {
        final url = await source.imageUrl(page);
        final Uint8List bytes;
        if (url.startsWith('data:')) {
          bytes = UriData.parse(url).contentAsBytes();
        } else if (url.startsWith('file:')) {
          bytes = await File.fromUri(Uri.parse(url)).readAsBytes();
        } else {
          bytes = await fetch(url, source.headers);
        }
        final name = DownloadPaths.pageFileName(index, DownloadPaths.imageExtension(bytes), count: count);
        final file = File(p.join(directory.path, name));
        final partial = File('${file.path}.tmp');
        await partial.writeAsBytes(bytes, flush: true);
        await partial.rename(file.path);
        return;
      } on Object catch (error) {
        last = error;
        await Future<void>.delayed(Duration(milliseconds: 300 * (attempt + 1)));
      }
    }
    throw DownloadException(currentL10n().coreDownloadPageFailed(index + 1, '${last ?? currentL10n().coreFailed}'));
  }

  Future<void> _finish(ChapterDownloadItem item, Directory temporary, Directory target, Directory rootDirectory) async {
    if (_settings().saveAsCbz) {
      final archiveFile = DownloadPaths.chapterArchive(
        rootDirectory,
        sourceName: item.sourceName,
        manga: item.manga,
        chapter: item.chapter,
        within: target.parent,
      );
      await writeCbz(temporary, archiveFile);
      await _deleteQuietly(temporary);
      await _deleteQuietly(target);
    } else {
      await _deleteQuietly(target);
      await temporary.rename(target.path);
      await _deleteQuietly(
        DownloadPaths.chapterArchive(
          rootDirectory,
          sourceName: item.sourceName,
          manga: item.manga,
          chapter: item.chapter,
          within: target.parent,
        ),
      );
    }
  }

  /// Packs a folder of page images into a `.cbz` (a zip of the images, stored in page order).
  static Future<void> writeCbz(Directory pagesDirectory, File archiveFile) async {
    final pages = await DownloadPaths.pages(pagesDirectory) ?? const <File>[];
    final archive = Archive();
    for (final page in pages) {
      archive.add(ArchiveFile.bytes(p.basename(page.path), await page.readAsBytes()));
    }
    final partial = File('${archiveFile.path}.tmp');
    await archiveFile.parent.create(recursive: true);
    await partial.writeAsBytes(ZipEncoder().encode(archive), flush: true);
    if (await archiveFile.exists()) await archiveFile.delete();
    await partial.rename(archiveFile.path);
  }

  static Future<void> _deleteQuietly(FileSystemEntity entity) async {
    try {
      if (await entity.exists()) await entity.delete(recursive: true);
    } on FileSystemException {
      // A file in use or already gone: the next run overwrites it.
    }
  }

  Future<void> dispose() => _controller.close();
}

class DownloadException implements Exception {
  const DownloadException(this.message);
  final String message;
  @override
  String toString() => message;
}
