import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/manga.dart';
import '../../sources/manga_source.dart';

/// A title of one source, as a provider key: equal when the source and the URL are.
class MangaKey {
  const MangaKey(this.sourceId, this.manga);
  final int sourceId;
  final SourceManga manga;

  @override
  bool operator ==(Object other) => other is MangaKey && other.sourceId == sourceId && other.manga.url == manga.url;

  @override
  int get hashCode => Object.hash(sourceId, manga.url);
}

MangaSource _source(Ref ref, int id) =>
    ref.read(sourceByIdProvider(id)) ?? (throw StateError('This source is not installed.'));

/// Failures surface at once with a Retry button, rather than retrying behind the user's back.
Duration? _noRetry(int count, Object error) => null;

/// The title's full details, merged over what the listing had.
final mangaDetailsProvider = FutureProvider.autoDispose.family<SourceManga, MangaKey>(
  (ref, key) async => key.manga.merge(await _source(ref, key.sourceId).details(key.manga)),
  retry: _noRetry,
);

/// The title's chapters, in the source's order (newest first).
final chapterListProvider = FutureProvider.autoDispose.family<List<SourceChapter>, MangaKey>(
  (ref, key) => _source(ref, key.sourceId).chapters(key.manga),
  retry: _noRetry,
);

/// The chapter Read opens: the oldest, since there is no reading history yet (Phase 2 adds Continue).
int? firstChapterIndex(List<SourceChapter> chapters) => chapters.isEmpty ? null : chapters.length - 1;
