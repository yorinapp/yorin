/// Video downloads, laid out like the manga download manager (port of `MediaDownloadsView.swift` and the button of
/// `MediaDownloadButton.swift`): a count pill in the title, "Downloading" first (title, episode, status line,
/// progress bar, menu), then "On this device" grouped by title with a dot in the kind's accent, the space it takes and
/// a delete-all button. Tapping a downloaded episode plays it.
library;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/semantics.dart' show CustomSemanticsAction;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/routes.dart';
import '../../data/downloads/chapter_download_logic.dart';
import '../../data/downloads/download_providers.dart';
import '../../data/downloads/media_download_center.dart';
import '../../data/downloads/media_download_models.dart';
import '../../design/theme.dart';
import '../../design/tokens.dart';
import '../../design/widgets/grouped_section.dart';
import '../../design/widgets/ios_type.dart';
import '../../design/widgets/source_image.dart';
import '../../design/widgets/states.dart';
import '../../l10n/l10n.dart';
import '../../player/player_args.dart';
import '../library/library_headers.dart' show LibraryUnavailableView;
import 'downloads_widgets.dart';
import 'media_storage_settings_screen.dart';
import '../../design/widgets/palette_extras.dart';
import '../../design/widgets/yorin_menu.dart';
import '../../design/widgets/yorin_nav_bar.dart';
import '../../design/widgets/yorin_alert.dart';
import '../../design/widgets/yorin_page_route.dart';

/// The accent a title kind is drawn in (anime, TV, movie).
Color kindAccent(BuildContext context, int kind) => switch (kind) {
  1 => CupertinoColors.systemTeal,
  2 => CupertinoColors.systemOrange,
  _ => context.palette.primary,
};

/// What the player opens for a downloaded episode, or null when the files are gone.
PlayerArgs? playerArgsFor(MediaDownloadCenter center, MediaDownloadItem item) {
  final local = center.localStream(item.episodeId);
  if (local == null) return null;
  return PlayerArgs(
    url: local.stream.url,
    title: item.mediaTitle,
    subtitle: item.episodeTitle == item.mediaTitle ? null : item.episodeTitle,
    subtitles: [for (final s in local.subtitles) PlayerSubtitle(url: s.url, title: s.label, language: s.lang)],
  );
}

class MediaDownloadsScreen extends ConsumerWidget {
  const MediaDownloadsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final center = ref.watch(mediaDownloadCenterProvider).value;
    final items = ref.watch(mediaDownloadItemsProvider).value ?? const <MediaDownloadItem>[];
    if (center == null) {
      return CupertinoPageScaffold(
        backgroundColor: palette.background,
        navigationBar: YorinNavigationBar(middle: Text(context.l10n.downloadsVideoTitle)),
        child: const LoadingView(),
      );
    }
    final active = [
      for (final i in items)
        if (i.phase != MediaDownloadPhase.downloaded) i,
    ];
    final groups = center.bytesByTitle;
    return CupertinoPageScaffold(
      backgroundColor: palette.background,
      navigationBar: YorinNavigationBar(
        backgroundColor: palette.background.withValues(alpha: 0.92),
        border: null,
        middle: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(context.l10n.downloadsVideoTitle),
            if (items.isNotEmpty) ...[const SizedBox(width: 6), CountPill(items.length)],
          ],
        ),
        trailing: Builder(
          builder: (anchor) => BarIcon(
            icon: CupertinoIcons.ellipsis_circle,
            label: context.l10n.downloadsOptions,
            // iOS: a Menu of "Downloads and storage" (gearshape) and "Remove all downloads" (trash, destructive),
            // the latter disabled while nothing is downloaded.
            // Anchored on the button, its symbols in the bar's tint, as SwiftUI draws a toolbar Menu.
            onPressed: () => showYorinMenu(anchor, alignEnd: true, iconTint: palette.readableAccent(palette.background), [
              YorinMenuAction(
                label: context.l10n.downloadsAndStorage,
                icon: CupertinoIcons.gear,
                symbol: 'gearshape',
                onTap: () => Navigator.of(context).push(YorinPageRoute<void>(builder: (_) => const MediaStorageSettingsScreen())),
              ),
              YorinMenuAction(
                label: context.l10n.downloadsRemoveAll,
                icon: CupertinoIcons.trash,
                symbol: 'trash',
                destructive: true,
                disabled: items.isEmpty,
                onTap: () async {
                  final ok = await confirmDestructive(
                    context,
                    title: context.l10n.downloadsRemoveAllVideoConfirm,
                    action: context.l10n.downloadsRemoveSize(formattedSize(center.totalBytes)),
                    message: context.l10n.downloadsRemoveAllVideoMessage,
                  );
                  if (ok) await center.removeAll();
                },
              ),
            ]),
          ),
        ),
      ),
      // iOS overlays ContentUnavailableView on the whole list, so the empty state centres on the full screen; the
      // body starts under the bar here, hence the bottom padding.
      child: items.isEmpty
          ? Padding(
              // Measured on the simulator: the symbol's centre 391 pt down, the title's 54 pt below it.
              padding: const EdgeInsets.only(bottom: 131),
              child: Center(
                child: LibraryUnavailableView(
                  icon: CupertinoIcons.arrow_down_circle,
                  title: context.l10n.downloadsVideoEmptyTitle,
                  message: context.l10n.downloadsVideoEmptyMessage,
                  iconGap: 22,
                  messageGap: 2,
                ),
              ),
            )
          : SafeArea(
              bottom: false,
              child: ListView(
                padding: EdgeInsets.only(top: Spacing.s, bottom: MediaQuery.paddingOf(context).bottom + Spacing.xl),
                children: [
                  if (active.isNotEmpty)
                    GroupedSection(
                      header: context.l10n.downloadsDownloading,
                      separatorIndent: 98,
                      headerTrailing: CupertinoButton(
                        padding: EdgeInsets.zero,
                        minimumSize: Size.zero,
                        onPressed: () {
                          tap();
                          center.queue.pausedAll ? center.resumeAll() : center.pauseAll();
                        },
                        child: Text(
                          center.queue.pausedAll ? context.l10n.downloadsResumeAll : context.l10n.downloadsPauseAll,
                          style: IosType.footnote.semibold.copyWith(color: palette.primary),
                        ),
                      ),
                      children: [for (final item in active) ActiveDownloadRow(item: item, center: center)],
                    ),
                  for (final group in groups)
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _TitleHeader(
                          group: group,
                          onDeleteAll: () async {
                            final ok = await confirmDestructive(
                              context,
                              title: context.l10n.downloadsDeleteTitleConfirm,
                              action: context.l10n.commonDelete,
                            );
                            if (ok) await center.deleteMedia(group.mediaId);
                          },
                        ),
                        GroupedSection(
                          separatorIndent: 98,
                          children: [
                            for (final item
                                in ([...center.downloaded.where((i) => i.mediaId == group.mediaId)]..sort((a, b) {
                                  final bySeason = (a.season ?? 0).compareTo(b.season ?? 0);
                                  return bySeason != 0 ? bySeason : a.episodeNumber.compareTo(b.episodeNumber);
                                })))
                              SwipeToDelete(
                                id: 'dl-${item.id}',
                                onDelete: () => center.delete(item.id),
                                child: GestureDetector(
                                  onLongPress: () => showMediaDownloadActions(context, center, item),
                                  child: PressableRow(
                                    onTap: () => _play(context, center, item),
                                    child: DownloadedEpisodeRow(item: item),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ],
                    ),
                ],
              ),
            ),
    );
  }

  static void _play(BuildContext context, MediaDownloadCenter center, MediaDownloadItem item) {
    tap();
    final args = playerArgsFor(center, item);
    if (args == null) {
      showCupertinoDialog<void>(
        context: context,
        builder: (context) => YorinAlertDialog(
          title: Text(context.l10n.recentsCouldNotPlay),
          content: Text(context.l10n.downloadsFilesMissing),
          actions: [
            CupertinoDialogAction(isDefaultAction: true, onPressed: () => Navigator.of(context).pop(), child: Text(context.l10n.commonOk)),
          ],
        ),
      );
      return;
    }
    context.push(Routes.player, extra: args);
  }
}

class _TitleHeader extends StatelessWidget {
  const _TitleHeader({required this.group, required this.onDeleteAll});
  final TitleUsage group;
  final VoidCallback onDeleteAll;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final style = IosType.footnote.semibold.copyWith(color: palette.secondaryText);
    return Padding(
      padding: const EdgeInsets.fromLTRB(Spacing.xl, 0, Spacing.l, 6),
      child: Row(
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(color: kindAccent(context, group.kind), shape: BoxShape.circle),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(group.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: style),
          ),
          Text(formattedSize(group.bytes), style: style.tabular),
          Semantics(
            label: context.l10n.downloadsDeleteAllOfLabel(group.title),
            button: true,
            child: CupertinoButton(
              padding: const EdgeInsets.only(left: 8),
              minimumSize: Size.zero,
              onPressed: onDeleteAll,
              child: Icon(CupertinoIcons.trash, size: 14, color: palette.primary),
            ),
          ),
        ],
      ),
    );
  }
}

/// A 16:9 still with a dot of the kind's colour; a plain box when there is no artwork.
class MediaStill extends StatelessWidget {
  const MediaStill({super.key, required this.url, this.width = 72, this.accent});
  final String? url;
  final double width;
  final Color? accent;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final placeholder = ColoredBox(color: palette.onSurface.withValues(alpha: 0.08));
    final address = url;
    return SizedBox(
      width: width,
      child: AspectRatio(
        aspectRatio: 16 / 9,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (address == null || address.isEmpty)
                placeholder
              else
                Image(
                  image: sourceImageProvider(address, cacheWidth: decodeWidth(context, width)),
                  fit: BoxFit.cover,
                  errorBuilder: (context, error, stack) => placeholder,
                ),
              if (accent != null)
                Positioned(
                  left: 5,
                  top: 5,
                  child: Container(
                    width: 7,
                    height: 7,
                    decoration: BoxDecoration(color: accent, shape: BoxShape.circle),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A download on its way: art, title, episode, status line, progress bar and the phase's menu.
class ActiveDownloadRow extends StatelessWidget {
  const ActiveDownloadRow({super.key, required this.item, required this.center});
  final MediaDownloadItem item;
  final MediaDownloadCenter center;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final accent = kindAccent(context, item.mediaKind);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Spacing.l, vertical: 6),
      child: Row(
        children: [
          MediaStill(url: item.artworkUrl, accent: accent),
          const SizedBox(width: Spacing.m),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.mediaTitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: IosType.subheadline.semibold.copyWith(color: palette.onSurface),
                ),
                if (item.episodeTitle != item.mediaTitle) ...[
                  const SizedBox(height: 3),
                  Text(
                    item.episodeTitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: IosType.caption.copyWith(color: palette.secondaryText),
                  ),
                ],
                const SizedBox(height: 3),
                Text(
                  item.statusText,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: IosType.caption2.tabular.copyWith(
                    color: item.phase == MediaDownloadPhase.failed ? CupertinoColors.systemRed : palette.secondaryText,
                  ),
                ),
                if (item.phase == MediaDownloadPhase.downloading || item.phase == MediaDownloadPhase.paused) ...[
                  const SizedBox(height: 4),
                  DownloadProgressBar(
                    value: item.progress,
                    color: item.phase == MediaDownloadPhase.paused ? palette.secondaryText : accent,
                  ),
                ],
              ],
            ),
          ),
          Semantics(
            label: context.l10n.downloadsActions,
            button: true,
            child: CupertinoButton(
              padding: EdgeInsets.zero,
              minimumSize: const Size(40, 40),
              onPressed: () => showMediaDownloadActions(context, center, item),
              child: MediaDownloadGlyph(item: item, color: accent),
            ),
          ),
        ],
      ),
    );
  }
}

/// A downloaded episode: still, episode line and size.
class DownloadedEpisodeRow extends StatelessWidget {
  const DownloadedEpisodeRow({super.key, required this.item});
  final MediaDownloadItem item;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Semantics(
      button: true,
      child: Row(
        children: [
          MediaStill(url: item.artworkUrl),
          const SizedBox(width: Spacing.m),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.episodeTitle,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: IosType.subheadline.semibold.copyWith(color: palette.onSurface),
                ),
                const SizedBox(height: 3),
                Text(
                  [?item.quality, formattedSize(item.bytes)].join(' · '),
                  style: IosType.caption.tabular.copyWith(color: palette.secondaryText),
                ),
              ],
            ),
          ),
          Icon(CupertinoIcons.play_circle_fill, size: 26, color: kindAccent(context, item.mediaKind)),
        ],
      ),
    );
  }
}

/// The glyph of a download's phase (iOS `MediaDownloadGlyph`): a spinner while preparing or queued, a progress ring
/// with a stop square, a clock while waiting, a dim ring with a pause glyph, a red mark, and a filled check in the
/// page's accent once downloaded. [MediaDownloadIdleGlyph] is the dim arrow before anything happens.
class MediaDownloadGlyph extends StatelessWidget {
  const MediaDownloadGlyph({super.key, required this.item, required this.color, this.size = 22});
  final MediaDownloadItem item;
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final track = palette.onSurface.withValues(alpha: 0.15);
    final Widget glyph = switch (item.phase) {
      MediaDownloadPhase.preparing || MediaDownloadPhase.queued => const CupertinoActivityIndicator(radius: 8),
      MediaDownloadPhase.downloading => CustomPaint(
          painter: _RingPainter(item.progress, color, track),
          child: Center(
            child: Container(
              width: size * 0.3,
              height: size * 0.3,
              decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(1.5)),
            ),
          ),
        ),
      MediaDownloadPhase.waiting => Icon(CupertinoIcons.clock, size: size - 5, weight: 500, color: palette.secondaryText),
      MediaDownloadPhase.paused => CustomPaint(
          painter: _RingPainter(item.progress, palette.secondaryText, track),
          child: Center(child: Icon(CupertinoIcons.pause_fill, size: size * 0.32, weight: 700, color: palette.secondaryText)),
        ),
      MediaDownloadPhase.failed =>
        Icon(CupertinoIcons.exclamationmark_circle_fill, size: size - 4, color: CupertinoColors.systemRed.resolveFrom(context)),
      MediaDownloadPhase.downloaded => Icon(CupertinoIcons.checkmark_circle_fill, size: size - 4, color: color),
    };
    return SizedBox.square(
      dimension: size,
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 200),
        child: KeyedSubtree(key: ValueKey(item.phase), child: Center(child: glyph)),
      ),
    );
  }
}

/// iOS `MediaDownloadGlyph(item: nil)`: `arrow.down.circle` in the text colour at 45%.
class MediaDownloadIdleGlyph extends StatelessWidget {
  const MediaDownloadIdleGlyph({super.key, this.size = 22});
  final double size;

  @override
  Widget build(BuildContext context) => SizedBox.square(
        dimension: size,
        child: Center(
          child: Icon(CupertinoIcons.arrow_down_circle, size: size - 4, color: context.palette.onSurface.withValues(alpha: 0.45)),
        ),
      );
}

/// iOS `ring`: a 2.5-point track and the progress from the top, inset by 1.5 points.
class _RingPainter extends CustomPainter {
  const _RingPainter(this.progress, this.color, this.track);
  final double progress;
  final Color color;
  final Color track;

  @override
  void paint(Canvas canvas, Size size) {
    final inset = (Offset.zero & size).deflate(1.5 + 1.25);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(inset, 0, 6.2832, false, paint..color = track);
    canvas.drawArc(inset, -1.5708, 6.2832 * progress.clamp(0.02, 1), false, paint..color = color);
  }

  @override
  bool shouldRepaint(_RingPainter old) => old.progress != progress || old.color != color || old.track != track;
}

/// iOS `MediaDownloadActions`: the actions a started download offers, for its menu. [play] adds Play once downloaded
/// (the Downloads page); [chooseSource] adds "Download from another source…" to a failed one.
List<YorinMenuEntry> mediaDownloadActionEntries(
  MediaDownloadCenter center,
  MediaDownloadItem item, {
  VoidCallback? play,
  VoidCallback? chooseSource,
  L10n? l10n,
}) {
  final s = l10n ?? currentL10n();
  final cancel = YorinMenuAction(
    label: s.detailsCancelDownload,
    icon: CupertinoIcons.xmark,
    symbol: 'xmark',
    destructive: true,
    onTap: () => center.delete(item.id),
  );
  return switch (item.phase) {
    MediaDownloadPhase.preparing => [cancel],
    MediaDownloadPhase.queued || MediaDownloadPhase.downloading || MediaDownloadPhase.waiting => [
        YorinMenuAction(label: s.downloadsPause, icon: CupertinoIcons.pause, symbol: 'pause', onTap: () => center.pause(item.id)),
        cancel,
      ],
    MediaDownloadPhase.paused => [
        YorinMenuAction(label: s.downloadsResume, icon: CupertinoIcons.arrow_down, symbol: 'arrow.down', onTap: () => center.resume(item.id)),
        cancel,
      ],
    MediaDownloadPhase.failed => [
        YorinMenuHeader(item.error ?? s.downloadsFailed),
        YorinMenuAction(label: s.commonRetry, icon: CupertinoIcons.arrow_clockwise, symbol: 'arrow.clockwise', onTap: () => center.retry(item.id)),
        if (chooseSource != null)
          YorinMenuAction(
            label: s.downloadsFromAnotherSource,
            icon: CupertinoIcons.arrow_branch,
            symbol: 'arrow.triangle.branch',
            onTap: chooseSource,
          ),
        cancel,
      ],
    MediaDownloadPhase.downloaded => [
        if (play != null) YorinMenuAction(label: s.downloadsPlay, icon: CupertinoIcons.play_fill, symbol: 'play.fill', onTap: play),
        YorinMenuAction(
          label: s.detailsDeleteDownload,
          icon: CupertinoIcons.trash,
          symbol: 'trash',
          destructive: true,
          onTap: () {
            tap();
            center.delete(item.id);
          },
        ),
      ],
  };
}

/// The phase's actions as iOS's `Menu { MediaDownloadActions(item:play:) }`, anchored on [context]'s widget, with Play
/// once it is downloaded.
void showMediaDownloadActions(BuildContext context, MediaDownloadCenter center, MediaDownloadItem item) {
  showYorinMenu(
    context,
    mediaDownloadActionEntries(
      center,
      item,
      l10n: context.l10n,
      play: () {
        final args = playerArgsFor(center, item);
        if (args != null) context.push(Routes.player, extra: args);
      },
    ),
  );
}

/// The button on the right of an episode row (iOS `MediaEpisodeDownloadButton`): tap to download, with "Download
/// from…" on a long press; once started, its phase's glyph and a menu with the phase's actions. [onStart] queues the
/// episode (the caller builds the item); [chooseSource] picks the source to download from (titles that can choose).
class MediaDownloadButton extends ConsumerStatefulWidget {
  const MediaDownloadButton({super.key, required this.episodeId, required this.onStart, this.chooseSource, this.color, this.size = 22});

  final int episodeId;
  final VoidCallback onStart;
  final VoidCallback? chooseSource;
  final Color? color;
  final double size;

  @override
  ConsumerState<MediaDownloadButton> createState() => _MediaDownloadButtonState();
}

class _MediaDownloadButtonState extends ConsumerState<MediaDownloadButton> {
  final _anchor = GlobalKey();

  void _menu(List<YorinMenuEntry> entries) => showYorinMenu(_anchor.currentContext ?? context, entries);

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final item = ref.watch(mediaEpisodeDownloadProvider(widget.episodeId));
    final center = ref.watch(mediaDownloadCenterProvider).value;
    final accent = widget.color ?? palette.primary;
    final chooseSource = widget.chooseSource;
    if (item == null || center == null) {
      return Semantics(
        label: context.l10n.detailsDownload,
        button: true,
        excludeSemantics: true,
        customSemanticsActions: {CustomSemanticsAction(label: context.l10n.downloadsFrom): ?chooseSource},
        child: GestureDetector(
          key: _anchor,
          behavior: HitTestBehavior.opaque,
          onTap: widget.onStart,
          onLongPress: chooseSource == null
              ? null
              : () {
                  tap();
                  _menu([
                    YorinMenuAction(
                      label: context.l10n.downloadsFrom,
                      icon: CupertinoIcons.arrow_down_circle,
                      symbol: 'arrow.down.circle',
                      onTap: chooseSource,
                    ),
                  ]);
                },
          child: SizedBox.square(dimension: 40, child: Center(child: MediaDownloadIdleGlyph(size: widget.size))),
        ),
      );
    }
    return Semantics(
      label: context.l10n.downloadsStatusLabel(item.statusText),
      button: true,
      excludeSemantics: true,
      child: GestureDetector(
        key: _anchor,
        behavior: HitTestBehavior.opaque,
        onTap: () => _menu(mediaDownloadActionEntries(center, item, chooseSource: chooseSource, l10n: context.l10n)),
        child: SizedBox.square(
          dimension: 40,
          child: Center(child: MediaDownloadGlyph(item: item, color: accent, size: widget.size)),
        ),
      ),
    );
  }
}
