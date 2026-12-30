/// The library selection's Download menu on Android (`LibraryViewModel.performDownloadAction`): the next 1, 5, 10 or 25
/// unread chapters of every selected series, all their unread chapters, or their bookmarked ones. Chapters already
/// queued or downloaded are skipped before the count is taken, as native `filterNotQueuedOrDownloaded` does.
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/db/providers.dart';
import '../../data/db/records.dart';
import '../details/details_hooks.dart' show ChapterDownloadStatus, downloadsGatewayProvider;
import '../details/details_model.dart' show sourceDisplayName;
import '../../l10n/l10n.dart';
import '../../sources/manga_source.dart';

enum LibraryDownloadAction {
  next1(1),
  next5(5),
  next10(10),
  next25(25),
  unread(null),
  bookmarked(null);

  const LibraryDownloadAction(this.amount);

  /// How many unread chapters it takes; null for all of them.
  final int? amount;

  /// The chapters this action downloads from one series: [chapters] in any order, [busy] the ids already queued or
  /// downloaded. Oldest first, the order they read in.
  List<ChapterRecord> pick(List<ChapterRecord> chapters, Set<int> busy) {
    final ordered = [...chapters]..sort((a, b) => b.sourceOrder.compareTo(a.sourceOrder));
    final free = [for (final c in ordered) if (c.id != null && !busy.contains(c.id)) c];
    if (this == bookmarked) return [for (final c in free) if (c.bookmark) c];
    final unread = [for (final c in free) if (!c.read) c];
    final count = amount;
    return count == null ? unread : unread.take(count).toList();
  }
}

/// Queues [action] for every series in [mangaIds]. Local series cannot be downloaded and are left out.
Future<void> downloadLibrarySelection(ProviderContainer container, Iterable<int> mangaIds, LibraryDownloadAction action) async {
  final gateway = container.read(downloadsGatewayProvider);
  if (!gateway.available) return;
  final mangas = container.read(mangaRepositoryProvider);
  final chapters = container.read(chapterRepositoryProvider);
  for (final id in mangaIds) {
    final manga = mangas.byId(id);
    if (manga == null || manga.source == 0) continue;
    final busy = await _busy(gateway.watch(id));
    final picked = action.pick(chapters.chaptersOf(id), busy);
    if (picked.isEmpty) continue;
    final source = container.read(sourceByIdProvider(manga.source));
    final name = (source == null ? null : sourceDisplayName(source)) ??
        mangas.sourceName(manga.source) ??
        currentL10n().detailsSourceFallbackName(manga.source);
    gateway.enqueue(picked, manga, sourceName: name);
  }
}

/// The ids of chapters with a download status (queued, running, failed or done): the gateway's first answer.
Future<Set<int>> _busy(Stream<Map<int, ChapterDownloadStatus>> statuses) async {
  try {
    final first = await statuses.first.timeout(const Duration(seconds: 5));
    return first.keys.toSet();
  } catch (_) {
    return const {};
  }
}
