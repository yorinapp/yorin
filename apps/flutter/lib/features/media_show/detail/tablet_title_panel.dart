/// The tablet title page's panel (the approved redesign): always visible beside the episodes, never a sheet. Up next
/// with its art and progress, Resume, the page's action bar (In library, Tracking, Share), and for an anime the
/// "Watch from" source list with Sub | Dub inline.
library;

import 'package:cupertino_ui/cupertino_ui.dart';

import '../../../design/adaptive_layout.dart';
import '../../../design/theme.dart';
import '../../../design/tokens.dart';
import '../../../design/widgets/palette_extras.dart';
import '../../../design/widgets/ios_type.dart';
import '../../../l10n/l10n.dart';
import '../media_widgets.dart';
import '../show/show_parts.dart' show ShowSubDubToggle;
import 'watch_from_sheet.dart';

class TabletTitlePanel extends StatelessWidget {
  const TabletTitlePanel({
    super.key,
    required this.accent,
    required this.onAccent,
    this.upNextArt,
    this.upNextSeed = '',
    this.upNextTitle,
    this.upNextCaption,
    this.progress = 0,
    required this.playLabel,
    this.onPlay,
    this.onChoose,
    this.actions,
    this.watchFrom,
    this.dub,
    this.onKind,
  });

  final Color accent;
  final Color onAccent;

  /// The next episode's still, its heading ("E5 · Night Watch") and what is left ("11 min left"); null title says
  /// there is nothing to resume yet.
  final String? upNextArt;
  final String upNextSeed;
  final String? upNextTitle;
  final String? upNextCaption;
  final double progress;
  final String playLabel;
  final VoidCallback? onPlay;

  /// A long press on Resume: pick a source.
  final VoidCallback? onChoose;

  /// The page's In library / Tracking / Share bar.
  final Widget? actions;

  /// An anime's "Watch from" source list; its Sub | Dub is [dub] and [onKind] (null when the title has no choice).
  final WatchFromSheetConfig? watchFrom;
  final bool? dub;
  final ValueChanged<bool>? onKind;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final l10n = context.l10n;
    final card = palette.card(dark: context.isDark);
    final top = MediaQuery.paddingOf(context).top;
    return ListView(
      padding: EdgeInsets.fromLTRB(Spacing.l, top + 52, Spacing.l, Spacing.xxl),
      children: [
        if (upNextTitle != null)
          Container(
            decoration: BoxDecoration(color: card, borderRadius: BorderRadius.circular(16)),
            clipBehavior: Clip.antiAlias,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Stack(
                  children: [
                    ClipRect(child: MediaStill(url: upNextArt, seed: upNextSeed, radius: 0)),
                    if (progress > 0) Positioned(left: 0, right: 0, bottom: 0, child: MediaProgressBar(value: progress, tint: accent, height: 3)),
                  ],
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(l10n.mediaUpNext.toUpperCase(), style: IosType.caption2.semibold.copyWith(color: palette.secondaryText, letterSpacing: 0.5)),
                      const SizedBox(height: 2),
                      Text(upNextTitle!, maxLines: 2, overflow: TextOverflow.ellipsis, style: IosType.headline.copyWith(color: palette.onSurface)),
                      if (upNextCaption != null) Text(upNextCaption!, style: IosType.footnote.copyWith(color: palette.secondaryText)),
                    ],
                  ),
                ),
              ],
            ),
          ),
        const SizedBox(height: Spacing.m),
        Semantics(
          button: true,
          label: playLabel,
          excludeSemantics: true,
          child: GestureDetector(
            onTap: onPlay,
            onLongPress: onChoose,
            child: Container(
              height: 52,
              alignment: Alignment.center,
              decoration: ShapeDecoration(color: onPlay == null ? accent.withValues(alpha: 0.4) : accent, shape: const StadiumBorder()),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(CupertinoIcons.play_fill, size: 18, color: onAccent),
                const SizedBox(width: 8),
                Flexible(child: Text(playLabel, maxLines: 1, overflow: TextOverflow.ellipsis, style: IosType.headline.copyWith(color: onAccent))),
              ]),
            ),
          ),
        ),
        if (actions != null) ...[const SizedBox(height: Spacing.m), actions!],
        if (watchFrom != null) ...[
          const SizedBox(height: Spacing.xl),
          Row(
            children: [
              Expanded(child: Text(l10n.mediaWatchFromPanelTitle, style: IosType.headline.copyWith(color: palette.onSurface))),
              if (dub != null)
                ShowSubDubToggle(dub: dub!, accent: accent, onAccent: onAccent, onChoose: (d) => onKind?.call(d)),
            ],
          ),
          const SizedBox(height: Spacing.s),
          WatchFromList(
            // A new episode or language checks the sources again.
            key: ValueKey('${watchFrom!.episodeLabel}/${watchFrom!.dub}/${watchFrom!.rows.length}'),
            config: watchFrom!,
            showSubDub: false,
            showFooter: false,
          ),
        ],
      ],
    );
  }
}

/// Whether the title page shows the panel beside its episodes at this size.
bool titlePanelFits(BuildContext context) =>
    AdaptiveLayout.isPadRegular(context) && MediaQuery.sizeOf(context).width >= AdaptiveLayout.titleTwoPaneWidth;
