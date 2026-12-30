/// Offline chapters of a web novel (iOS `NovelContentLoader.download`, `removeDownload`, `NovelFiles.downloadFile`):
/// a chapter's HTML saved under `<app support>/novel-downloads/<novel id>/<chapter id>.html` and flagged in the
/// database. The reader reads the same file first (`NovelDownloads.file`).
library;

import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../../data/db/novel_records.dart';
import '../../../data/db/providers.dart';
import '../../../sources/js/js_sources_provider.dart';
import '../browse/novel_hub.dart';
import '../reader/novel_reader_content.dart' show NovelContentException;

class NovelDownloads {
  NovelDownloads(this._ref, this.root);
  final Ref _ref;
  final Directory root;

  /// Where a chapter's saved HTML lives.
  static File file(Directory root, int novelId, int chapterId) =>
      File(p.join(root.path, 'novel-downloads', '$novelId', '$chapterId.html'));

  File fileOf(int novelId, int chapterId) => file(root, novelId, chapterId);

  /// The chapter's HTML from the plugin.
  Future<String> fetch(NovelRecord novel, NovelChapterRecord chapter) async {
    final hub = _ref.read(novelHubProvider);
    // A book of the app's own sources (imported file, Project Gutenberg, an OPDS server) has no plugin to ask.
    if (hub.isFileBook(novel)) throw NovelContentException.bookFileMissing;
    return (await hub.plugin(novel.sourceId)).parseChapter(chapter.url);
  }

  /// Saves a chapter for offline reading and flags it.
  Future<void> download(NovelRecord novel, NovelChapterRecord chapter) async {
    final novelId = novel.id;
    final chapterId = chapter.id;
    if (novelId == null || chapterId == null) return;
    final html = await fetch(novel, chapter);
    final target = fileOf(novelId, chapterId);
    await target.parent.create(recursive: true);
    await target.writeAsString(html, flush: true);
    _ref.read(novelRepositoryProvider).setDownloaded([chapterId], true);
  }

  Future<void> remove(int novelId, int chapterId) async {
    try {
      final target = fileOf(novelId, chapterId);
      if (await target.exists()) await target.delete();
    } catch (_) {}
    _ref.read(novelRepositoryProvider).setDownloaded([chapterId], false);
  }
}

final novelDownloadsProvider = FutureProvider<NovelDownloads>((ref) async {
  final root = await ref.watch(jsStorageDirectoryProvider.future);
  return NovelDownloads(ref, root);
});
