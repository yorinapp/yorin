import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/semantics.dart' show CustomSemanticsAction;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/routes.dart';
import '../../data/settings/setting_keys.dart' show IntKey;
import '../../design/haptics.dart';
import '../../design/theme.dart';
import '../../design/tokens.dart';
import '../../design/widgets/grouped_section.dart';
import '../../design/widgets/ios_type.dart';
import '../../design/widgets/palette_extras.dart';
import '../../design/widgets/search_field.dart';
import '../../design/widgets/sf_symbol.dart';
import '../../sources/manga_source.dart';
import '../../design/widgets/glass.dart';
import '../../design/widgets/yorin_nav_bar.dart';
import '../library/anchored_menu.dart';
import '../library/library_chrome.dart' show ModeChip;
import '../library/library_modes.dart';
import '../media_show/detail/media_detail_screen.dart' show pushSchedule;
import '../sources/sources_settings_screen.dart';
import '../sources/add_source_sheet.dart';
import '../../sources/js/js_sources_provider.dart';
import '../sources/install_queue.dart';
import '../sources/repositories.dart';
import '../sources/pick_list.dart' show pickLanguageText;
import '../sources/source_group_rows.dart';
import '../../domain/sources/source_language_groups.dart';
import '../../domain/sources/source_rows.dart';
import 'browse_section_header.dart';
import '../sources/repository_page.dart';
import '../sources/source_health.dart';
import '../sources/source_health_screen.dart';
import '../sources/source_sheet.dart';
import '../sources/source_widgets.dart';
import '../sources/sources_catalog.dart';
import '../sources/sources_logic.dart';
import '../sources/migration_screens.dart';
import 'browse_mode_content.dart';
import 'browse_mode_stacks.dart';
import 'extension_icons.dart';
import '../settings/browse_layout.dart' show BrowseStyle, browseStyleProvider, browseLayoutActionsProvider;
import '../settings/customize_browse_screen.dart' show CustomizeBrowseSheet;
import 'modern_browse.dart';
import 'browse_accent.dart';
import 'browse_options.dart';
import '../../sources/media/media_providers.dart' show installedMediaSourcesProvider;
import 'media_browse_sources.dart' show MediaSourceItem, browseMediaSourcesProvider;
import 'browse_prefs.dart';
import 'source_browse_choices.dart';
import 'source_sections.dart';
import 'browse_sources_empty.dart';
import 'source_settings_page.dart';
import 'swipe_actions.dart';
import 'local_extensions_paused.dart';
import '../settings/widgets/settings_icon.dart' show PuzzlePieceGlyph;
import '../search/global_search_screen.dart' show NsfwBadge, nsfwSourceIdsProvider;
import '../../sources/runtime/suwayomi/suwayomi_client.dart' show SuwayomiSource;
import '../../design/widgets/yorin_alert.dart';
import '../../design/widgets/yorin_page_route.dart';
import '../../l10n/l10n.dart';

/// The Browse tab (iOS `BrowseScreen` and `BrowseSourcesView`). Manga: a search field over the installed sources
/// (Last used, Pinned, by language), then Get more from your repositories, with a floating Add. The other modes
/// show what their features register in [browseModeContentProvider].
class SourcesScreen extends ConsumerStatefulWidget {
  const SourcesScreen({super.key});

  @override
  ConsumerState<SourcesScreen> createState() => _SourcesScreenState();
}

class _SourcesScreenState extends ConsumerState<SourcesScreen> {
  final _query = TextEditingController();
  final _getMoreKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    // iOS `BrowseStyleStore.recordVisit`: once per launch, for the one-time Try Modern hint.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref.read(browseHintProvider.notifier).recordVisit();
      // iOS `.task { await ExtensionIcons.refreshOnce(...) }` on Browse › Sources and Modern manga Browse.
      ExtensionIcons.refreshOnce(ref).ignore();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final router = GoRouter.maybeOf(context);
    if (router != null) BrowseModeStacks.instance.attach(router);
  }

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  void _push(Widget page) => Navigator.of(context).push(YorinPageRoute<void>(builder: (_) => page));

  /// iOS `BrowseOptionsMenu`: the Browse style picker, Customize Browse, then Manage sources, Migration (manga) and
  /// Source health.
  List<MenuEntry> _optionsEntries({bool modernMedia = false}) {
    final problems = ref.read(sourceHealthProvider).problemCount;
    final mode = ref.read(modeProvider).mode;
    final style = ref.read(browseStyleProvider);
    // iOS `ModernMediaBrowse`'s menu: Manage sources, then Schedule in Anime; no Migration or Source health.
    if (modernMedia) {
      return [
        ..._styleEntries(style),
        MenuAction(label: context.l10n.browseMenuCustomize, icon: CupertinoIcons.slider_horizontal_3, onTap: () => CustomizeBrowseSheet.show(context, mode)),
        MenuAction(label: context.l10n.browseMenuManageSources, icon: CupertinoIcons.slider_horizontal_3, onTap: () => _push(SourcesSettingsScreen(jump: sourcesTabOf(mode)))),
        if (mode == LibraryMode.anime)
          MenuAction(label: context.l10n.browseMenuSchedule, icon: CupertinoIcons.calendar, onTap: () => pushSchedule(context)),
      ];
    }
    return [
      ..._styleEntries(style),
      MenuAction(
        label: context.l10n.browseMenuCustomize,
        icon: CupertinoIcons.slider_horizontal_3,
        onTap: () => CustomizeBrowseSheet.show(context, mode),
      ),
      MenuAction(label: context.l10n.browseMenuManageSources, icon: CupertinoIcons.slider_horizontal_3, onTap: () => _push(SourcesSettingsScreen(jump: sourcesTabOf(mode)))),
      if (mode == LibraryMode.manga)
        MenuAction(label: context.l10n.browseMenuMigration, icon: CupertinoIcons.arrow_right_arrow_left, onTap: () => _push(const MigrationSourcesScreen())),
      MenuAction(
        label: problems > 0 ? context.l10n.browseMenuSourceHealthCount(problems) : context.l10n.browseMenuSourceHealth,
        icon: stethoscopeIcon,
        symbol: 'stethoscope',
        onTap: () => _push(const SourceHealthScreen()),
      ),
    ];
  }

  List<MenuEntry> _styleEntries(BrowseStyle style) {
    return [
      // iOS: an inline style `Picker` in a `Section`; on device the menu shows only the two items with a checkmark (no
      // section title), then a separator.
      for (final s in BrowseStyle.values)
        MenuAction(
          label: s.title,
          icon: s == BrowseStyle.modern ? CupertinoIcons.square_grid_2x2 : CupertinoIcons.list_bullet,
          symbol: s == BrowseStyle.modern ? 'square.grid.3x1.below.line.grid.1x2' : 'list.bullet',
          selected: s == style,
          onTap: () {
            HapticFeedback.selectionClick();
            ref.read(browseLayoutActionsProvider).setStyle(s);
          },
        ),
      const MenuDivider(),
    ];
  }

  /// The ellipsis button of the bar (`ellipsis.circle` in the accent, on a glass circle).
  /// The options button's own context anchors its menu. (A Builder around it would not be a glass item, and the
  /// bar would put a second glass pill behind it.)
  final _optionsKey = GlobalKey();

  Widget _optionsButton({bool modernMedia = false}) => GlassIconButton(
        key: _optionsKey,
        icon: CupertinoIcons.ellipsis_circle,
        iconSize: 22,
        color: context.palette.readableAccent(context.palette.background),
        semanticLabel: context.l10n.browseOptionsLabel,
        onPressed: () => showYorinMenu(_optionsKey.currentContext ?? context, _optionsEntries(modernMedia: modernMedia), alignEnd: true),
      );

  /// Modern Browse's Extensions button (`puzzlepiece.extension`): Settings › Sources, opened on the mode (iOS
  /// `.extensions(ExtensionsTab(mode))`).
  Widget _extensionsButton(LibraryMode mode) {
    final color = context.palette.readableAccent(context.palette.background);
    return Semantics(
      button: true,
      label: context.l10n.browseExtensionsLabel,
      identifier: 'browse-extensions',
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => _push(SourcesSettingsScreen(jump: sourcesTabOf(mode))),
        child: SizedBox.square(
          dimension: NavBarMetrics.button,
          child: Center(child: SizedBox.square(dimension: 21, child: PuzzlePieceGlyph(color: color, outline: true))),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final modeState = ref.watch(modeProvider);
    final mode = modeState.mode;
    // "Show every type as tabs": a kind chip changes only the kind the source list shows (iOS
    // `BrowseSourcesView.kind`); the page around it (Modern, Discover | Sources, the options, the accent) stays in the
    // app's mode.
    final kind = ref.watch(browseKindProvider) ?? mode;
    // iOS `ModePathStore`: a mode switch opens the new mode's own Browse stack (this root the first time).
    ref.listen(modeProvider.select((s) => s.mode), (previous, next) {
      if (previous == null || previous == next) return;
      ref.read(browseKindProvider.notifier).set(null);
      final shell = StatefulNavigationShell.maybeOf(context);
      BrowseModeStacks.instance.modeChanged(
        from: previous,
        to: next,
        browseShown: shell == null || shell.currentIndex == BrowseModeStacks.branch,
      );
    });
    final contents = ref.watch(browseModeContentProvider);
    final content = contents[mode];
    final isManga = mode == LibraryMode.manga;
    final modern = ref.watch(browseStyleProvider) == BrowseStyle.modern;
    final segmentKey = modern ? BrowseKeys.modernSegment : BrowseKeys.traditionalSegment;
    final segment = ref.watch(intSettingProvider(segmentKey));
    // iOS `BrowseScreen`: Modern has Discover | Sources on top in every mode (Discover first); Traditional has it in
    // the modes with a Discover page (Manga is the source list alone).
    final discover = content?.discover;
    final hasSegment = modern || (!isManga && discover != null && content?.sources != null);
    final showsDiscover = hasSegment ? segment == 0 : (!isManga && content?.sources == null && discover != null);
    // Discover draws the Modern page (manga from its sources, the others from their sections); a mode that gave no
    // sections keeps its Discover page under the pinned strip.
    final modernPage = modern && showsDiscover && (isManga || content?.modernSection != null);
    final listing = !showsDiscover;
    // The floating Add sits on every source list (iOS `BrowseSourcesView.addButton`), hidden by the first-run card.
    final emptyShown = ref.watch(browseEmptyShownProvider) > 0;
    final showAdd = listing && !emptyShown;
    final hint = !modern && ref.watch(browseHintProvider.select((h) => h.shows));
    final bottom = MediaQuery.paddingOf(context).bottom;
    final leading = modeState.switchable ? const GlassToolbarGroup(padding: EdgeInsets.zero, children: [ModeChip()]) : null;

    final Widget page;
    if (!modern && isManga && kind == LibraryMode.manga) {
      // Traditional Manga: the list scrolls under the large-title bar (iOS `BrowseSourcesView` as the page).
      page = _MangaSources(
        query: _query,
        onQuery: () => setState(() {}),
        getMoreKey: _getMoreKey,
        push: _push,
        bar: YorinSliverNavigationBar(largeTitle: Text(context.l10n.browseTitle), leading: leading, trailing: _optionsButton()),
      );
    } else {
      final Widget trailing;
      if (modernPage) {
        // Two toolbar items side by side share one glass capsule on iOS 26.
        trailing = GlassToolbarGroup(children: [_extensionsButton(mode), _optionsIcon(modernMedia: !isManga)]);
      } else if (!modern && mode == LibraryMode.anime && discover != null && showsDiscover) {
        trailing = GlassToolbarGroup(children: [_scheduleIcon(), _optionsIcon()]);
      } else if (mode == LibraryMode.novels && showsDiscover) {
        // iOS `NovelBrowseView.extensionsButton`: Traditional adds the options next to it, Modern shows it alone.
        trailing = modern
            ? GlassToolbarGroup(children: [_extensionsButton(mode)])
            : GlassToolbarGroup(children: [_extensionsButton(mode), _optionsIcon()]);
      } else {
        trailing = _optionsButton();
      }
      final Widget body;
      if (modernPage) {
        body = BrowseAccent(mode: mode, child: ModernBrowse(key: ValueKey(mode), mode: mode, content: content));
      } else if (showsDiscover && discover != null) {
        body = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // iOS Modern Books is `NovelBrowseView` alone, with no pinned strip.
            if (modern && content?.modernSection == null && mode != LibraryMode.novels) ModernPinnedStrip(mode: mode, content: content),
            Expanded(child: discover(context)),
          ],
        );
      } else {
        body = _kindList(kind, contents[kind]);
      }
      page = _BrowseFrame(
        leading: leading,
        trailing: trailing,
        segment: hasSegment ? _BrowseSegment(segmentKey: segmentKey, selected: segment == 0 ? 0 : 1) : null,
        body: body,
      );
    }
    return CupertinoPageScaffold(
      backgroundColor: palette.background,
      child: Stack(
        children: [
          Positioned.fill(child: page),
          if (showAdd || hint)
            Positioned(
              left: 0,
              right: 0,
              bottom: bottom + 10,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (showAdd)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: Spacing.l),
                      child: Align(
                        alignment: Alignment.centerRight,
                        child: _AddButton(onPressed: () => showAddSourceSheet(context)),
                      ),
                    ),
                  if (showAdd && hint) const SizedBox(height: 10),
                  if (hint) const _ModernHint(),
                ],
              ),
            ),
        ],
      ),
    );
  }

  /// The source list of [kind] (a kind chip may pick another than the page's mode): Manga's own, the others' from
  /// their features, with the search field over Books'; the first-run card when a kind registered nothing.
  Widget _kindList(LibraryMode kind, BrowseModeContent? content) {
    if (kind == LibraryMode.manga) {
      return _MangaSources(query: _query, onQuery: () => setState(() {}), getMoreKey: _getMoreKey, push: _push);
    }
    final sources = content?.sources;
    if (sources == null) return BrowseSourcesEmpty(mode: kind, onAdd: (link) => showAddSourceSheet(context, link: link));
    // Every media kind's list is `BrowseSourcesList`, with the search field, the kind chips and Get more.
    return sources(context);
  }

  /// A bar icon inside a shared glass capsule (no glass of its own).
  Widget _barIcon({Key? key, required Widget icon, required String label, String? identifier, required VoidCallback onTap}) => Semantics(
        key: key,
        button: true,
        label: label,
        identifier: identifier,
        excludeSemantics: true,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: SizedBox.square(dimension: NavBarMetrics.button, child: Center(child: icon)),
        ),
      );

  /// The options button inside a capsule with another item.
  Widget _optionsIcon({bool modernMedia = false}) => _barIcon(
        key: _optionsKey,
        icon: Icon(CupertinoIcons.ellipsis_circle, size: 22, color: context.palette.readableAccent(context.palette.background)),
        label: context.l10n.browseOptionsLabel,
        onTap: () => showYorinMenu(_optionsKey.currentContext ?? context, _optionsEntries(modernMedia: modernMedia), alignEnd: true),
      );

  /// Anime Discover's Schedule button (`calendar`).
  Widget _scheduleIcon() => _barIcon(
        icon: Icon(CupertinoIcons.calendar, size: 20, color: context.palette.readableAccent(context.palette.background)),
        label: context.l10n.browseMenuSchedule,
        identifier: 'discover.schedule',
        onTap: () => pushSchedule(context),
      );
}

/// The kind Browse shows when a chip of "Show every type as tabs" picked one; null follows the app's mode.
class BrowseKindNotifier extends Notifier<LibraryMode?> {
  @override
  LibraryMode? build() => null;

  void set(LibraryMode? mode) => state = mode;
}

final browseKindProvider = NotifierProvider<BrowseKindNotifier, LibraryMode?>(BrowseKindNotifier.new);

/// iOS `BrowseSourcesView.kindChips`: with "Show every type as tabs" on, the modes that are on as chips over the
/// source list, switching the kind inside Browse only.
class BrowseKindChips extends ConsumerWidget {
  const BrowseKindChips({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(boolPrefProvider(BrowseKeys.everyTypeAsTabs))) return const SizedBox.shrink();
    final modeState = ref.watch(modeProvider);
    final current = ref.watch(browseKindProvider) ?? modeState.mode;
    final palette = context.palette;
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: Spacing.l),
        child: Row(
          children: [
            for (final item in modeState.visible) ...[
              Semantics(
                button: true,
                selected: item == current,
                label: item.title,
                excludeSemantics: true,
                child: GestureDetector(
                  onTap: () {
                    HapticFeedback.selectionClick();
                    ref.read(browseKindProvider.notifier).set(item == modeState.mode ? null : item);
                  },
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    constraints: const BoxConstraints(minHeight: 36),
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    alignment: Alignment.center,
                    decoration: ShapeDecoration(
                      color: item == current ? palette.onSurface : palette.onSurface.withValues(alpha: 0.08),
                      shape: const StadiumBorder(),
                    ),
                    child: Text(
                      item.title,
                      style: IosType.footnote.copyWith(
                        fontWeight: item == current ? FontWeight.w600 : FontWeight.w500,
                        color: item == current ? palette.background : palette.onSurface,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 6),
            ],
          ],
        ),
      ),
    );
  }
}

/// The updates strip, the install failures with Dismiss, and the run in progress (iOS `updatesStrip` and
/// `installing`), shared by every kind's source list.
class _QueueStatus extends ConsumerWidget {
  const _QueueStatus({required this.updates});
  final List<CatalogEntry> updates;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final queue = ref.watch(installQueueProvider);
    final installing = [for (final e in queue.items) if (queue.stateOf(e.id).isActive) e];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (updates.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(Spacing.l, 0, Spacing.l, 8),
            child: SourcesUpdatesStrip(
              names: [for (final e in updates) e.name],
              icons: [for (final e in updates) (e.name, e.iconUrl)],
              onUpdateAll: () => ref.read(installQueueProvider.notifier).enqueue(updates),
            ),
          ),
        if (queue.failures.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(32, 4, 32, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final failure in queue.failures)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(CupertinoIcons.exclamationmark_triangle, size: 14, color: CupertinoColors.systemRed),
                        const SizedBox(width: 6),
                        Expanded(child: Text(failure.value, style: IosType.footnote.copyWith(color: CupertinoColors.systemRed))),
                      ],
                    ),
                  ),
                GestureDetector(
                  onTap: ref.read(installQueueProvider.notifier).dismissFailures,
                  child: Text(context.l10n.browseDismiss, style: IosType.footnote.semibold.copyWith(color: palette.readableAccent(palette.background))),
                ),
              ],
            ),
          ),
        // The run in progress: one line each, on the page (no card), with its own progress.
        for (final e in installing)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 6),
            child: Row(
              children: [
                SourceIconView(name: e.name, size: 36, url: e.iconUrl),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(e.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: IosType.subheadline.semibold.copyWith(color: palette.onSurface)),
                ),
                SourceGetControl(state: queue.stateOf(e.id), onPressed: () {}),
              ],
            ),
          ),
      ],
    );
  }
}

/// Anime and Movies & TV Browse › Sources (iOS `BrowseSourcesView` for a media kind): the search field and view
/// options as the list's first row, the kind chips, updates and installs, the mode's own sections ([children]: its
/// sources, servers, shared folders and add-ons), "No installed sources match", then Get more from your
/// repositories; pull to refresh, and the first-run card when nothing is installed or offered.
class BrowseSourcesList extends ConsumerWidget {
  const BrowseSourcesList({
    super.key,
    required this.mode,
    required this.children,
    this.hasExtras = false,
    this.extrasLoaded = true,
    this.extrasMatch = false,
    this.items,
    this.loaded,
  });

  /// The kind's installed sources; null reads the mode's media sources ([browseMediaSourcesProvider]). Books passes
  /// its plugins shown in Browse.
  final List<MediaSourceItem>? items;

  /// Whether [items] have loaded; null follows the installed media sources.
  final bool? loaded;
  final LibraryMode mode;
  final List<Widget> children;

  /// Whether an add-on or plugin repository listed in [children] matches the search field (iOS
  /// `BrowseSourcesView.addons`): "No installed sources match" shows only when neither a source nor one of them does.
  final bool extrasMatch;

  /// Whether the mode has add-ons or servers to list besides its sources (the first-run card waits for none).
  final bool hasExtras;

  /// Whether the add-ons and servers behind [hasExtras] have loaded (iOS `SourcesPageModel.load` awaits
  /// `app.media.stremio.start()` before it decides the page is empty).
  final bool extrasLoaded;

  SourcesTab get _tab => sourcesTabOf(mode);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final query = ref.watch(browseSourcesQueryProvider);
    final List<MediaSourceItem> sources = items ?? ref.watch(browseMediaSourcesProvider(mode));
    final hidden = ref.watch(hiddenSourcesProvider);
    final matching = [for (final s in sources) if (!hidden.contains('${s.id}') && browseSourcesMatch(query, s.name)) s];
    final catalog = ref.watch(catalogProvider);
    final options = ref.watch(browseOptionsProvider);
    final cards = options.showGetMore
        // iOS: Get more offers only sources in the enabled languages, in every kind.
        ? SourcesLogic.getMore(
            catalog,
            repos: ref.watch(repoItemsProvider),
            tab: _tab,
            languages: ref.watch(filterLanguagesProvider),
            query: query,
          )
        : const <GetMoreCard>[];
    final updates = [for (final e in ref.watch(uniqueCatalogProvider)) if (e.installed && e.hasUpdate && e.tabs.contains(_tab)) e];
    // A card lists what its own repository offers (one entry per repository and id).
    final byRepoId = {for (final e in catalog) '${e.repository}|${e.id}': e};
    final loaded = (this.loaded ?? ref.watch(installedMediaSourcesProvider).hasValue) && extrasLoaded;
    final empty = sources.isEmpty && !hasExtras && query.isEmpty && cards.isEmpty;
    void push(Widget page) => Navigator.of(context).push(YorinPageRoute<void>(builder: (_) => page));
    if (empty && !loaded) return const Center(child: CupertinoActivityIndicator());
    if (empty) return BrowseSourcesEmpty(mode: mode, onAdd: (link) => showAddSourceSheet(context, link: link));
    return CustomScrollView(
      // iOS `.scrollDismissesKeyboard(.interactively)`.
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      slivers: [
        CupertinoSliverRefreshControl(onRefresh: () async {
          Haptics.play(HapticEvent.press);
          if (items == null) ref.invalidate(installedMediaSourcesProvider);
          await ref.read(sourceRepositoriesProvider).refresh();
        }),
        SliverToBoxAdapter(
          child: Padding(
            // iOS: the field's top 246 pt, 46 under Discover | Sources (measured on the simulator, 17 Dec).
            // The rows under it stay where they were (they already matched).
            padding: const EdgeInsets.only(top: 34, bottom: 9 + Spacing.l),
            child: _SourcesControls(mode: mode),
          ),
        ),
        const SliverToBoxAdapter(child: BrowseKindChips()),
        // iOS: Manga and Anime list the extensions that run on this device, with the banner while they are paused.
        if (mode == LibraryMode.anime && ref.watch(localExtensionsPauseProvider).paused)
          SliverToBoxAdapter(
            child: LocalExtensionsPausedBanner(onSettings: () => push(SourcesSettingsScreen(jump: sourcesTabOf(LibraryMode.manga)))),
          ),
        SliverToBoxAdapter(child: _QueueStatus(updates: updates)),
        SliverToBoxAdapter(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children)),
        if (matching.isEmpty && !extrasMatch && query.isNotEmpty)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.all(Spacing.xl),
              child: Text(
                context.l10n.browseNoSourcesMatch(query),
                textAlign: TextAlign.center,
                style: IosType.subheadline.copyWith(color: palette.secondaryText),
              ),
            ),
          ),
        if (cards.isNotEmpty) ...[
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(Spacing.xl, Spacing.s, Spacing.xl, Spacing.m),
              child: Semantics(
                header: true,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(context.l10n.browseGetMoreTitle, style: IosType.title2.bold.copyWith(color: palette.onSurface)),
                    Text(context.l10n.browseGetMoreSubtitle(mode.title), style: IosType.subheadline.copyWith(color: palette.secondaryText)),
                  ],
                ),
              ),
            ),
          ),
          for (var i = 0; i < cards.length; i++)
            SliverToBoxAdapter(
              child: GetMoreCardView(
                card: cards[i],
                first: i == 0,
                items: [for (final id in cards[i].ids) ?byRepoId['${cards[i].url}|$id']],
                onOpen: () => push(RepositoryPage(url: cards[i].url, tab: _tab)),
              ),
            ),
        ],
        SliverPadding(padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom + 110)),
      ],
    );
  }
}

class _AddButton extends StatelessWidget {
  const _AddButton({required this.onPressed});
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Semantics(
      button: true,
      label: context.l10n.browseAdd,
      excludeSemantics: true,
      child: GestureDetector(
        onTap: onPressed,
        child: Container(
          height: 52,
          padding: const EdgeInsets.symmetric(horizontal: 20),
          decoration: ShapeDecoration(
            color: palette.primary,
            shape: const StadiumBorder(),
            // SwiftUI `.shadow(color: .black.opacity(0.25), radius: 10, y: 4)`.
            shadows: [BoxShadow(color: const Color(0xFF000000).withValues(alpha: 0.25), blurRadius: 20, offset: const Offset(0, 4))],
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(CupertinoIcons.add, size: 19, weight: 700, color: palette.onPrimary),
              const SizedBox(width: 8),
              Text(context.l10n.browseAdd, style: IosType.body.bold.copyWith(color: palette.onPrimary)),
            ],
          ),
        ),
      ),
    );
  }
}

/// The one-time "Try the new Browse" card over the tab bar on Traditional (iOS `ModernBrowseHint`).
class _ModernHint extends ConsumerStatefulWidget {
  const _ModernHint();

  @override
  ConsumerState<_ModernHint> createState() => _ModernHintState();
}

class _ModernHintState extends ConsumerState<_ModernHint> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ref.read(browseHintProvider.notifier).shown();
    });
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(20),
          boxShadow: [BoxShadow(color: const Color(0xFF000000).withValues(alpha: 0.12), blurRadius: 28, offset: const Offset(0, 6))],
        ),
        child: LiquidGlass(
          shape: RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(20)),
          shadow: false,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                // iOS `Image(systemName: "sparkles.rectangle.stack.fill").font(.title2)`.
                ExcludeSemantics(
                  child: SfSymbol(
                    'sparkles.rectangle.stack.fill',
                    size: 22,
                    color: palette.primary,
                    fallback: CupertinoIcons.rectangle_stack_fill,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(context.l10n.browseTryNewTitle, style: IosType.subheadline.semibold.copyWith(color: palette.onSurface)),
                      const SizedBox(height: 2),
                      Text(
                        context.l10n.browseTryNewMessage,
                        style: IosType.caption.copyWith(color: palette.secondaryText),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 4),
                // iOS `.buttonStyle(.borderedProminent)` with `.buttonBorderShape(.capsule)`: a filled capsule that
                // dims while pressed.
                CupertinoButton(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                  minimumSize: Size.zero,
                  color: palette.primary,
                  borderRadius: BorderRadius.circular(999),
                  onPressed: () {
                    HapticFeedback.selectionClick();
                    ref.read(browseLayoutActionsProvider).setStyle(BrowseStyle.modern);
                  },
                  child: Text(context.l10n.browseTry, style: IosType.subheadline.semibold.copyWith(color: palette.onPrimary)),
                ),
                const SizedBox(width: 12),
                Semantics(
                  button: true,
                  label: context.l10n.browseNotNow,
                  excludeSemantics: true,
                  child: GestureDetector(
                    onTap: ref.read(browseHintProvider.notifier).dismiss,
                    child: Container(
                      width: 28,
                      height: 28,
                      decoration: BoxDecoration(color: palette.onSurface.withValues(alpha: 0.06), shape: BoxShape.circle),
                      child: Icon(CupertinoIcons.xmark, size: 12, weight: 700, color: palette.secondaryText),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Browse around Discover, Modern and the other modes' source lists (iOS `BrowseScreen`'s VStack under the
/// navigation bar): the bar with the mode chip and the buttons, the large title "Browse" that collapses into the bar
/// as the content scrolls, Discover | Sources fixed under it, then the content, which never scrolls under the
/// control. The large title is the outer part of a [NestedScrollView], so any content that scrolls with the primary
/// controller collapses it.
class _BrowseFrame extends StatefulWidget {
  const _BrowseFrame({this.leading, required this.trailing, this.segment, required this.body});
  final Widget? leading;
  final Widget trailing;
  final Widget? segment;
  final Widget body;

  @override
  State<_BrowseFrame> createState() => _BrowseFrameState();
}

class _BrowseFrameState extends State<_BrowseFrame> {
  bool _collapsed = false;

  bool _onScroll(ScrollNotification notification) {
    if (notification.depth != 0) return false;
    final collapsed = notification.metrics.pixels >= NavBarMetrics.largeTitleHeight - 8;
    if (collapsed != _collapsed) setState(() => _collapsed = collapsed);
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final top = MediaQuery.paddingOf(context).top;
    final textTheme = CupertinoTheme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: top + NavBarMetrics.height,
          child: Padding(
            // The buttons sit at the top of the bar, as on the Library and Manga Browse bars (iOS: 44 pt glass
            // buttons right under the status bar), not centred in its 54 pt.
            padding: EdgeInsets.fromLTRB(
              NavBarMetrics.edge,
              top,
              NavBarMetrics.edge,
              NavBarMetrics.height - NavBarMetrics.button,
            ),
            child: Stack(
              alignment: Alignment.center,
              children: [
                // The inline title once the large one has scrolled away.
                AnimatedOpacity(
                  opacity: _collapsed ? 1 : 0,
                  duration: const Duration(milliseconds: 180),
                  child: ExcludeSemantics(
                    excluding: !_collapsed,
                    child: Text(context.l10n.browseTitle, style: textTheme.navTitleTextStyle.copyWith(color: palette.onSurface)),
                  ),
                ),
                Row(
                  children: [
                    if (widget.leading != null) SizedBox(height: NavBarMetrics.button, child: widget.leading),
                    const Spacer(),
                    SizedBox(height: NavBarMetrics.button, child: widget.trailing),
                  ],
                ),
              ],
            ),
          ),
        ),
        Expanded(
          child: NotificationListener<ScrollNotification>(
            onNotification: _onScroll,
            child: NestedScrollView(
              headerSliverBuilder: (context, _) => [
                SliverToBoxAdapter(
                  child: SizedBox(
                    height: NavBarMetrics.largeTitleHeight,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(NavBarMetrics.edge, NavBarMetrics.largeTitleTop, NavBarMetrics.edge, 0),
                      child: Align(
                        alignment: Alignment.topLeft,
                        child: Semantics(
                          header: true,
                          child: Text(context.l10n.browseTitle, maxLines: 1, style: textTheme.navLargeTitleTextStyle.copyWith(color: palette.onSurface)),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
              body: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ?widget.segment,
                  Expanded(child: widget.body),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// The search field and the view options button over a mode's sources (iOS `BrowseSourcesView.controls`). The
/// query goes to [browseSourcesQueryProvider], which the mode's source sections filter by.
class _SourcesControls extends ConsumerStatefulWidget {
  const _SourcesControls({required this.mode, this.controller, this.onChanged});
  final LibraryMode mode;
  final TextEditingController? controller;
  final ValueChanged<String>? onChanged;

  @override
  ConsumerState<_SourcesControls> createState() => _SourcesControlsState();
}

class _SourcesControlsState extends ConsumerState<_SourcesControls> {
  TextEditingController? _own;

  TextEditingController get _controller =>
      widget.controller ?? (_own ??= TextEditingController(text: ref.read(browseSourcesQueryProvider)));

  @override
  void dispose() {
    _own?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Padding(
        // The row sits in an inset-grouped list row: 16 points of list margin and 16 of its own.
        padding: const EdgeInsets.symmetric(horizontal: Spacing.l),
        child: SearchFieldRow(
          controller: _controller,
          placeholder: context.l10n.browseSearchModeSources(widget.mode.title),
          // iOS `BrowseSourcesView.controls`: the magnifier 12 pt in, a plain TextField's placeholder colour.
          fieldInset: 12,
          placeholderColor: CupertinoColors.placeholderText.resolveFrom(context),
          onChanged: (text) {
            ref.read(browseSourcesQueryProvider.notifier).set(text);
            widget.onChanged?.call(text);
          },
          trailing: SquareIconButton(
            icon: CupertinoIcons.slider_horizontal_3,
            label: context.l10n.browseViewOptions,
            onPressed: () => showBrowseOptionsSheet(context),
          ),
        ),
      );
}

/// Discover | Sources (iOS `BrowseScreen.segmentPicker`): 16 points each side, 8 below.
class _BrowseSegment extends ConsumerWidget {
  const _BrowseSegment({required this.segmentKey, required this.selected});
  final IntKey segmentKey;
  final int selected;

  @override
  Widget build(BuildContext context, WidgetRef ref) => Padding(
        padding: const EdgeInsets.fromLTRB(Spacing.l, 0, Spacing.l, 8),
        child: BrowseSegmentedControl(
          selected: selected,
          labels: [context.l10n.browseSegmentDiscover, context.l10n.browseSegmentSources],
          onChanged: (v) {
            HapticFeedback.selectionClick();
            ref.read(intSettingProvider(segmentKey).notifier).set(v);
          },
        ),
      );
}

/// The iOS 26 segmented control (a `Picker` with `.segmented`): a 32-point capsule track at 8% of the label colour
/// and a white (dark: raised grey) capsule thumb under the selected label.
class BrowseSegmentedControl extends StatelessWidget {
  const BrowseSegmentedControl({super.key, required this.selected, required this.labels, required this.onChanged});
  final int selected;
  final List<String> labels;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final dark = context.isDark;
    final thumb = dark ? const Color(0xFF636366) : const Color(0xFFFFFFFF);
    return Semantics(
      container: true,
      child: Container(
        height: 32,
        padding: const EdgeInsets.all(2),
        decoration: ShapeDecoration(color: palette.onSurface.withValues(alpha: dark ? 0.12 : 0.06), shape: const StadiumBorder()),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth / labels.length;
            return Stack(
              children: [
                AnimatedPositioned(
                  duration: const Duration(milliseconds: 250),
                  curve: Curves.easeOutCubic,
                  left: width * selected,
                  top: 0,
                  bottom: 0,
                  width: width,
                  child: DecoratedBox(
                    decoration: ShapeDecoration(
                      color: thumb,
                      shape: const StadiumBorder(),
                      shadows: [
                        BoxShadow(color: const Color(0xFF000000).withValues(alpha: dark ? 0 : 0.10), blurRadius: 6, offset: const Offset(0, 2)),
                      ],
                    ),
                  ),
                ),
                Row(
                  children: [
                    for (var i = 0; i < labels.length; i++)
                      Expanded(
                        child: Semantics(
                          button: true,
                          selected: i == selected,
                          label: labels[i],
                          excludeSemantics: true,
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () => onChanged(i),
                            child: Center(
                              child: Text(
                                labels[i],
                                style: TextStyle(
                                  fontSize: 13,
                                  letterSpacing: -0.08,
                                  fontWeight: i == selected ? FontWeight.w600 : FontWeight.w500,
                                  color: palette.onSurface,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// The manga source list.
class _MangaSources extends ConsumerWidget {
  const _MangaSources({
    required this.query,
    required this.onQuery,
    required this.getMoreKey,
    required this.push,
    this.bar,
  });

  /// Traditional's large-title bar with the mode chip and the options button; null inside [_BrowseFrame].
  final Widget? bar;
  final TextEditingController query;
  final VoidCallback onQuery;
  final GlobalKey getMoreKey;
  final void Function(Widget page) push;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    // iOS `app.sources`: the local source is never a row here.
    final sources = ref.watch(browseSourcesProvider);
    final options = ref.watch(browseOptionsProvider);
    final pinned = ref.watch(pinnedSourcesProvider);
    final hidden = ref.watch(hiddenSourcesProvider);
    final enabled = ref.watch(filterLanguagesProvider);
    final lastUsed = ref.watch(lastUsedSourceProvider);
    final rows = watchSourceRows<MangaSource>(
      ref.watch,
      sources,
      idOf: (s) => s.id,
      nameOf: (s) => s.name,
      langOf: (s) => s.lang,
      hidden: hidden,
      // The built-in and demo sources are never filtered by language (iOS `always`).
      always: {for (final s in sources) if (s.kind == SourceKind.builtIn || s.kind == SourceKind.demo) s.id},
    );
    final needle = query.text.trim().toLowerCase();
    final sections = makeBrowseSections<MangaSource>(
      [for (final row in rows) if (needle.isEmpty || row.name.toLowerCase().contains(needle)) row],
      pinned: pinned,
      lastUsed: lastUsed,
      options: options,
    );
    final catalog = ref.watch(catalogProvider);
    final repos = ref.watch(repoItemsProvider);
    final cards = options.showGetMore
        ? SourcesLogic.getMore(catalog, repos: repos, tab: SourcesTab.manga, languages: enabled, query: query.text)
        : const <GetMoreCard>[];
    final updates = [for (final e in ref.watch(uniqueCatalogProvider)) if (e.installed && e.hasUpdate && e.tabs.contains(SourcesTab.manga)) e];
    final loaded = ref.watch(jsExtensionsProvider).value?.loaded ?? true;
    final noMatch = sections.isEmpty && query.text.isNotEmpty;
    // iOS: pending updates play no part in the first-run card.
    final empty = sources.isEmpty && cards.isEmpty && query.text.isEmpty;
    final byRepoId = {for (final e in catalog) '${e.repository}|${e.id}': e};
    final pause = ref.watch(localExtensionsPauseProvider);
    final pausedIds = pause.paused ? pause.sourceIds : const <int>{};

    return CustomScrollView(
      // iOS `.scrollDismissesKeyboard(.interactively)`.
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      slivers: [
        ?bar,
        // iOS `.refreshable`: a press haptic, then everything again.
        CupertinoSliverRefreshControl(onRefresh: () {
          Haptics.play(HapticEvent.press);
          return ref.read(sourceRepositoriesProvider).refresh();
        }),
        if (empty && !loaded)
          const SliverFillRemaining(hasScrollBody: false, child: Center(child: CupertinoActivityIndicator()))
        else if (empty)
          SliverFillRemaining(
            hasScrollBody: false,
            child: BrowseSourcesEmpty(mode: LibraryMode.manga, onAdd: (link) => showAddSourceSheet(context, link: link)),
          )
        else ...[
          SliverToBoxAdapter(
            // iOS: the first inset-grouped row (insets top 4) right under the large title. Measured on the simulator
            // (17 Dec): the native field's top is 172 pt, 110 under the bar's top, which this padding gives.
            child: Padding(
              padding: EdgeInsets.only(top: bar == null ? 4 : 0, bottom: 27),
              child: _SourcesControls(mode: LibraryMode.manga, controller: query, onChanged: (_) => onQuery()),
            ),
          ),
          const SliverToBoxAdapter(child: BrowseKindChips()),
          if (pause.paused)
            SliverToBoxAdapter(
              child: LocalExtensionsPausedBanner(onSettings: () => push(SourcesSettingsScreen(jump: sourcesTabOf(LibraryMode.manga)))),
            ),
          SliverToBoxAdapter(child: _QueueStatus(updates: updates)),
          // iOS: "No installed sources match" whenever no section is left, even when Get more cards follow.
          if (noMatch)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.all(Spacing.xl),
                child: Text(
                  context.l10n.browseNoSourcesMatch(query.text),
                  textAlign: TextAlign.center,
                  style: IosType.subheadline.copyWith(color: palette.secondaryText),
                ),
              ),
            ),
          for (final section in sections)
            SliverToBoxAdapter(
              child: SourcesSection(
                header: section.title,
                headerTrailing: browseSectionTrailing(context, ref, section),
                separatorIndent: Spacing.l + 40 + 12,
                children: [
                  for (final row in section.rows)
                    SourceRow(
                      row: row,
                      pinned: row.isPinned(pinned),
                      onManage: () => _manage(context, row.open),
                      onUninstall: _uninstallFor(ref, row.open) == null ? null : () => _uninstall(context, ref, row.open),
                      paused: pausedIds.contains(row.openId),
                    ),
                ],
              ),
            ),
          if (sections.any((s) => s.rows.any((r) => r.members.length > 1))) const SliverToBoxAdapter(child: BrowseRowsFooter()),
          if (cards.isNotEmpty) ...[
            SliverToBoxAdapter(
              key: getMoreKey,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(Spacing.xl, Spacing.s, Spacing.xl, Spacing.m),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(context.l10n.browseGetMoreTitle, style: IosType.title2.bold.copyWith(color: palette.onSurface)),
                    Text(context.l10n.browseGetMoreMangaSubtitle, style: IosType.subheadline.copyWith(color: palette.secondaryText)),
                  ],
                ),
              ),
            ),
            for (var i = 0; i < cards.length; i++)
              SliverToBoxAdapter(
                child: GetMoreCardView(
                  card: cards[i],
                  first: i == 0,
                  items: [for (final id in cards[i].ids) ?byRepoId['${cards[i].url}|$id']],
                  onOpen: () => push(RepositoryPage(url: cards[i].url, tab: SourcesTab.manga)),
                ),
              ),
          ],
          SliverPadding(padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom + 96)),
        ],
      ],
    );
  }

  void _manage(BuildContext context, MangaSource source) =>
      showSourceSheet(context, source, onMigrate: () => push(MigrationMangaScreen(sourceId: source.id)));

  /// The extension installed on this device that [source] belongs to (a Mihon extension: iOS lists Uninstall only
  /// for extensions on the device); null for every other source.
  InstalledExtensionItem? _uninstallFor(WidgetRef ref, MangaSource source) => source.kind != SourceKind.mihon
      ? null
      : ref.read(installedExtensionsProvider).where((e) => e.sourceIds.contains(source.id)).firstOrNull;

  /// iOS: "Uninstall X?" as a confirmation dialog, "Titles in your library stay…".
  Future<void> _uninstall(BuildContext context, WidgetRef ref, MangaSource source) async {
    final extension = _uninstallFor(ref, source);
    if (extension == null) return;
    final confirmed = await showCupertinoModalPopup<bool>(
      context: context,
      builder: (sheet) => CupertinoActionSheet(
        title: Text(context.l10n.browseUninstallTitle(source.name)),
        message: Text(context.l10n.browseUninstallMessage),
        actions: [
          CupertinoActionSheetAction(isDestructiveAction: true, onPressed: () => Navigator.pop(sheet, true), child: Text(context.l10n.browseUninstall)),
        ],
        cancelButton: CupertinoActionSheetAction(onPressed: () => Navigator.pop(sheet, false), child: Text(context.l10n.commonCancel)),
      ),
    );
    if (confirmed == true && context.mounted) await removeExtension(context, ProviderScope.containerOf(context, listen: false), extension);
  }
}

class GetMoreCardView extends ConsumerWidget {
  const GetMoreCardView({super.key, required this.card, required this.first, required this.items, required this.onOpen});
  final GetMoreCard card;
  final bool first;
  final List<CatalogEntry> items;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final queue = ref.watch(installQueueProvider);
    final accent = palette.readableAccent(palette.background);
    final byId = {for (final e in items) e.id: e};
    final groups = [
      for (final ids in card.groups)
        if ([for (final id in ids) ?byId[id]] case final group when group.isNotEmpty) group,
    ];
    final head = Row(
      children: [
        SourceIconView(name: card.name, size: 36),
        const SizedBox(width: Spacing.m),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(card.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: IosType.subheadline.bold.copyWith(color: palette.onSurface)),
              Text(
                SourcesLogic.cardLine(card.groups.length, card.languages),
                // iOS: two lines only in the first, expanded card's header; one in the collapsed cards.
                maxLines: first ? 2 : 1,
                overflow: TextOverflow.ellipsis,
                style: IosType.caption.copyWith(color: palette.secondaryText),
              ),
            ],
          ),
        ),
        if (first)
          Semantics(
            button: true,
            label: context.l10n.browseInstallAllFrom(groups.length, card.name),
            excludeSemantics: true,
            child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => installAllVerified(ref, items),
            child: Padding(
              padding: const EdgeInsets.only(left: Spacing.s),
              child: SizedBox(
                height: 44,
                child: Center(child: Text(context.l10n.browseInstallAll, style: IosType.footnote.bold.copyWith(color: accent))),
              ),
            ),
          ),
          )
        else
          Icon(CupertinoIcons.chevron_right, size: 14, color: palette.secondaryText),
      ],
    );
    return GroupedSection(
      separatorIndent: Spacing.l + 36 + Spacing.m,
      children: [
        PressableRow(
          padding: const EdgeInsets.symmetric(horizontal: Spacing.l, vertical: Spacing.s),
          onTap: first ? null : onOpen,
          child: head,
        ),
        if (first) ...[
          for (final group in groups.take(SourcesLogic.cardPreview))
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: Spacing.l, vertical: 6),
              child: Row(
                children: [
                  // iOS `.opacity(0.9)` on an available row's icon.
                  Opacity(opacity: 0.9, child: SourceIconView(name: group.first.name, lang: group.first.lang, size: 36, url: group.first.iconUrl)),
                  const SizedBox(width: Spacing.m),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          SourceLanguageGroups.strippedName(group.first.name, group.first.lang),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: IosType.body.copyWith(color: palette.onSurface),
                        ),
                        Text(
                          pickLanguageText(context, [for (final e in group) e.lang], named: 1) +
                              (group.first.unverified ? ' · ${context.l10n.browseUnverifiedRepo}' : ''),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: IosType.caption.copyWith(color: group.first.unverified ? CupertinoColors.systemOrange : palette.secondaryText),
                        ),
                      ],
                    ),
                  ),
                  SourceGetControl(
                    state: group.map((e) => queue.stateOf(e.id)).where((s) => s.isActive).firstOrNull ?? queue.stateOf(group.first.id),
                    // One extension serves every language of a source: the first brings them all.
                    onPressed: () => group.first.mihon != null ? installChecked(context, ref, group.first) : installAllVerified(ref, group),
                  ),
                ],
              ),
            ),
          if (groups.length > SourcesLogic.cardPreview)
            PressableRow(
              onTap: onOpen,
              child: Center(child: Text(context.l10n.browseShowAll(groups.length), style: IosType.subheadline.semibold.copyWith(color: accent))),
            ),
        ],
      ],
    );
  }
}

/// iOS `BrowseSourcesView.install`: a source from a repository Yorin doesn't check asks first.
Future<void> installChecked(BuildContext context, WidgetRef ref, CatalogEntry item) async {
  if (item.unverified) {
    final install = await showCupertinoDialog<bool>(
      context: context,
      builder: (dialog) => YorinAlertDialog(
        title: Text(context.l10n.browseInstallUnverifiedTitle),
        content: Text(context.l10n.browseInstallUnverifiedMessage),
        actions: [
          CupertinoDialogAction(onPressed: () => Navigator.pop(dialog, true), child: Text(context.l10n.browseInstall)),
          CupertinoDialogAction(isDefaultAction: true, onPressed: () => Navigator.pop(dialog, false), child: Text(context.l10n.commonCancel)),
        ],
      ),
    );
    if (install != true) return;
  }
  ref.read(installQueueProvider.notifier).enqueue([item]);
}

/// iOS `installAll`: sources of a repo Yorin does not check are left to be installed one by one, with a warning
/// haptic.
void installAllVerified(WidgetRef ref, List<CatalogEntry> items) {
  final packages = <String>{};
  ref.read(installQueueProvider.notifier).enqueue([
    for (final i in items)
      if (!i.unverified && (i.mihon == null || packages.add(i.pkg))) i,
  ]);
  if (items.any((i) => i.unverified)) Haptics.play(HapticEvent.warning);
}

/// One source (iOS `BrowseSourceRow`): its icon with the health dot, name, "English · JS", the pin and the Latest
/// pill. Tap opens Popular; a long press opens Pin, Details and remove…, Uninstall and Settings; a swipe from the
/// trailing edge shows Pin, Hide and Uninstall.
class SourceRow extends ConsumerWidget {
  const SourceRow({super.key, required this.row, this.pinned = false, this.onManage, this.onUninstall, this.paused = false});
  final SourceGroupRow<MangaSource> row;

  /// What the row opens.
  MangaSource get source => row.open;
  final bool pinned;
  final VoidCallback? onManage;

  /// An extension on this device waiting for its runtime: dimmed, "Paused" instead of Latest, and not opened.
  final bool paused;

  /// Uninstalls the extension on this device the source belongs to; null for every other source.
  final VoidCallback? onUninstall;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final dot = ref.watch(sourceHealthStatusProvider(source.id)).dot;
    final icon = ref.watch(sourceIconsProvider)[source.id];
    final prefs = ref.read(sourcePrefsProvider);
    void togglePin() => prefs.setKeysPinned(row.keys, !pinned);
    void hide() => prefs.setKeysHidden(row.keys, true);
    final subtitle = [
      languageLine(context, [for (final m in row.members) m.lang]),
      if (row.ambiguous) ?rowRuntimeLabel(source.kind),
    ].join(' · ');
    // iOS `SourceTitle`: the 18+ badge after an adult source's name.
    final nsfw = ref.watch(nsfwSourceIdsProvider).contains(source.id) || (source is SuwayomiSource && (source as SuwayomiSource).isNsfw);
    final latest = source.supportsLatest && !paused;
    final content = Padding(
      padding: const EdgeInsets.symmetric(horizontal: Spacing.l, vertical: 6),
      child: Row(
        children: [
          Opacity(
            opacity: paused ? 0.5 : 1,
            child: SourceIconView(name: source.name, lang: source.lang, size: 40, data: icon, dot: dot),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: ExcludeSemantics(child: Opacity(
              opacity: paused ? 0.6 : 1,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(row.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: IosType.body.copyWith(color: palette.onSurface)),
                      ),
                      if (nsfw) ...[const SizedBox(width: 6), const NsfwBadge()],
                    ],
                  ),
                  const SizedBox(height: 3),
                  Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: IosType.caption.copyWith(color: secondaryLabel(context))),
                ],
              ),
            )),
          ),
          if (row.members.length > 1) ...[
            const SizedBox(width: 8),
            SourceLanguageMenu<MangaSource>(
              row: row,
              selectedId: row.openId,
              idOf: (s) => s.id,
              langOf: (s) => s.lang,
              pick: (member) => rememberSourceLanguage(ProviderScope.containerOf(context, listen: false), row.id, member.lang),
            ),
          ],
          if (pinned) ...[
            const SizedBox(width: 8),
            Icon(CupertinoIcons.pin_fill, size: 13, color: palette.primary, semanticLabel: context.l10n.browsePinned),
          ],
          if (paused) ...[
            const SizedBox(width: 8),
            const PausedLabel(),
          ] else if (latest) ...[
            const SizedBox(width: 8),
            _LatestPill(onPressed: () => context.push('${Routes.source(source.id)}?listing=latest')),
          ],
        ],
      ),
    );
    // One button to VoiceOver and UI tests, as the iOS row (a `Button`) is: its texts read as one label and a tap
    // opens the source (unless paused).
    return Semantics(
      container: true,
      button: true,
      label: [row.name, if (nsfw) '18+', subtitle, if (pinned) context.l10n.browsePinned, if (paused) context.l10n.browsePaused].join(', '),
      onTap: paused ? null : () => context.push(Routes.source(source.id)),
      customSemanticsActions: {
        if (latest)
          CustomSemanticsAction(label: context.l10n.browseLatest): () => context.push('${Routes.source(source.id)}?listing=latest'),
        CustomSemanticsAction(label: pinned ? context.l10n.browseUnpin : context.l10n.browsePin): togglePin,
        CustomSemanticsAction(label: context.l10n.browseHide): hide,
      },
      child: SwipeActionsRow(
        actions: [
          SwipeAction(label: pinned ? context.l10n.browseUnpin : context.l10n.browsePin, icon: pinned ? CupertinoIcons.pin_slash : CupertinoIcons.pin, color: palette.primary, onTap: togglePin),
          SwipeAction(label: context.l10n.browseHide, icon: CupertinoIcons.eye_slash, color: CupertinoColors.systemGrey, onTap: hide),
          if (onUninstall != null)
            SwipeAction(label: context.l10n.browseUninstall, icon: CupertinoIcons.trash, color: CupertinoColors.systemRed, onTap: onUninstall!),
        ],
        child: YorinContextMenu(
          cornerRadius: SourcesSection.radiusFor(1),
          // A paused source waits for its runtime (the banner above offers Try again).
          onTap: paused ? null : () => context.push(Routes.source(source.id)),
          entries: () => [
            ...sourceBrowseChoices(context, ref, row.keys),
            if (onManage != null) MenuAction(label: context.l10n.browseDetailsAndRemove, icon: CupertinoIcons.info_circle, onTap: onManage!),
            if (onUninstall != null) MenuAction(label: context.l10n.browseUninstall, icon: CupertinoIcons.trash, destructive: true, onTap: onUninstall!),
            MenuAction(
              label: context.l10n.browseSettings,
              icon: CupertinoIcons.gear,
              symbol: 'gearshape',
              onTap: () => Navigator.of(context).push(YorinPageRoute<void>(builder: (_) => SourceSettingsPage(source: source))),
            ),
          ],
          child: ColoredBox(color: palette.card(dark: context.isDark), child: content),
        ),
      ),
    );
  }
}

/// The Latest button of a row: caption semibold in the accent on a 14% capsule.
class _LatestPill extends StatelessWidget {
  const _LatestPill({required this.onPressed});
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return ExcludeSemantics(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onPressed,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: ShapeDecoration(color: palette.primary.withValues(alpha: 0.14), shape: const StadiumBorder()),
          child: Text(context.l10n.browseLatest, style: IosType.caption.semibold.copyWith(color: palette.readableAccent(palette.background))),
        ),
      ),
    );
  }
}

/// A source's icon (used by search results too); the first letter on a tile coloured from its name.
class SourceIcon extends StatelessWidget {
  const SourceIcon({super.key, required this.name, this.size = 36});
  final String name;
  final double size;

  @override
  Widget build(BuildContext context) => SourceIconView(name: name, size: size);
}
