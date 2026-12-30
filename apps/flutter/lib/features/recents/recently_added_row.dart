/// The "Recently added" row on top of Recents (iOS `RecentlyAddedRow`): a title, "See all" (the library sorted by
/// date added) and a horizontal strip of covers, each captioned "Added 2 days ago". Draws nothing when empty. The
/// same row sits on every mode's Recents; it is off until Recents' display options turn it on.
library;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/shell_tabs.dart' show RootTab;
import '../../data/db/providers.dart';
import '../../data/db/media_records.dart' show MediaRecord;
import '../../data/db/novel_records.dart' show NovelRecord;
import '../../data/db/records.dart';
import '../../data/settings/setting_keys.dart';
import '../../data/settings/settings_providers.dart';
import '../../design/theme.dart';
import '../../design/widgets/cover_image.dart';
import '../../design/widgets/ios_type.dart';
import '../../design/widgets/palette_extras.dart';
import '../../l10n/l10n.dart';
import '../../sources/manga_source.dart';
import '../library/library_modes.dart';
import '../library/title_aliases.dart' show TitleKind, titleAliasesProvider;
import '../media_library/media_library_logic.dart' show MediaLibrarySort;
import '../media_library/media_library_state.dart' show MediaLibraryKeys, mediaKindsOf;
import '../media_show/detail/media_detail_screen.dart' show pushTitle;
import '../media_show/media_target.dart';
import '../media_show/media_widgets.dart' show MediaPoster;
import '../novels/library/novel_components.dart' show NovelCover;
import '../novels/library/novel_library_screen.dart' show NovelLibraryKeys;
import '../novels/novels_routes.dart';
import '../../data/db/repositories/novel_repository.dart' show NovelLibrarySort;
import '../library/library_logic.dart' show LibrarySort;
import 'recent_row.dart' show openRecentManga;
import 'recently_added_logic.dart';

/// The row's titles for [mode], live: the library's titles added in the last 30 days.
final recentlyAddedProvider = StreamProvider.family<List<RecentlyAddedEntry>, LibraryMode>((ref, mode) {
  final db = ref.watch(databaseProvider);
  final aliases = ref.watch(titleAliasesProvider);
  Millis now() => DateTime.now().millisecondsSinceEpoch;
  switch (mode) {
    case LibraryMode.manga:
      final repo = ref.watch(historyRepositoryProvider);
      return db.watch({'mangas'}, () {
        final since = RecentlyAdded.since(now());
        return [
          for (final m in repo.recentlyAddedSince(since: since, limit: RecentlyAdded.limit))
            if (m.id != null)
              RecentlyAddedEntry(
                id: 'manga-${m.id}',
                kind: RecentlyAddedKind.manga,
                title: aliases.display(m.title),
                addedAt: m.dateAdded,
                coverUrl: m.thumbnailUrl,
                target: m,
              ),
        ];
      });
    case LibraryMode.anime:
    case LibraryMode.moviesTV:
      final repo = ref.watch(mediaRepositoryProvider);
      return db.watch({'media'}, () {
        final since = RecentlyAdded.since(now());
        return [
          for (final m in repo.recentlyAddedMedia(kinds: mediaKindsOf(mode), since: since, limit: RecentlyAdded.limit))
            if (m.id != null)
              RecentlyAddedEntry(
                id: 'media-${m.id}',
                kind: RecentlyAddedKind.media,
                title: aliases.display(m.title, kind: TitleKind.ofMedia(m.kind)),
                addedAt: m.dateAdded,
                coverUrl: m.thumbnailUrl,
                target: m,
              ),
        ];
      });
    case LibraryMode.novels:
      final repo = ref.watch(novelRepositoryProvider);
      return db.watch({'novel'}, () {
        final since = RecentlyAdded.since(now());
        return [
          for (final n in repo.recentlyAddedNovels(since: since, limit: RecentlyAdded.limit))
            if (n.id != null)
              RecentlyAddedEntry(
                id: 'novel-${n.id}',
                kind: RecentlyAddedKind.novel,
                title: n.title,
                addedAt: n.dateAdded,
                coverUrl: n.coverUrl,
                target: n,
              ),
        ];
      });
  }
});

/// "See all": the mode's library, sorted by date added (newest first), and the Library tab selected
/// (iOS `RecentlyAddedSeeAll`).
Future<void> recentlyAddedSeeAll(BuildContext context, WidgetRef ref, LibraryMode mode) async {
  final store = ref.read(settingsStoreProvider).value;
  if (store != null) {
    switch (mode) {
      case LibraryMode.manga:
        await store.set(SettingKeys.librarySort, LibrarySort.dateAdded.rawValue);
        // Date sorts are inverted in J2K: ascending puts the newest first.
        await store.set(SettingKeys.librarySortAscending, true);
      case LibraryMode.anime:
      case LibraryMode.moviesTV:
        await store.set(MediaLibraryKeys.sort, MediaLibrarySort.dateAdded.name);
        await store.set(MediaLibraryKeys.reversed, false);
      case LibraryMode.novels:
        await store.set(NovelLibraryKeys.sort, NovelLibrarySort.dateAdded.name);
    }
  }
  if (!context.mounted) return;
  StatefulNavigationShell.maybeOf(context)?.goBranch(RootTab.library.branch);
}

/// The row (iOS `RecentlyAddedRow`): hidden when [entries] is empty.
class RecentlyAddedRow extends ConsumerWidget {
  const RecentlyAddedRow({super.key, required this.mode, required this.entries});

  final LibraryMode mode;
  final List<RecentlyAddedEntry> entries;

  static const cardWidth = 104.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (entries.isEmpty) return const SizedBox.shrink();
    final palette = context.palette;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Expanded(
                  child: Semantics(
                    header: true,
                    child: Text(
                      context.l10n.recentlyAddedTitle,
                      style: IosType.title3.bold.copyWith(color: palette.onSurface),
                    ),
                  ),
                ),
                Semantics(
                  button: true,
                  hint: context.l10n.recentlyAddedSeeAllHint,
                  child: CupertinoButton(
                    padding: EdgeInsets.zero,
                    minimumSize: const Size(44, 44),
                    onPressed: () => recentlyAddedSeeAll(context, ref, mode),
                    child: Text(
                      context.l10n.recentlyAddedSeeAll,
                      style: IosType.body.copyWith(color: palette.readableAccent(palette.background)),
                    ),
                  ),
                ),
              ],
            ),
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final (i, entry) in entries.indexed) ...[
                  if (i > 0) const SizedBox(width: 12),
                  _Card(entry: entry, mode: mode),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Card extends ConsumerWidget {
  const _Card({required this.entry, required this.mode});

  final RecentlyAddedEntry entry;
  final LibraryMode mode;

  void _open(BuildContext context) {
    switch (entry.target) {
      case final MangaRecord manga:
        openRecentManga(context, manga);
      case final MediaRecord media:
        pushTitle(
          context,
          MediaTarget(
            sourceId: media.sourceId,
            url: media.url,
            title: media.title,
            coverUrl: media.thumbnailUrl,
            kind: media.kind,
          ),
        );
      case final NovelRecord novel:
        final id = novel.id;
        if (id != null) context.push(NovelRoutes.details(id));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final days = entry.daysAgo(DateTime.now());
    final caption = days <= 0 ? context.l10n.recentlyAddedToday : context.l10n.recentlyAddedDaysAgo(days);
    final cover = switch (entry.target) {
      final MangaRecord manga => CoverImage(
        url: manga.thumbnailUrl,
        headers: ref.watch(sourceByIdProvider(manga.source))?.headers ?? const {},
        radius: 8,
      ),
      final NovelRecord novel => NovelCover.novel(novel, radius: 8),
      _ => MediaPoster(title: entry.title, coverUrl: entry.coverUrl, radius: 8),
    };
    return Semantics(
      button: true,
      excludeSemantics: true,
      label: '${entry.title}, $caption',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => _open(context),
        child: SizedBox(
          width: RecentlyAddedRow.cardWidth,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              cover,
              const SizedBox(height: 4),
              Text(
                entry.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: IosType.subheadline.medium.copyWith(color: palette.onSurface),
              ),
              Text(
                caption,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: IosType.caption.copyWith(color: palette.secondaryText),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
