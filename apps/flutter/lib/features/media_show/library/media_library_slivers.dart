/// The Anime and Movies & TV library bodies (iOS `MediaLibraryView`, its grid part): the servers strip, Continue
/// watching, then the saved titles of the mode as a poster grid with the unseen count. Registered in
/// `libraryModeSliversProvider` by the app.
library;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/db/media_records.dart';
import '../../../data/db/providers.dart';
import '../../../data/db/repositories/media_repository.dart';
import '../../../design/theme.dart';
import '../../../design/tokens.dart';
import '../../../design/widgets/cover_image.dart';
import '../../../design/widgets/ios_type.dart';
import '../../../design/widgets/states.dart';
import '../../library/library_modes.dart';
import '../detail/media_detail_screen.dart' show pushTitle;
import '../detail/media_playback.dart';
import '../media_target.dart';
import '../../../l10n/l10n.dart';

Set<MediaKind> mediaKindsOf(LibraryMode mode) => switch (mode) {
      LibraryMode.anime => const {MediaKind.anime},
      LibraryMode.moviesTV => const {MediaKind.tv, MediaKind.movie},
      _ => const {},
    };

MediaTarget mediaTargetOf(MediaRecord media) => MediaTarget(
      sourceId: media.sourceId,
      url: media.url,
      title: media.title,
      coverUrl: media.thumbnailUrl,
      kind: media.kind,
    );

/// The slivers of [mode]'s library; [header] goes above them (the servers strip).
List<Widget> mediaLibrarySlivers(BuildContext context, WidgetRef ref, LibraryMode mode, {List<Widget> header = const []}) {
  final kinds = mediaKindsOf(mode);
  final all = ref.watch(mediaLibraryProvider);
  final items = [for (final l in all.value ?? const <LibraryMedia>[]) if (kinds.contains(l.media.kind)) l];
  final history = [
    for (final h in ref.watch(recentMediaHistoryProvider).value ?? const <MediaHistoryItem>[])
      if (kinds.contains(h.media.kind) && !h.episode.seen) h,
  ].take(12).toList();
  final palette = context.palette;
  return [
    if (header.isNotEmpty) SliverToBoxAdapter(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: header)),
    if (history.isNotEmpty) ...[
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(Spacing.l, Spacing.m, Spacing.l, Spacing.s),
          child: Text(context.l10n.mediaContinueWatching, style: IosType.title3.semibold.copyWith(color: palette.onSurface)),
        ),
      ),
      SliverToBoxAdapter(
        child: SizedBox(
          height: 150,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: Spacing.l),
            itemCount: history.length,
            separatorBuilder: (_, _) => const SizedBox(width: Spacing.m),
            itemBuilder: (context, i) => _ContinueCard(item: history[i]),
          ),
        ),
      ),
    ],
    if (all.hasValue && items.isEmpty)
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.only(top: Spacing.xxl),
          child: EmptyStateView(
            icon: mode == LibraryMode.anime ? CupertinoIcons.sparkles : CupertinoIcons.film,
            title: context.l10n.mediaNothingSavedYet,
            message: context.l10n.mediaLibraryEmptyMessage,
          ),
        ),
      )
    else ...[
      if (items.isNotEmpty)
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(Spacing.l, Spacing.l, Spacing.l, Spacing.s),
            child: Text(
              context.l10n.mediaTitleCount(items.length),
              style: IosType.subheadline.copyWith(color: palette.secondaryText),
            ),
          ),
        ),
      SliverPadding(
        padding: const EdgeInsets.symmetric(horizontal: Spacing.l),
        sliver: SliverGrid.builder(
          gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
            maxCrossAxisExtent: 130,
            mainAxisSpacing: Spacing.m,
            crossAxisSpacing: Spacing.m,
            childAspectRatio: 0.52,
          ),
          itemCount: items.length,
          itemBuilder: (context, i) => _Poster(item: items[i]),
        ),
      ),
    ],
  ];
}

class _Poster extends StatelessWidget {
  const _Poster({required this.item});
  final LibraryMedia item;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return GestureDetector(
      onTap: () => pushTitle(context, mediaTargetOf(item.media)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AspectRatio(
            aspectRatio: 2 / 3,
            child: Stack(
              fit: StackFit.expand,
              children: [
                CoverImage(url: item.media.thumbnailUrl),
                if (item.unseen > 0)
                  Positioned(
                    top: 6,
                    left: 6,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(color: palette.primary, borderRadius: BorderRadius.circular(6)),
                      child: Text('${item.unseen}', style: IosType.caption.semibold.copyWith(color: const Color(0xFFFFFFFF))),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          Text(
            item.media.title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: IosType.footnote.copyWith(color: palette.onSurface),
          ),
        ],
      ),
    );
  }
}

class _ContinueCard extends ConsumerWidget {
  const _ContinueCard({required this.item});
  final MediaHistoryItem item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final e = item.episode;
    final fraction = e.durationMs > 0 ? (e.positionMs / e.durationMs).clamp(0.0, 1.0) : 0.0;
    return GestureDetector(
      onTap: () => MediaPlayback.resume(context, ref, item),
      child: SizedBox(
        width: 200,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(Radii.cover),
              child: SizedBox(
                height: 112,
                width: 200,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    CoverImage(url: e.previewUrl ?? item.media.backgroundUrl ?? item.media.thumbnailUrl, framed: false),
                    Align(
                      alignment: Alignment.bottomLeft,
                      child: FractionallySizedBox(
                        widthFactor: fraction,
                        child: Container(height: 3, color: palette.primary),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 4),
            Text(
              '${item.media.title} · ${MediaPlayback.episodeNumberText(e)}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: IosType.footnote.copyWith(color: palette.onSurface),
            ),
          ],
        ),
      ),
    );
  }
}
