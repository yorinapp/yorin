/// The pieces of the Suggestions section (boards `i-iphone-sugg-*`): a row's header, its cards, skeleton cards whose
/// covers fade in, the one-line empty and error states, and the provider marks.
library;

import 'package:cupertino_ui/cupertino_ui.dart';

import '../../../design/theme.dart';
import '../../../design/tokens.dart';
import '../../../design/widgets/cover_image.dart';
import '../../../design/widgets/ios_type.dart';
import '../../../design/widgets/manga_grid_cell.dart' show InLibraryBadge;
import '../../../design/widgets/sf_symbol.dart';
import '../../../domain/suggestions/suggestions.dart';
import '../../../l10n/l10n.dart';

/// Sizes taken from the approved boards.
abstract final class SuggestionMetrics {
  static const cardWidth = 84.0;
  static const gridCardWidth = 104.0;
  static const gap = 10.0;
  static const margin = 20.0;
  static const skeletonCount = 5;
}

/// A provider's short mark on a recommendation card ("AL · MU · MAL").
String suggestionMark(SuggestionProvider provider) => switch (provider) {
  SuggestionProvider.anilist => 'AL',
  SuggestionProvider.mangaupdates => 'MU',
  SuggestionProvider.myanimelist => 'MAL',
};

String suggestionProviderName(SuggestionProvider provider) => switch (provider) {
  SuggestionProvider.anilist => 'AniList',
  SuggestionProvider.mangaupdates => 'MangaUpdates',
  SuggestionProvider.myanimelist => 'MyAnimeList',
};

/// One card: cover (fading in), the In library mark, two lines of title, and optionally the provider marks.
class SuggestionCard extends StatelessWidget {
  const SuggestionCard({
    super.key,
    required this.title,
    required this.cover,
    this.headers = const {},
    this.marks,
    this.inLibrary = false,
    this.width = SuggestionMetrics.cardWidth,
    this.onTap,
  });

  final String title;
  final String? cover;
  final Map<String, String> headers;
  final String? marks;
  final bool inLibrary;
  final double width;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Semantics(
      button: true,
      label: inLibrary ? context.l10n.coreInLibraryLabel(title) : title,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: SizedBox(
          width: width,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Stack(
                children: [
                  _FadeIn(child: CoverImage(url: cover, headers: headers)),
                  if (inLibrary)
                    const Positioned(left: 0, top: 0, child: Padding(padding: EdgeInsets.all(Spacing.xs), child: InLibraryBadge())),
                ],
              ),
              const SizedBox(height: Spacing.xs),
              Text(
                title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: IosType.caption.medium.copyWith(color: palette.onSurface, height: 1.25),
              ),
              if (marks != null)
                Padding(
                  padding: const EdgeInsets.only(top: Spacing.xxs),
                  child: Text(marks!, style: IosType.caption2.semibold.copyWith(color: palette.primary)),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Fades its child in the first time it is built, so covers appear over their skeleton rather than pop in.
class _FadeIn extends StatelessWidget {
  const _FadeIn({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(begin: 0, end: 1),
    duration: const Duration(milliseconds: 300),
    curve: Curves.easeOut,
    builder: (context, value, child) => Opacity(opacity: value, child: child),
    child: child,
  );
}

/// A card-shaped placeholder: a soft cover and two title bars. No spinner.
class SuggestionSkeletonCard extends StatelessWidget {
  const SuggestionSkeletonCard({super.key, this.width = SuggestionMetrics.cardWidth});
  final double width;

  @override
  Widget build(BuildContext context) {
    final fill = context.palette.onSurface.withValues(alpha: 0.08);
    Widget bar(double factor) => FractionallySizedBox(
      widthFactor: factor,
      child: DecoratedBox(
        decoration: BoxDecoration(color: fill, borderRadius: BorderRadius.circular(Spacing.xxs)),
        child: const SizedBox(height: Spacing.s),
      ),
    );
    return ExcludeSemantics(
      child: SizedBox(
        width: width,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AspectRatio(
              aspectRatio: coverAspectRatio,
              child: DecoratedBox(
                decoration: BoxDecoration(color: fill, borderRadius: BorderRadius.circular(Radii.cover)),
              ),
            ),
            const SizedBox(height: Spacing.s),
            bar(1),
            const SizedBox(height: Spacing.xs),
            bar(0.6),
          ],
        ),
      ),
    );
  }
}

enum SuggestionRowPhase { loading, loaded, empty, failed }

/// A line under a row that is partly answered: one provider is missing, with its own Retry.
class SuggestionRowNote {
  const SuggestionRowNote(this.text, this.onRetry);
  final String text;
  final VoidCallback onRetry;
}

/// One row: title and subtitle with See all, then skeletons, the cards, or one line (empty, or failed with Retry).
class SuggestionRowView extends StatelessWidget {
  const SuggestionRowView({
    super.key,
    required this.title,
    required this.subtitle,
    required this.phase,
    this.cards = const [],
    this.notes = const [],
    this.emptyText = '',
    this.errorText = '',
    this.loadingText,
    this.onRetry,
    this.onSeeAll,
  });

  final String title;
  final String subtitle;
  final SuggestionRowPhase phase;
  final List<Widget> cards;
  final List<SuggestionRowNote> notes;
  final String emptyText;
  final String errorText;

  /// Shown under the skeletons ("Searching this source…").
  final String? loadingText;
  final VoidCallback? onRetry;
  final VoidCallback? onSeeAll;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    Widget line(String text, {VoidCallback? retry}) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: SuggestionMetrics.margin),
      child: Row(
        children: [
          Expanded(child: Text(text, style: IosType.footnote.copyWith(color: palette.secondaryText))),
          if (retry != null)
            CupertinoButton(
              padding: EdgeInsets.zero,
              minimumSize: const Size(44, 30),
              onPressed: retry,
              child: Text(context.l10n.commonRetry, style: IosType.footnote.semibold.copyWith(color: palette.primary)),
            ),
        ],
      ),
    );
    final Widget body = switch (phase) {
      SuggestionRowPhase.loading => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: SuggestionMetrics.cardWidth / coverAspectRatio + Spacing.xl + Spacing.m,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              physics: const NeverScrollableScrollPhysics(),
              padding: const EdgeInsets.symmetric(horizontal: SuggestionMetrics.margin),
              itemCount: SuggestionMetrics.skeletonCount,
              separatorBuilder: (_, _) => const SizedBox(width: SuggestionMetrics.gap),
              itemBuilder: (_, _) => const SuggestionSkeletonCard(),
            ),
          ),
          if (loadingText != null) line(loadingText!),
        ],
      ),
      SuggestionRowPhase.loaded => SizedBox(
        height: SuggestionMetrics.cardWidth / coverAspectRatio + Spacing.xxl + Spacing.xl + Spacing.s,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: SuggestionMetrics.margin),
          itemCount: cards.length,
          separatorBuilder: (_, _) => const SizedBox(width: SuggestionMetrics.gap),
          itemBuilder: (_, i) => cards[i],
        ),
      ),
      SuggestionRowPhase.empty => line(emptyText),
      SuggestionRowPhase.failed => line(errorText, retry: onRetry),
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(SuggestionMetrics.margin, 0, SuggestionMetrics.margin, Spacing.s),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: IosType.headline.copyWith(color: palette.onSurface)),
                    Text(subtitle, style: IosType.caption.copyWith(color: palette.secondaryText)),
                  ],
                ),
              ),
              if (onSeeAll != null && phase == SuggestionRowPhase.loaded)
                CupertinoButton(
                  padding: EdgeInsets.zero,
                  minimumSize: const Size(44, 30),
                  onPressed: onSeeAll,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(context.l10n.detailsSuggestionsSeeAll, style: IosType.subheadline.copyWith(color: palette.primary)),
                      SfSymbol(
                        'chevron.right',
                        size: 12,
                        weight: FontWeight.w600,
                        color: palette.primary,
                        placeholder: Icon(CupertinoIcons.chevron_right, size: 12, color: palette.primary),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
        AnimatedSize(
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeInOut,
          alignment: Alignment.topCenter,
          child: body,
        ),
        for (final note in notes) line(note.text, retry: note.onRetry),
      ],
    );
  }
}
