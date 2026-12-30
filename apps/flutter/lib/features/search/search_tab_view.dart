import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../design/theme.dart';
import '../../design/tokens.dart';
import '../../design/widgets/grouped_section.dart';
import '../../design/widgets/palette_extras.dart';
import '../../design/widgets/ios_type.dart';
import '../../sources/manga_source.dart';
import '../recents/row_swipe_actions.dart';
import '../settings/widgets/settings_icon.dart';
import '../settings/widgets/settings_group.dart' show SettingsMetrics;
import 'global_search_model.dart';
import 'search_preferences.dart';
import 'search_widgets.dart';
import '../../design/widgets/bottom_inset.dart';
import '../../l10n/l10n.dart';

/// The manga search before a search (iOS `SearchTabView`): the scope capsules ([header]) as the list's first row,
/// which sources take part, and the recent searches. A submitted query opens the global search results page
/// ([onSearch]).
class SearchTabView extends ConsumerWidget {
  const SearchTabView({super.key, required this.onSearch, this.header});

  final ValueChanged<String> onSearch;

  /// The scope capsules while more than one mode is on (iOS `SearchScopeChips` in the list's first section).
  final Widget? header;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final sources = ref.watch(browseSourcesProvider);
    final preferences = ref.watch(searchPreferencesProvider);
    final count = searchableSources(
      sources,
      pinned: preferences.pinned,
      hidden: preferences.hidden,
      languages: preferences.languages,
      onlyPinned: preferences.onlyPinned,
    ).length;
    final title = preferences.onlyPinned ? context.l10n.browsePinnedSources : context.l10n.browseAllEnabledSources;
    final subtitle = context.l10n.browseSourcesSearched(count);
    return ListView(
      // Measured from design-reference/ios/search: capsules 19 under the field, the sources card 44 under them.
      padding: EdgeInsets.only(top: header == null ? 20 : 19, bottom: 24).plusBottomInset(context),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      children: [
        if (header != null) ...[header!, const SizedBox(height: 44)],
        if (sources.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 60),
            // `ContentUnavailableView` with `puzzlepiece.extension` (no CupertinoIcons glyph: drawn).
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: Spacing.xxl, vertical: Spacing.xl),
              child: Column(
                children: [
                  SizedBox.square(
                    dimension: 44,
                    child: PuzzlePieceGlyph(color: palette.secondaryText, outline: true),
                  ),
                  const SizedBox(height: Spacing.m),
                  Text(context.l10n.browseNoSourcesYet, textAlign: TextAlign.center, style: IosType.title3.bold.copyWith(color: palette.onSurface)),
                  const SizedBox(height: Spacing.s),
                  Text(
                    context.l10n.browseNoSourcesYetMessage,
                    textAlign: TextAlign.center,
                    style: IosType.subheadline.copyWith(color: palette.secondaryText),
                  ),
                ],
              ),
            ),
          )
        else ...[
          InsetSection(
            // A no-break space keeps "→ Browse." together, as iOS's line breaking pushes a word down rather than
            // leave "Browse." alone on the second line.
            footer: context.l10n.browseChangeSearchedSources,
            children: [
              Semantics(
                container: true,
                label: '$title, $subtitle',
                excludeSemantics: true,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: Spacing.l, vertical: 15.5),
                  child: Row(
                    children: [
                      SettingsIcon(icon: CupertinoIcons.globe, color: palette.primary),
                      const SizedBox(width: 14.5),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(title, style: IosType.body.copyWith(color: palette.onSurface)),
                            const SizedBox(height: 2),
                            Text(subtitle, style: IosType.caption.copyWith(color: palette.secondaryText)),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          if (preferences.history.isNotEmpty) ...[
            const SizedBox(height: 35),
            InsetSection(
              header: context.l10n.browseRecentSearches,
              headerTrailing: CupertinoButton(
                padding: EdgeInsets.zero,
                minimumSize: const Size(44, 22),
                onPressed: () => ref.read(searchPreferencesProvider.notifier).clearHistory(),
                child: Text(context.l10n.browseClearShort, style: IosType.footnote.copyWith(color: palette.readableAccent(palette.background))),
              ),
              separatorIndent: Spacing.l + 29 + 14,
              children: [
                for (final recent in preferences.history.take(12))
                  RowSwipeActions(
                    key: ValueKey('recent-$recent'),
                    trailing: [
                      RowSwipeAction(
                        label: context.l10n.commonRemove,
                        icon: CupertinoIcons.trash,
                        color: CupertinoColors.destructiveRed,
                        onTap: () => ref.read(searchPreferencesProvider.notifier).removeSearch(recent),
                      ),
                    ],
                    child: ColoredBox(
                      color: palette.card(dark: context.isDark),
                      child: PressableRow(
                        onTap: () => onSearch(recent),
                        // The List's natural row height on iOS 26, as the settings rows.
                        minHeight: SettingsMetrics.rowHeight,
                        child: Row(
                          children: [
                            SizedBox(
                              width: 29,
                              child: Center(
                                child: SizedBox.square(
                                  dimension: 20,
                                  child: ClockArrowCirclepathGlyph(color: palette.onSurface),
                                ),
                              ),
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Text(recent, maxLines: 1, overflow: TextOverflow.ellipsis, style: IosType.body.copyWith(color: palette.onSurface)),
                            ),
                            // `.font(.footnote)`, `.foregroundStyle(.tertiary)`.
                            Icon(CupertinoIcons.arrow_up_left, size: 13, color: CupertinoColors.tertiaryLabel.resolveFrom(context)),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ],
      ],
    );
  }
}
