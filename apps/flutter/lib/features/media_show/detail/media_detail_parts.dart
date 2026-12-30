/// Pieces of a title page that iOS keeps in `MediaDetailView`'s extensions: the notice toast, the selection capsule
/// that replaces Play while episodes are selected, the movie's download card (`MediaMovieDownloadButton`) and the
/// "Continue at 12:31 · iPad" and "This is an anime · Move to Anime" capsules.
library;

import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/downloads/chapter_download_logic.dart' show formattedSize;
import '../../../data/downloads/download_providers.dart';
import '../../../data/downloads/media_download_center.dart';
import '../../../data/downloads/media_download_models.dart';
import '../../../design/theme.dart';
import '../../../design/widgets/glass.dart';
import '../../../design/widgets/ios_type.dart';
import '../../../design/widgets/yorin_menu.dart';
import '../../../design/widgets/yorin_nav_bar.dart';
import '../../../domain/media/anime_match.dart' show AnimeMatch;
import '../../../domain/media/title_similarity.dart';
import '../../downloads/media_downloads_screen.dart' show MediaDownloadGlyph, MediaDownloadIdleGlyph;
import '../catalog/catalog_models.dart';
import '../catalog/catalog_providers.dart' show aniListClientProvider;
import '../media_widgets.dart' show MediaPoster;
import '../../../design/widgets/page_sheet.dart';
import '../../../design/widgets/search_field.dart' show ScrollQuiet;
import '../../../l10n/l10n.dart';

/// The text of a notice (`notice`): one line on glass, above Play.
class MediaNoticeToast extends StatelessWidget {
  const MediaNoticeToast({super.key, required this.text});
  final String text;

  @override
  Widget build(BuildContext context) => LiquidGlass(
        shape: const StadiumBorder(),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Text(text, style: IosType.subheadline.semibold.copyWith(color: context.palette.onSurface)),
        ),
      );
}

/// Selecting episodes: Done, the count, Select all and Download selected, where Play sits otherwise.
class MediaSelectionBar extends StatelessWidget {
  const MediaSelectionBar({
    super.key,
    required this.count,
    required this.accent,
    required this.onAccent,
    required this.onDone,
    required this.onSelectAll,
    required this.onDownload,
  });

  final int count;
  final Color accent;
  final Color onAccent;
  final VoidCallback onDone;
  final VoidCallback onSelectAll;
  final VoidCallback onDownload;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final none = count == 0;
    return DecoratedBox(
      decoration: const ShapeDecoration(
        shape: StadiumBorder(),
        shadows: [BoxShadow(color: Color(0x26000000), blurRadius: 20, offset: Offset(0, 5))],
      ),
      child: LiquidGlass(
        shape: const StadiumBorder(),
        child: Padding(
          padding: const EdgeInsets.all(4),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              CupertinoButton(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                minimumSize: const Size(44, 44),
                onPressed: onDone,
                child: Text(context.l10n.commonDone, style: IosType.headline.copyWith(color: palette.onSurface)),
              ),
              const SizedBox(width: 6),
              ConstrainedBox(
                constraints: const BoxConstraints(minWidth: 84),
                child: Text(
                  context.l10n.mediaSelectedCount(count),
                  textAlign: TextAlign.center,
                  style: IosType.subheadline.semibold
                      .copyWith(color: palette.secondaryText, fontFeatures: const [FontFeature.tabularFigures()]),
                ),
              ),
              const SizedBox(width: 6),
              Semantics(
                button: true,
                label: context.l10n.mediaSelectAll,
                excludeSemantics: true,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () {
                    HapticFeedback.selectionClick();
                    onSelectAll();
                  },
                  child: SizedBox(
                    width: 40,
                    height: 40,
                    child: Icon(CupertinoIcons.list_bullet_indent, size: 19, color: palette.onSurface),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Semantics(
                button: true,
                enabled: !none,
                label: context.l10n.mediaDownloadSelected,
                excludeSemantics: true,
                child: GestureDetector(
                  onTap: none ? null : onDownload,
                  child: Opacity(
                    opacity: none ? 0.5 : 1,
                    child: Container(
                      height: 44,
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      decoration: ShapeDecoration(color: accent, shape: const StadiumBorder()),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(CupertinoIcons.arrow_down_circle_fill, size: 18, color: onAccent),
                          const SizedBox(width: 6),
                          Text(context.l10n.mediaDownload, style: IosType.headline.copyWith(color: onAccent)),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// What a movie's download card says on its first line (iOS `MediaDownloadItem.movieTitle`).
String movieDownloadTitle(MediaDownloadItem item, L10n l10n) => switch (item.phase) {
      MediaDownloadPhase.preparing => l10n.mediaDownloadPreparing,
      MediaDownloadPhase.queued => l10n.mediaDownloadQueued,
      MediaDownloadPhase.downloading => l10n.mediaDownloadDownloadingPercent((item.progress * 100).floor()),
      MediaDownloadPhase.waiting => item.waitingForWifi ? l10n.mediaDownloadWaitingWifi : l10n.mediaDownloadWaitingConnection,
      MediaDownloadPhase.paused => l10n.mediaDownloadPaused,
      MediaDownloadPhase.failed => l10n.mediaDownloadFailed,
      MediaDownloadPhase.downloaded => l10n.mediaDownloadDownloadedSize(formattedSize(item.bytes)),
    };

/// A movie's download, under Play (iOS `MediaMovieDownloadButton`): "Download" (with "From Torrentio" or "Choose
/// where to download from"), then the download's state with its actions, or the failure with Retry.
class MediaMovieDownloadButton extends ConsumerStatefulWidget {
  const MediaMovieDownloadButton({super.key, required this.episodeId, this.source, required this.start, this.chooseSource});

  final int episodeId;

  /// The remembered "Download from…" source, shown under "Download".
  final String? source;
  final VoidCallback start;
  final VoidCallback? chooseSource;

  @override
  ConsumerState<MediaMovieDownloadButton> createState() => _MediaMovieDownloadButtonState();
}

class _MediaMovieDownloadButtonState extends ConsumerState<MediaMovieDownloadButton> {
  StreamSubscription<void>? _changes;
  MediaDownloadCenter? _center;

  @override
  void dispose() {
    _changes?.cancel();
    super.dispose();
  }

  void _watch(MediaDownloadCenter center) {
    if (identical(center, _center)) return;
    _center = center;
    _changes?.cancel();
    _changes = center.changes.listen((_) {
      if (mounted) setState(() {});
    });
  }

  MediaDownloadItem? _item(MediaDownloadCenter? center) {
    if (center == null) return null;
    for (final item in center.items) {
      if (item.episodeId == widget.episodeId) return item;
    }
    return null;
  }

  String? _detail(MediaDownloadItem? item) {
    if (item == null) {
      return widget.source != null ? context.l10n.mediaDownloadFrom(widget.source!) : (widget.chooseSource != null ? context.l10n.mediaDownloadChooseWhere : null);
    }
    final percent = '${(item.progress * 100).floor()}%';
    return switch (item.phase) {
      MediaDownloadPhase.downloading => (item.expectedBytes ?? 0) > 0
          ? context.l10n.mediaDownloadProgressOf(percent, formattedSize(item.bytes), formattedSize(item.expectedBytes!))
          : percent,
      MediaDownloadPhase.paused => context.l10n.mediaDownloadTapToResume(percent),
      MediaDownloadPhase.downloaded => item.streamLabel == null ? null : context.l10n.mediaDownloadFrom(item.streamLabel!),
      _ => item.streamLabel,
    };
  }

  List<YorinMenuEntry> _actions(MediaDownloadCenter center, MediaDownloadItem item) => switch (item.phase) {
        MediaDownloadPhase.preparing => [_cancel(center, item)],
        MediaDownloadPhase.queued || MediaDownloadPhase.downloading || MediaDownloadPhase.waiting => [
            YorinMenuAction(label: context.l10n.mediaPause, icon: CupertinoIcons.pause, onTap: () => center.pause(item.id)),
            _cancel(center, item),
          ],
        MediaDownloadPhase.paused => [
            YorinMenuAction(label: context.l10n.mediaResume, icon: CupertinoIcons.arrow_down, onTap: () => center.resume(item.id)),
            _cancel(center, item),
          ],
        MediaDownloadPhase.failed => [
            YorinMenuAction(label: context.l10n.commonRetry, icon: CupertinoIcons.arrow_clockwise, onTap: () => center.retry(item.id)),
            _cancel(center, item),
          ],
        MediaDownloadPhase.downloaded => [
            YorinMenuAction(
              label: context.l10n.mediaDeleteDownload,
              icon: CupertinoIcons.trash,
              destructive: true,
              onTap: () {
                HapticFeedback.selectionClick();
                unawaited(center.delete(item.id));
              },
            ),
          ],
      };

  YorinMenuEntry _cancel(MediaDownloadCenter center, MediaDownloadItem item) => YorinMenuAction(
        label: context.l10n.mediaCancelDownload,
        icon: CupertinoIcons.xmark,
        destructive: true,
        onTap: () => unawaited(center.delete(item.id)),
      );

  @override
  Widget build(BuildContext context) {
    final center = ref.watch(mediaDownloadCenterProvider).value;
    if (center != null) _watch(center);
    final item = _item(center);
    final palette = context.palette;
    Widget card() {
      final detail = _detail(item);
      final title = item == null ? context.l10n.mediaDownload : (item.phase == MediaDownloadPhase.downloading ? context.l10n.mediaDownloading : movieDownloadTitle(item, context.l10n));
      final active = item != null && (item.phase == MediaDownloadPhase.downloading || item.phase == MediaDownloadPhase.paused);
      return Semantics(
        button: true,
        label: [title, ?detail].join(', '),
        excludeSemantics: true,
        child: Container(
          height: 52,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          decoration: ShapeDecoration(
            color: palette.primary.withValues(alpha: item == null ? 0.12 : 0.08),
            shape: RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(14)),
          ),
          child: Stack(
            children: [
              Row(
                children: [
                  if (item == null)
                    const MediaDownloadIdleGlyph(size: 22)
                  else
                    MediaDownloadGlyph(item: item, color: palette.primary, size: 22),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(title, maxLines: 1, overflow: TextOverflow.ellipsis,
                            style: IosType.subheadline.semibold.copyWith(color: palette.onSurface)),
                        if (detail != null) ...[
                          const SizedBox(height: 1),
                          Text(detail, maxLines: 1, overflow: TextOverflow.ellipsis,
                              style: IosType.caption.copyWith(color: palette.secondaryText)),
                        ],
                      ],
                    ),
                  ),
                  if (item?.phase == MediaDownloadPhase.downloaded)
                    Icon(CupertinoIcons.chevron_down, size: 12, color: palette.secondaryText.withValues(alpha: 0.6)),
                ],
              ),
              if (active)
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 5,
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: FractionallySizedBox(
                      widthFactor: item.progress.clamp(0.0, 1.0),
                      child: Container(
                        height: 3,
                        decoration: ShapeDecoration(
                          color: palette.primary.withValues(alpha: item.phase == MediaDownloadPhase.paused ? 0.4 : 0.9),
                          shape: const StadiumBorder(),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      );
    }

    final Widget body;
    if (item != null && item.phase == MediaDownloadPhase.failed && center != null) {
      body = _failed(context, center, item);
    } else if (item != null && center != null) {
      body = YorinMenuButton(entries: () => _actions(center, item), child: card());
    } else {
      body = Row(
        children: [
          Expanded(child: GestureDetector(onTap: widget.start, child: card())),
          if (widget.chooseSource != null && widget.source != null) ...[
            const SizedBox(width: 8),
            YorinMenuButton(
              semanticLabel: context.l10n.mediaDownloadOptions,
              entries: () => [
                YorinMenuAction(
                  label: context.l10n.mediaChangeDownloadSource,
                  icon: CupertinoIcons.arrow_branch,
                  onTap: widget.chooseSource!,
                ),
              ],
              child: Container(
                width: 46,
                height: 52,
                decoration: ShapeDecoration(
                  color: palette.onSurface.withValues(alpha: 0.06),
                  shape: RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(14)),
                ),
                child: Icon(CupertinoIcons.ellipsis, size: 15, color: palette.onSurface),
              ),
            ),
          ],
        ],
      );
    }
    return Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: body);
  }

  Widget _failed(BuildContext context, MediaDownloadCenter center, MediaDownloadItem item) {
    final palette = context.palette;
    Widget pill(String title, IconData icon, VoidCallback onTap) => GestureDetector(
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
            decoration: ShapeDecoration(color: palette.primary.withValues(alpha: 0.14), shape: const StadiumBorder()),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(icon, size: 13, color: palette.primary),
              const SizedBox(width: 5),
              Text(title, style: IosType.footnote.semibold.copyWith(color: palette.primary)),
            ]),
          ),
        );
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: ShapeDecoration(
        color: const Color(0xFFFF3B30).withValues(alpha: 0.08),
        shape: RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(14)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(CupertinoIcons.exclamationmark_circle_fill, size: 20, color: Color(0xFFFF3B30)),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(context.l10n.mediaDownloadFailed, style: IosType.subheadline.semibold.copyWith(color: palette.onSurface)),
                    const SizedBox(height: 2),
                    Text(item.error ?? context.l10n.mediaSomethingWentWrong, style: IosType.caption.copyWith(color: palette.secondaryText)),
                  ],
                ),
              ),
              Semantics(
                button: true,
                label: context.l10n.mediaDismiss,
                excludeSemantics: true,
                child: GestureDetector(
                  onTap: () => unawaited(center.delete(item.id)),
                  child: Icon(CupertinoIcons.xmark, size: 12, weight: 700, color: palette.secondaryText),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(children: [
            pill(context.l10n.commonRetry, CupertinoIcons.arrow_clockwise, () => center.retry(item.id)),
            if (widget.chooseSource != null) ...[
              const SizedBox(width: 8),
              pill(context.l10n.mediaChooseSource, CupertinoIcons.arrow_branch, widget.chooseSource!),
            ],
          ]),
        ],
      ),
    );
  }
}

/// A capsule under the action bar: "Continue at 12:31 · iPad", "This is an anime · Move to Anime".
class MediaHeaderCapsule extends StatelessWidget {
  const MediaHeaderCapsule({super.key, required this.tint, required this.child, required this.onTap});
  final Color tint;
  final Widget child;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
        child: Align(
          alignment: Alignment.centerLeft,
          child: GestureDetector(
            onTap: onTap,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
              decoration: ShapeDecoration(color: tint.withValues(alpha: 0.12), shape: const StadiumBorder()),
              child: DefaultTextStyle.merge(style: IosType.footnote.semibold, child: child),
            ),
          ),
        ),
      );
}

// Match with AniList ---------------------------------------------------------------------------------------------------

/// AniList's results for [titles], best title score first; AniList's order breaks ties (iOS `AniListMatchSheet.ranked`).
List<({CatalogMedia media, int score})> rankAniListMatches(List<CatalogMedia> found, List<String> titles) {
  final scored = [
    for (final (index, media) in found.indexed)
      (
        index: index,
        media: media,
        score: [
          for (final wanted in titles)
            for (final title in media.titles) TitleSimilarity.score(wanted, title),
        ].fold(0, (a, b) => a > b ? a : b),
      ),
  ]..sort((a, b) => a.score != b.score ? b.score.compareTo(a.score) : a.index.compareTo(b.index));
  return [for (final s in scored) (media: s.media, score: s.score)];
}

/// "Match with AniList": AniList's results for the title, the confident match first. Answers the picked entry.
Future<CatalogMedia?> showAniListMatchSheet(BuildContext context, WidgetRef ref, {required String title}) =>
    Navigator.of(context, rootNavigator: true).push<CatalogMedia>(
      pageSheetRoute<CatalogMedia>((_) => AniListMatchSheet(title: title)),
    );

class AniListMatchSheet extends ConsumerStatefulWidget {
  const AniListMatchSheet({super.key, required this.title});
  final String title;

  @override
  ConsumerState<AniListMatchSheet> createState() => _AniListMatchSheetState();
}

class _AniListMatchSheetState extends ConsumerState<AniListMatchSheet> {
  late final _query = TextEditingController(text: widget.title);
  List<({CatalogMedia media, int score})>? _results;
  Timer? _debounce;
  int _search = 0;

  @override
  void initState() {
    super.initState();
    _schedule(widget.title, delay: Duration.zero);
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _query.dispose();
    super.dispose();
  }

  void _schedule(String text, {Duration delay = const Duration(milliseconds: 400)}) {
    _debounce?.cancel();
    final trimmed = text.trim();
    if (trimmed.isEmpty) return;
    _debounce = Timer(delay, () => unawaited(_run(trimmed)));
  }

  Future<void> _run(String text) async {
    final search = ++_search;
    setState(() => _results = null);
    List<CatalogMedia> found;
    try {
      found = await ref.read(aniListClientProvider).search(text);
    } catch (_) {
      found = const [];
    }
    if (!mounted || search != _search) return;
    setState(() => _results = rankAniListMatches(found, [widget.title, text]));
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final results = _results;
    return CupertinoPageScaffold(
      backgroundColor: palette.background,
      navigationBar: YorinNavigationBar(
        automaticallyImplyLeading: false,
        backgroundColor: palette.background,
        leading: CupertinoButton(
          padding: EdgeInsets.zero,
          minimumSize: const Size(44, 44),
          onPressed: () => Navigator.of(context).pop(),
          child: Text(context.l10n.commonCancel, style: IosType.body.copyWith(color: palette.primary)),
        ),
        middle: Text(context.l10n.mediaMatchWithAniList),
      ),
      child: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
              child: ScrollQuiet(child: CupertinoSearchTextField(controller: _query, onChanged: _schedule, onSubmitted: (t) => _schedule(t, delay: Duration.zero))),
            ),
            Expanded(
              child: results == null
                  ? const Center(child: CupertinoActivityIndicator())
                  : results.isEmpty
                      ? Center(
                          child: Padding(
                            padding: const EdgeInsets.all(32),
                            child: Text(context.l10n.mediaNoResultsFor(_query.text),
                                textAlign: TextAlign.center, style: IosType.headline.copyWith(color: palette.onSurface)),
                          ),
                        )
                      : ListView.separated(
                          itemCount: results.length,
                          separatorBuilder: (_, _) =>
                              Container(height: 0.5, margin: const EdgeInsets.only(left: 72), color: palette.separator),
                          itemBuilder: (context, i) {
                            final result = results[i];
                            return GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: () => Navigator.of(context).pop(result.media),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                                child: Row(children: [
                                  SizedBox(width: 44, child: MediaPoster(title: result.media.title, coverUrl: result.media.cover, radius: 6)),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                      if (i == 0 && result.score >= AnimeMatch.accept)
                                        Text(context.l10n.mediaBestMatch, style: IosType.caption.bold.copyWith(color: palette.primary)),
                                      Text(result.media.title,
                                          maxLines: 2, overflow: TextOverflow.ellipsis, style: IosType.body.copyWith(color: palette.onSurface)),
                                      const SizedBox(height: 2),
                                      Text(result.media.factsLine(withSeason: false),
                                          style: IosType.caption.copyWith(color: palette.secondaryText)),
                                    ]),
                                  ),
                                ]),
                              ),
                            );
                          },
                        ),
            ),
          ],
        ),
      ),
    );
  }
}
