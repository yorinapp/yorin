/// Fetches a plugin novel again (parseNovel, and parsePage for paged plugins) and merges its details and chapters
/// (iOS `NovelRefresher`). Used by the title page's refresh and by library updates.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/db/novel_records.dart';
import '../../../data/db/providers.dart';
import '../../../domain/novels/novel_ids.dart';
import '../../../domain/novels/novel_reading.dart';
import '../browse/novel_hub.dart';
import '../library/novel_components.dart';
import 'novel_contents_rows.dart';

/// The number of chapters that are new since the last fetch. A novel imported from a tracker has no source until it
/// is matched ("Find in sources"): nothing is fetched.
Future<int> refreshNovel(Ref ref, NovelRecord novel) async {
  final novelId = novel.id;
  if (novelId == null || novel.sourceId == NovelIds.trackerSourceId) return 0;
  final hub = ref.read(novelHubProvider);
  // A book has no plugin to fetch again (the title page and library updates skip it too).
  if (hub.isFileBook(novel)) return 0;
  final plugin = await hub.plugin(novel.sourceId);
  final parsed = await plugin.parseNovel(novel.url);
  final items = [...?parsed.chapters];
  final total = parsed.totalPages;
  if (plugin.description.hasPages && total != null && total > 1) {
    for (var page = 2; page <= total; page++) {
      items.addAll((await plugin.parsePage(novel.url, '$page')).chapters);
    }
  }
  final seen = <String>{};
  final rows = [
    for (final item in items)
      if (seen.add(item.path))
        NovelChapterRecord(
          novelId: novelId,
          url: item.path,
          name: item.name,
          number: item.chapterNumber ?? NovelChapterNaming.chapterNumber(item.name) ?? -1,
          volume: NovelChapterNaming.volume(item.name) ?? -1,
          dateUpload: NovelPageMath.milliseconds(item.releaseTime),
        ),
  ];
  final repository = ref.read(novelRepositoryProvider);
  repository.updateDetails(
    novelId,
    NovelDetails(
      title: parsed.name.isEmpty ? null : parsed.name,
      author: parsed.author,
      artist: parsed.artist,
      description: parsed.summary,
      genres: parsed.genres?.split(',').map((g) => g.trim()).toList(),
      status: novelStatusCode(parsed.status),
      coverUrl: parsed.cover,
    ),
  );
  return repository.syncChapters(rows, novelId);
}
