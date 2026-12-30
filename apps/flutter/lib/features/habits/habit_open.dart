/// Opening a series or one of its chapters from the habits screens.
library;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/db/providers.dart';
import '../../data/db/records.dart';
import '../recents/recent_row.dart';

/// Opens a manga's details inside the current tab.
void openSeries(BuildContext context, MangaRecord manga) => openRecentManga(context, manga);

/// Opens the manga with row id [mangaId]; does nothing when it isn't stored.
void openSeriesById(BuildContext context, WidgetRef ref, int mangaId) {
  final manga = ref.read(mangaRepositoryProvider).byId(mangaId);
  if (manga != null) openRecentManga(context, manga);
}

/// Opens [chapterId] of [manga] in the reader (the details page when the chapter is gone).
void openChapter(BuildContext context, WidgetRef ref, MangaRecord manga, int chapterId) {
  final chapter = ref.read(chapterRepositoryProvider).byId(chapterId);
  openRecentChapter(context, ref, manga, chapter);
}
