/// The sheet a Recommended card opens (board `i-iphone-sugg-sheet`): Open in <source> and Search all sources, then
/// View on AniList, MangaUpdates and MAL. The last of the first two is the main action next time.
library;

import 'package:cupertino_ui/cupertino_ui.dart';

import '../../../data/suggestions/suggestion_lookup.dart';
import '../../../design/haptics.dart';
import '../../../design/theme.dart';
import '../../../design/tokens.dart';
import '../../../design/widgets/cover_image.dart';
import '../../../design/widgets/detent_sheet.dart';
import '../../../design/widgets/ios_type.dart';
import '../../../design/widgets/palette_extras.dart';
import '../../../domain/suggestions/suggestions.dart';
import '../../../l10n/l10n.dart';
import 'suggestion_actions.dart';
import 'suggestion_widgets.dart';

/// What the sheet decided: `search` for Search all sources (null [hit]: show the results), otherwise Open in
/// <source> with its [hit].
class RecommendationOutcome {
  const RecommendationOutcome({required this.search, this.hit});
  final bool search;
  final SourceHit? hit;
}

Future<RecommendationOutcome?> showRecommendationSheet(
  BuildContext context, {
  required MergedRecommendation item,
  required String? sourceName,
  required bool searchFirst,
  required Future<SourceHit?> Function() openInSource,
  required Future<SourceHit?> Function() smartSearchAll,
}) {
  final palette = context.palette;
  final dark = context.isDark;
  final cupertino = CupertinoTheme.of(context);
  return showDetentSheet<RecommendationOutcome>(
    context,
    lowHeight: 420,
    builder: (_) => YorinTheme(
      palette: palette,
      dark: dark,
      child: CupertinoTheme(
        data: cupertino,
        child: RecommendationSheet(
          item: item,
          sourceName: sourceName,
          searchFirst: searchFirst,
          openInSource: openInSource,
          smartSearchAll: smartSearchAll,
        ),
      ),
    ),
  );
}

class RecommendationSheet extends StatefulWidget {
  const RecommendationSheet({
    super.key,
    required this.item,
    required this.sourceName,
    required this.searchFirst,
    required this.openInSource,
    required this.smartSearchAll,
  });

  final MergedRecommendation item;

  /// The source the series is from; null when there is none to open in.
  final String? sourceName;
  final bool searchFirst;
  final Future<SourceHit?> Function() openInSource;
  final Future<SourceHit?> Function() smartSearchAll;

  @override
  State<RecommendationSheet> createState() => _RecommendationSheetState();
}

class _RecommendationSheetState extends State<RecommendationSheet> {
  bool _busyOpen = false;
  bool _busySearch = false;
  bool _noMatch = false;

  Future<void> _open() async {
    if (_busyOpen || _busySearch) return;
    Haptics.play(HapticEvent.selection);
    setState(() {
      _busyOpen = true;
      _noMatch = false;
    });
    SourceHit? hit;
    try {
      hit = await widget.openInSource();
    } catch (_) {}
    if (!mounted) return;
    if (hit == null) {
      setState(() {
        _busyOpen = false;
        _noMatch = true;
      });
      return;
    }
    Navigator.of(context, rootNavigator: true).pop(RecommendationOutcome(search: false, hit: hit));
  }

  Future<void> _search() async {
    if (_busyOpen || _busySearch) return;
    Haptics.play(HapticEvent.selection);
    setState(() => _busySearch = true);
    SourceHit? hit;
    try {
      hit = await widget.smartSearchAll();
    } catch (_) {}
    if (!mounted) return;
    Navigator.of(context, rootNavigator: true).pop(RecommendationOutcome(search: true, hit: hit));
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final l10n = context.l10n;
    final item = widget.item;
    final names = [for (final p in item.providers) suggestionProviderName(p)];
    final by = names.length < 2 ? names.join() : '${names.sublist(0, names.length - 1).join(', ')} & ${names.last}';
    final source = widget.sourceName;
    final actions = [
      if (source != null)
        _SheetAction(
          key: const ValueKey('suggestion-open'),
          icon: CupertinoIcons.book,
          title: l10n.detailsSuggestionsOpenIn(source),
          subtitle: _noMatch ? l10n.detailsSuggestionsNoMatch(source) : l10n.detailsSuggestionsOpenInSubtitle,
          primary: !widget.searchFirst,
          busy: _busyOpen,
          onTap: _open,
        ),
      _SheetAction(
        key: const ValueKey('suggestion-search'),
        icon: CupertinoIcons.search,
        title: l10n.detailsSuggestionsSearchAll,
        subtitle: l10n.detailsSuggestionsSearchAllSubtitle,
        primary: widget.searchFirst || source == null,
        busy: _busySearch,
        onTap: _search,
      ),
    ];
    // The remembered action comes first.
    if (widget.searchFirst && actions.length == 2) actions.insert(0, actions.removeAt(1));
    return ColoredBox(
      color: palette.background,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(Spacing.l, Spacing.l, Spacing.l, Spacing.xxl),
        children: [
          Row(
            children: [
              SizedBox(width: 56, child: CoverImage(url: item.cover, radius: Radii.cover - 2)),
              const SizedBox(width: Spacing.m),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(item.title, style: IosType.title3.bold.copyWith(color: palette.onSurface), maxLines: 2, overflow: TextOverflow.ellipsis),
                    Text(
                      l10n.detailsSuggestionsRecommendedBy(by),
                      style: IosType.footnote.copyWith(color: palette.secondaryText),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: Spacing.l),
          for (final action in actions) ...[action, const SizedBox(height: Spacing.s)],
          Row(
            children: [
              for (final (i, p) in SuggestionProvider.values.indexed) ...[
                if (i > 0) const SizedBox(width: Spacing.s),
                Expanded(child: _ProviderButton(item: item, provider: p)),
              ],
            ],
          ),
          const SizedBox(height: Spacing.m),
          Text(
            l10n.detailsSuggestionsRemembered,
            textAlign: TextAlign.center,
            style: IosType.caption.copyWith(color: palette.secondaryText),
          ),
        ],
      ),
    );
  }
}

class _SheetAction extends StatelessWidget {
  const _SheetAction({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.primary,
    required this.busy,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final bool primary;
  final bool busy;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final fill = primary ? palette.primary : palette.card(dark: context.isDark);
    final ink = primary ? palette.onPrimary : palette.onSurface;
    return Semantics(
      button: true,
      label: title,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: DecoratedBox(
          decoration: BoxDecoration(color: fill, borderRadius: BorderRadius.circular(Radii.card)),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: Spacing.l, vertical: Spacing.m + Spacing.xs),
            child: Row(
              children: [
                Icon(icon, size: 20, color: ink),
                const SizedBox(width: Spacing.m),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, style: IosType.headline.copyWith(color: ink)),
                      Text(subtitle, style: IosType.caption.copyWith(color: ink.withValues(alpha: 0.75))),
                    ],
                  ),
                ),
                if (busy) CupertinoActivityIndicator(color: ink) else Icon(CupertinoIcons.chevron_right, size: 16, color: ink),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ProviderButton extends StatelessWidget {
  const _ProviderButton({required this.item, required this.provider});
  final MergedRecommendation item;
  final SuggestionProvider provider;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final url = suggestionProviderUrl(item, provider);
    final name = provider == SuggestionProvider.myanimelist ? context.l10n.detailsSuggestionsProviderMal : suggestionProviderName(provider);
    return Semantics(
      button: true,
      enabled: url != null,
      label: context.l10n.detailsSuggestionsViewOn(suggestionProviderName(provider)),
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: url == null ? null : () => openProviderPage(url),
        child: Opacity(
          opacity: url == null ? 0.4 : 1,
          child: DecoratedBox(
            decoration: BoxDecoration(color: palette.card(dark: context.isDark), borderRadius: BorderRadius.circular(Radii.button)),
            child: SizedBox(
              height: 44,
              child: Center(
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: IosType.footnote.medium.copyWith(color: palette.onSurface))),
                    const SizedBox(width: Spacing.xs),
                    Icon(CupertinoIcons.arrow_up_right_square, size: 14, color: palette.onSurface),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
