/// The download manager (port of `DownloadsView.swift`): the totals, the active queue on top, then everything
/// downloaded grouped by manga with covers, sizes and chapter counts. Swipe to delete or cancel.
library;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/routes.dart';
import '../../data/downloads/chapter_download_manager.dart';
import '../../data/downloads/download_providers.dart';
import '../../data/downloads/downloaded_library.dart';
import '../../design/theme.dart';
import '../../design/tokens.dart';
import '../../design/widgets/cover_image.dart';
import '../../design/widgets/grouped_section.dart';
import '../../design/widgets/ios_type.dart';
import '../../design/widgets/palette_extras.dart';
import '../../design/widgets/states.dart';
import '../../l10n/l10n.dart';
import 'download_settings_screen.dart';
import 'downloaded_manga_screen.dart';
import 'downloads_model.dart';
import 'downloads_widgets.dart';
import '../../design/widgets/yorin_nav_bar.dart';
import '../../design/widgets/bottom_inset.dart';
import '../library/library_headers.dart' show LibraryUnavailableView;
import '../../design/widgets/yorin_page_route.dart';

class DownloadsScreen extends ConsumerWidget {
  const DownloadsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final library = ref.watch(downloadedLibraryProvider);
    final snapshot = ref.watch(chapterDownloadQueueProvider).value ?? const ChapterDownloadSnapshot();
    final sort = ref.watch(downloadsSortProvider);
    final items = library.value ?? const <DownloadedManga>[];
    final queue = snapshot.queue;
    final loaded = library.hasValue;

    // iOS `.navigationTitle("Downloads")` on a List: a large title that collapses as the list scrolls, the menu as a
    // glass circle, and the empty state as ContentUnavailableView over the list.
    return CupertinoPageScaffold(
      backgroundColor: palette.background,
      child: CustomScrollView(
        slivers: [
          YorinSliverNavigationBar(
            largeTitle: Text(context.l10n.libraryDownloads),
            trailing: GlassIconButton(
              icon: CupertinoIcons.ellipsis_circle,
              semanticLabel: context.l10n.downloadsOptions,
              color: palette.readableAccent(palette.background),
              iconSize: 22,
              onPressed: () => _options(context, ref, sort),
            ),
          ),
          if (!loaded)
            const SliverFillRemaining(hasScrollBody: false, child: LoadingView())
          else if (items.isEmpty && queue.isEmpty)
            SliverFillRemaining(
              hasScrollBody: false,
              // iOS overlays the view on the whole list, so it centres between the status bar and the bottom of the
              // screen rather than under the large title: 108 pt higher than the space left under the title.
              // Measured on the simulator: the symbol's centre 417 pt down, 54 pt above the title's, 28 to the
              // description's first line.
              child: Padding(
                padding: const EdgeInsets.only(bottom: 131),
                child: Center(
                  child: LibraryUnavailableView(
                    icon: CupertinoIcons.arrow_down_circle,
                    title: context.l10n.downloadsEmptyTitle,
                    message: context.l10n.downloadsEmptyMessage,
                    iconGap: 22,
                    messageGap: 2,
                  ),
                ),
              ),
            )
          else ...[
            CupertinoSliverRefreshControl(onRefresh: () async => ref.refresh(downloadedLibraryProvider.future)),
            SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const SizedBox(height: Spacing.s),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: Spacing.l),
                    child: DownloadsSummary(series: items.length, chapters: totalChapters(items), size: totalSize(items)),
                  ),
                  const SizedBox(height: Spacing.xl),
                  if (queue.isNotEmpty) QueueSection(snapshot: snapshot),
                  if (items.isNotEmpty)
                    GroupedSection(
                      header: context.l10n.downloadsDownloadedHeader,
                      separatorIndent: 74,
                      children: [for (final item in sortedDownloads(items, sort)) DownloadedMangaTile(item: item)],
                    ),
                ],
              ),
            ),
            const SliverBottomInset(extra: 24),
          ],
        ],
      ),
    );
  }

  void _options(BuildContext context, WidgetRef ref, DownloadsSort sort) {
    showChoices(
      context,
      title: context.l10n.detailsSortByHeader,
      choices: [
        for (final option in DownloadsSort.values)
          SheetChoice(
            option == sort ? '${option.label(context.l10n)}  ✓' : option.label(context.l10n),
            () => ref.read(downloadsSortProvider.notifier).set(option),
          ),
        SheetChoice(
          context.l10n.downloadsSettings,
          () => Navigator.of(context).push(YorinPageRoute<void>(builder: (_) => const DownloadSettingsScreen())),
        ),
      ],
    );
  }
}

/// Totals over everything downloaded.
class DownloadsSummary extends StatelessWidget {
  const DownloadsSummary({super.key, required this.series, required this.chapters, required this.size});

  final int series;
  final int chapters;
  final int size;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    Widget column(String value, String title) => Expanded(
      child: Semantics(
        container: true,
        label: '$value $title',
        excludeSemantics: true,
        child: Column(
          children: [
            Text(value, maxLines: 1, style: IosType.title3.bold.tabular.copyWith(color: palette.readableAccent(palette.background))),
            const SizedBox(height: 2),
            Text(title, style: IosType.caption.copyWith(color: palette.secondaryText)),
          ],
        ),
      ),
    );
    Widget divider() => Container(width: 0.5, height: 34, color: palette.separator);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: palette.card(dark: context.isDark),
        borderRadius: BorderRadius.circular(Radii.card),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 14),
        child: Row(
          children: [
            column('$series', context.l10n.downloadsSeries),
            divider(),
            column('$chapters', context.l10n.downloadsSortChapters),
            divider(),
            column(sizeText(size), context.l10n.downloadsStorage),
          ],
        ),
      ),
    );
  }
}

/// The active queue: progress per chapter, cancel by swipe, retry failures, pause and clear all.
class QueueSection extends ConsumerWidget {
  const QueueSection({super.key, required this.snapshot});
  final ChapterDownloadSnapshot snapshot;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final manager = ref.read(chapterDownloadManagerProvider);
    final palette = context.palette;
    Widget link(String text, VoidCallback onPressed, {bool destructive = false}) => CupertinoButton(
      padding: const EdgeInsets.only(left: Spacing.m),
      minimumSize: Size.zero,
      onPressed: onPressed,
      child: Text(text, style: IosType.footnote.semibold.copyWith(color: destructive ? CupertinoColors.systemRed : palette.primary)),
    );
    return GroupedSection(
      header: context.l10n.downloadsQueue,
      separatorIndent: 64,
      headerTrailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          link(snapshot.pausedAll ? context.l10n.downloadsResumeAll : context.l10n.downloadsPauseAll, snapshot.pausedAll ? manager.resumeAll : manager.pauseAll),
          link(context.l10n.downloadsCancelAll, manager.clearQueue, destructive: true),
        ],
      ),
      children: [for (final item in snapshot.queue) QueueRow(item: item)],
    );
  }
}

class QueueRow extends ConsumerWidget {
  const QueueRow({super.key, required this.item});
  final ChapterDownloadItem item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final manager = ref.read(chapterDownloadManagerProvider);
    final status = switch (item.phase) {
      ChapterDownloadPhase.queued => Text(context.l10n.downloadsWaiting, style: IosType.caption2.copyWith(color: palette.onSurface.withValues(alpha: 0.35))),
      ChapterDownloadPhase.paused => Text(context.l10n.downloadsPaused, style: IosType.caption2.copyWith(color: palette.secondaryText)),
      ChapterDownloadPhase.downloading => Row(
        children: [
          Expanded(child: DownloadProgressBar(value: item.progress)),
          const SizedBox(width: Spacing.s),
          Semantics(
            label: context.l10n.downloadsPagesProgress(item.done, item.total),
            child: Text('${item.done}/${item.total}', style: IosType.caption2.tabular.copyWith(color: palette.secondaryText)),
          ),
        ],
      ),
      ChapterDownloadPhase.failed => Row(
        children: [
          const Icon(CupertinoIcons.exclamationmark_triangle_fill, size: 12, color: CupertinoColors.systemRed),
          const SizedBox(width: 4),
          Expanded(
            child: Text(
              item.error ?? context.l10n.downloadsFailed,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: IosType.caption2.copyWith(color: CupertinoColors.systemRed),
            ),
          ),
          CupertinoButton(
            padding: const EdgeInsets.only(left: Spacing.s),
            minimumSize: Size.zero,
            onPressed: () => manager.retry(item.id),
            child: Text(context.l10n.commonRetry, style: IosType.caption.semibold.copyWith(color: palette.primary)),
          ),
        ],
      ),
    };
    final paused = item.phase == ChapterDownloadPhase.paused;
    final canPause = item.phase == ChapterDownloadPhase.downloading || item.phase == ChapterDownloadPhase.queued || paused;
    return SwipeToDelete(
      id: 'queue-${item.id}',
      label: context.l10n.commonCancel,
      onDelete: () async => manager.cancel(item.id),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: Spacing.l, vertical: 6),
        child: Row(
          children: [
            SizedBox(
              width: 36,
              child: CoverImage(url: item.manga.thumbnailUrl, headers: coverHeaders(ref, item.manga.source), radius: 5),
            ),
            const SizedBox(width: Spacing.m),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.manga.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: IosType.subheadline.semibold.copyWith(color: palette.onSurface),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    item.chapter.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: IosType.caption.copyWith(color: palette.secondaryText),
                  ),
                  const SizedBox(height: 4),
                  status,
                ],
              ),
            ),
            if (canPause)
              CupertinoButton(
                padding: EdgeInsets.zero,
                minimumSize: const Size(36, 36),
                onPressed: () => paused ? manager.resume(item.id) : manager.pause(item.id),
                child: Icon(paused ? CupertinoIcons.play_circle : CupertinoIcons.pause_circle, size: 24, color: palette.secondaryText),
              ),
          ],
        ),
      ),
    );
  }
}

/// A downloaded manga: cover, title, source, chapter count and size.
class DownloadedMangaRow extends ConsumerWidget {
  const DownloadedMangaRow({super.key, required this.item});
  final DownloadedManga item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final manga = item.manga;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Spacing.l, vertical: 6),
      child: Row(
        children: [
          SizedBox(
            width: 46,
            child: CoverImage(url: manga?.thumbnailUrl, headers: manga == null ? const {} : coverHeaders(ref, manga.source), radius: 6),
          ),
          const SizedBox(width: Spacing.m),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: IosType.subheadline.semibold.copyWith(color: palette.onSurface),
                ),
                const SizedBox(height: 3),
                Text(
                  item.sourceName ?? item.sourceFolder,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: IosType.caption.copyWith(color: palette.secondaryText),
                ),
                const SizedBox(height: 3),
                Text(
                  '${chapterCountText(item.chapters.length, l10n: context.l10n)} · ${sizeText(item.size)}',
                  style: IosType.caption.tabular.copyWith(color: palette.secondaryText),
                ),
              ],
            ),
          ),
          Icon(CupertinoIcons.chevron_forward, size: 14, color: palette.onSurface.withValues(alpha: 0.3)),
        ],
      ),
    );
  }
}

/// [DownloadedMangaRow] as a tappable, swipeable row with the long-press menu.
class DownloadedMangaTile extends ConsumerWidget {
  const DownloadedMangaTile({super.key, required this.item});
  final DownloadedManga item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final actions = ref.read(downloadsActionsProvider);
    Future<bool> confirm() =>
        confirmDestructive(
          context,
          title: context.l10n.downloadsDeleteAllOf(item.title),
          action: context.l10n.downloadsDeleteSize(sizeText(item.size)),
        );
    return SwipeToDelete(
      id: 'manga-${item.id}',
      confirm: confirm,
      onDelete: () => actions.deleteManga(item),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onLongPress: () => showChoices(
          context,
          title: item.title,
          choices: [
            if (item.manga != null) SheetChoice(context.l10n.libraryOpenSeries, () => openSeries(context, item)),
            SheetChoice(context.l10n.downloadsDeleteDownloads, () async {
              if (await confirm()) await actions.deleteManga(item);
            }, destructive: true),
          ],
        ),
        child: PressableRow(
          padding: EdgeInsets.zero,
          minHeight: 58,
          onTap: () => Navigator.of(context).push(YorinPageRoute<void>(builder: (_) => DownloadedMangaScreen(itemId: item.id))),
          child: DownloadedMangaRow(item: item),
        ),
      ),
    );
  }
}

void openSeries(BuildContext context, DownloadedManga item) {
  final manga = item.manga;
  if (manga == null) return;
  context.push(Routes.manga(manga.source), extra: manga.sourceManga);
}
