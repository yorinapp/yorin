/// One downloaded manga (port of `DownloadedMangaView.swift`): a header with its cover and totals, then each
/// downloaded chapter with its pages and size. Swipe a chapter to delete it, or delete them all.
library;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/routes.dart';
import '../../data/db/providers.dart';
import '../../data/db/scanlator_filter.dart';
import '../../data/downloads/downloaded_library.dart';
import '../../design/theme.dart';
import '../../design/tokens.dart';
import '../../design/widgets/cover_image.dart';
import '../../design/widgets/grouped_section.dart';
import '../../design/widgets/ios_type.dart';
import '../../design/widgets/states.dart';
import '../../domain/manga.dart';
import '../../l10n/l10n.dart';
import '../reader/reader_args.dart';
import 'downloads_model.dart';
import 'downloads_screen.dart';
import 'downloads_widgets.dart';
import '../../design/widgets/yorin_nav_bar.dart';

class DownloadedMangaScreen extends ConsumerWidget {
  const DownloadedMangaScreen({super.key, required this.itemId});

  /// The manga folder's path, as [DownloadedManga.id].
  final String itemId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final items = ref.watch(downloadedLibraryProvider).value ?? const <DownloadedManga>[];
    final item = items.where((i) => i.id == itemId).firstOrNull;
    return CupertinoPageScaffold(
      backgroundColor: palette.background,
      navigationBar: YorinNavigationBar(
        middle: Text(item?.title ?? context.l10n.libraryDownloads, maxLines: 1, overflow: TextOverflow.ellipsis),
        backgroundColor: palette.background.withValues(alpha: 0.92),
        border: null,
        trailing: item == null
            ? null
            : BarIcon(
                icon: CupertinoIcons.trash,
                label: context.l10n.downloadsDeleteAll,
                onPressed: () async {
                  final ok = await confirmDestructive(
                    context,
                    title: context.l10n.downloadsDeleteAllOf(item.title),
                    action: context.l10n.downloadsDeleteSize(sizeText(item.size)),
                  );
                  if (!ok || !context.mounted) return;
                  await ref.read(downloadsActionsProvider).deleteManga(item);
                  if (context.mounted) Navigator.of(context).pop();
                },
              ),
      ),
      child: SafeArea(
        bottom: false,
        child: item == null
            ? Center(
                child: EmptyStateView(icon: CupertinoIcons.arrow_down_circle, title: context.l10n.downloadsEmptyTitle),
              )
            : _Content(item: item),
      ),
    );
  }
}

class _Content extends ConsumerWidget {
  const _Content({required this.item});
  final DownloadedManga item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final actions = ref.read(downloadsActionsProvider);
    return ListView(
      padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom + Spacing.xl),
      children: [
        _Header(item: item),
        GroupedSection(
          header: chapterCountText(item.chapters.length, l10n: context.l10n),
          separatorIndent: Spacing.l,
          children: [
            for (final chapter in item.chapters)
              SwipeToDelete(
                id: chapter.id,
                onDelete: () => actions.deleteChapters([chapter], item),
                child: PressableRow(
                  onTap: _canRead(chapter) ? () => _read(context, ref, chapter) : null,
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              chapter.title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: IosType.subheadline.copyWith(
                                color: chapter.record?.read == true ? palette.secondaryText : palette.onSurface,
                              ),
                            ),
                            if ((chapter.record?.scanlator ?? '').isNotEmpty) ...[
                              const SizedBox(height: 3),
                              Text(
                                chapter.record!.scanlator!,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: IosType.caption.copyWith(color: palette.secondaryText),
                              ),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(width: Spacing.m),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(sizeText(chapter.size), style: IosType.caption.tabular.copyWith(color: palette.onSurface)),
                          const SizedBox(height: 3),
                          Text(
                            chapter.isArchive ? 'CBZ' : context.l10n.downloadsPageCount(chapter.pageCount),
                            style: IosType.caption2.copyWith(color: palette.secondaryText),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }

  bool _canRead(DownloadedChapter chapter) => item.manga?.id != null && chapter.record?.id != null;

  /// Opens the reader on a downloaded chapter, with the manga's chapters as the details page lists them.
  void _read(BuildContext context, WidgetRef ref, DownloadedChapter chapter) {
    final manga = item.manga;
    final record = chapter.record;
    if (manga == null || record == null || manga.id == null) return;
    final list = ScanlatorFilter.visibleFor(ref.read(chapterRepositoryProvider).chaptersOf(manga.id!), manga, keeping: record.id);
    final index = list.indexWhere((c) => c.id == record.id);
    if (index < 0) return;
    context.push(
      Routes.reader,
      extra: ReaderArgs(
        sourceId: manga.source,
        manga: manga.sourceManga,
        mangaId: manga.id,
        chapterIndex: index,
        chapters: [
          for (final c in list)
            SourceChapter(url: c.url, name: c.name, dateUpload: c.dateUpload, chapterNumber: c.chapterNumber, scanlator: c.scanlator),
        ],
      ),
    );
  }
}

class _Header extends ConsumerWidget {
  const _Header({required this.item});
  final DownloadedManga item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final manga = item.manga;
    return Padding(
      padding: const EdgeInsets.fromLTRB(Spacing.l, Spacing.s, Spacing.l, Spacing.xl),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 84,
            child: CoverImage(url: manga?.thumbnailUrl, headers: manga == null ? const {} : coverHeaders(ref, manga.source), radius: 8),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.title,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: IosType.headline.copyWith(color: palette.onSurface),
                ),
                const SizedBox(height: 6),
                _meta(context, CupertinoIcons.compass, item.sourceName ?? item.sourceFolder),
                const SizedBox(height: 6),
                _meta(context, CupertinoIcons.floppy_disk, sizeText(item.size), tabular: true),
                if (manga != null) ...[
                  const SizedBox(height: Spacing.s),
                  CupertinoButton(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
                    minimumSize: Size.zero,
                    color: palette.primary.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(50),
                    onPressed: () => openSeries(context, item),
                    child: Text(context.l10n.libraryOpenSeries, style: IosType.subheadline.semibold.copyWith(color: palette.primary)),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _meta(BuildContext context, IconData icon, String text, {bool tabular = false}) {
    final palette = context.palette;
    final style = IosType.subheadline.copyWith(color: palette.secondaryText);
    return Row(
      children: [
        Icon(icon, size: 15, color: palette.secondaryText),
        const SizedBox(width: 6),
        Expanded(
          child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: tabular ? style.tabular : style),
        ),
      ],
    );
  }
}
