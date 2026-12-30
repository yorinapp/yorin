/// The tablet Browse (the approved redesign): the sidebar, then the source list (icon, name, runtime line, pinned
/// first, a filter field), then the picked source's catalogue (Popular | Latest, search, Filters, a poster grid).
library;

import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/routes.dart';
import '../../data/db/providers.dart';
import '../../data/settings/setting_keys.dart' show BoolKey;
import '../../data/settings/setting_value.dart' show SettingKind;
import '../../data/settings/settings_providers.dart';
import '../../design/adaptive_layout.dart';
import '../../design/theme.dart';
import '../../design/tokens.dart';
import '../../design/widgets/ios_type.dart';
import '../../design/widgets/manga_grid_cell.dart';
import '../../design/widgets/states.dart';
import '../../sources/manga_source.dart';
import '../library/library_modes.dart';
import '../../data/db/media_records.dart' show MediaKind;
import '../../sources/media/media_models.dart' show MediaItem;
import '../../sources/media/media_providers.dart';
import '../../sources/media/media_source_host.dart';
import '../media_library/media_source_screen.dart' show MediaPager;
import '../media_show/detail/media_detail_screen.dart' show pushTitle;
import '../media_show/discover/discover_screen.dart' show MediaItemCaption;
import '../media_show/media_target.dart';
import '../media_show/media_widgets.dart' show MediaPosterCell;
import '../../sources/mihon/mihon_models.dart' show MihonSourceInfo;
import '../../sources/mihon/mihon_sources.dart' show mihonSourceInfosProvider;
import '../sources/source_health.dart';
import '../sources/sources_catalog.dart' show catalogProvider, repoItemsProvider;
import '../sources/source_group_rows.dart';
import '../sources/source_widgets.dart';
import '../../l10n/l10n.dart';
import 'browse_listing.dart';
import 'browse_mode_stacks.dart';
import 'browse_prefs.dart';
import 'filter_sheet.dart';
import 'media_browse_sources.dart';
import 'source_sections.dart' show languageName, sourceSubtitle;
import 'sources_screen.dart' show SourcesScreen;

/// One row of the source list.
class TabletBrowseEntry {
  const TabletBrowseEntry({required this.id, required this.name, required this.subtitle, required this.icon, required this.pinned, this.supportsLatest = false, this.ids = const [], this.menu});

  /// What the row opens.
  final int id;

  /// Every language of the source.
  final List<int> ids;
  final Widget? menu;
  final String name;
  final String subtitle;
  final Widget icon;
  final bool pinned;
  final bool supportsLatest;
}

/// The modes whose Browse is the three panes: Manga and the media modes. Books keeps its list.
bool tabletBrowseServes(LibraryMode mode) => mode != LibraryMode.novels;

/// "family · repo" for a source that came from a repository ("Aniyomi · Example repo"), else null: the installed
/// catalogue entry of an extension (by its package, or a media source's id) and the repository's name.
String? _familyRepo(WidgetRef ref, {int? mediaId, String? pkg, String? family}) {
  if (mediaId == null && pkg == null) return null;
  final entry = ref
      .watch(catalogProvider)
      .where((e) => e.installed && (mediaId != null ? e.id == 'media:$mediaId' : e.id == 'mihon:$pkg'))
      .firstOrNull;
  if (entry == null) return null;
  final repo = ref.watch(repoItemsProvider).where((r) => r.url == entry.repository).firstOrNull?.name;
  if (repo == null || repo.isEmpty) return null;
  return '${family ?? entry.runtime.label} · $repo';
}

/// The entries of [mode]'s source list for [query]: pinned first, then by name, hidden sources left out.
List<TabletBrowseEntry> tabletBrowseEntries(WidgetRef ref, LibraryMode mode, String query) {
  final pinned = ref.watch(pinnedSourcesProvider);
  final hidden = ref.watch(hiddenSourcesProvider);
  final needle = query.trim().toLowerCase();
  bool matches(String name) => needle.isEmpty || name.toLowerCase().contains(needle);
  final entries = <TabletBrowseEntry>[];
  final context = ref.context;
  if (mode == LibraryMode.manga) {
    final icons = ref.watch(sourceIconsProvider);
    final infos = {for (final i in ref.watch(mihonSourceInfosProvider).value ?? const <MihonSourceInfo>[]) i.id: i};
    for (final row in ref.watch(mangaSourceRowsProvider)) {
      if (!matches(row.name)) continue;
      final s = row.open;
      entries.add(TabletBrowseEntry(
        id: s.id,
        ids: row.ids,
        name: row.name,
        subtitle: _familyRepo(ref, pkg: infos[s.id]?.pkgName, family: infos[s.id]?.family) ??
            (row.members.length > 1 ? languageLine(context, [for (final m in row.members) m.lang]) : sourceSubtitle(s)),
        icon: SourceIconView(name: row.name, lang: s.lang, size: 40, data: icons[s.id], dot: ref.watch(sourceHealthStatusProvider(s.id)).dot),
        pinned: row.isPinned(pinned),
        menu: tileLanguageMenu<MangaSource>(context, row, id: s.id, idOf: (s) => s.id, langOf: (s) => s.lang),
      ));
    }
  } else {
    final infos = {for (final i in ref.watch(mihonSourceInfosProvider).value ?? const <MihonSourceInfo>[]) i.id: i};
    final rows = watchSourceRows<MediaSourceItem>(
      ref.watch,
      ref.watch(browseMediaSourcesProvider(mode)),
      idOf: (s) => s.id,
      nameOf: (s) => s.name,
      langOf: (s) => s.lang,
      hidden: hidden,
    );
    for (final row in rows) {
      if (!matches(row.name)) continue;
      final s = row.open;
      entries.add(TabletBrowseEntry(
        id: s.id,
        ids: row.ids,
        name: row.name,
        subtitle: (s.runtime == null ? _familyRepo(ref, mediaId: s.id) : _familyRepo(ref, pkg: infos[s.id]?.pkgName, family: infos[s.id]?.family)) ??
            [row.members.length > 1 ? languageLine(context, [for (final m in row.members) m.lang]) : languageName(s.lang), ?s.runtime].join(' · '),
        icon: SourceIconView(name: row.name, lang: s.lang, size: 40, url: s.iconUrl),
        pinned: row.isPinned(pinned),
        supportsLatest: s.supportsLatest,
        menu: tileLanguageMenu<MediaSourceItem>(context, row, id: s.id, idOf: (s) => s.id, langOf: (s) => s.lang),
      ));
    }
  }
  entries.sort((a, b) {
    if (a.pinned != b.pinned) return a.pinned ? -1 : 1;
    return a.name.toLowerCase().compareTo(b.name.toLowerCase());
  });
  return entries;
}

/// Whether the tablet Browse's sources column is open (remembered on this device).
const tabletBrowseSourcesOpenKey = BoolKey('tablet_browse_sources_open', SettingKind.bool, true, synced: false);

class TabletBrowse extends ConsumerStatefulWidget {
  const TabletBrowse({super.key});

  @override
  ConsumerState<TabletBrowse> createState() => _TabletBrowseState();
}

class _TabletBrowseState extends ConsumerState<TabletBrowse> {
  final _filter = TextEditingController();
  final _picked = <LibraryMode, int>{};

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final router = GoRouter.maybeOf(context);
    if (router != null) BrowseModeStacks.instance.attach(router);
  }

  @override
  void dispose() {
    _filter.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final mode = ref.watch(modeProvider).mode;
    final entries = tabletBrowseEntries(ref, mode, _filter.text);
    final all = tabletBrowseEntries(ref, mode, '');
    final lastUsed = ref.watch(lastUsedSourceProvider);
    // The source picked in this mode, else the one used last, else the first.
    final id = _picked[mode] ?? (all.any((e) => e.ids.contains(lastUsed)) ? lastUsed : all.firstOrNull?.id);
    final selected = all.where((e) => e.ids.contains(id)).firstOrNull;
    final pinned = [for (final e in entries) if (e.pinned) e];
    final rest = [for (final e in entries) if (!e.pinned) e];
    Widget header(String text) => Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 6),
          child: Text(text.toUpperCase(), style: IosType.caption.semibold.copyWith(color: palette.secondaryText, letterSpacing: 0.6)),
        );
    Widget row(TabletBrowseEntry e) {
      final on = e.id == selected?.id;
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => setState(() => _picked[mode] = e.id),
        child: Container(
          margin: const EdgeInsets.symmetric(horizontal: 10, vertical: 1),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          decoration: BoxDecoration(color: on ? palette.onSurface.withValues(alpha: 0.1) : null, borderRadius: BorderRadius.circular(12)),
          child: Row(
            children: [
              e.icon,
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(e.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: IosType.body.semibold.copyWith(color: palette.onSurface)),
                    Text(e.subtitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: IosType.caption.copyWith(color: palette.secondaryText)),
                  ],
                ),
              ),
              if (e.menu case final menu?) ...[const SizedBox(width: 6), menu],
            ],
          ),
        ),
      );
    }

    final open = ref.watch(boolSettingProvider(tabletBrowseSourcesOpenKey));
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    Widget toggle() => Semantics(
          button: true,
          label: open ? context.l10n.browseHideSources : context.l10n.browseShowSources,
          excludeSemantics: true,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => unawaited(ref.read(settingsStoreProvider).value?.set(tabletBrowseSourcesOpenKey, !open)),
            child: SizedBox(width: 44, height: 44, child: Icon(CupertinoIcons.sidebar_left, size: 22, color: palette.primary)),
          ),
        );
    return CupertinoPageScaffold(
      backgroundColor: palette.background,
      child: Row(
        children: [
          AnimatedContainer(
            duration: reduceMotion ? Duration.zero : const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            width: open ? AdaptiveLayout.sourceListWidth : AdaptiveLayout.sourceListCollapsedWidth,
            child: ClipRect(
              child: OverflowBox(
                alignment: Alignment.topLeft,
                minWidth: AdaptiveLayout.sourceListWidth,
                maxWidth: AdaptiveLayout.sourceListWidth,
                child: open ? SafeArea(
              right: false,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 14, 8, 0),
                    child: Row(children: [
                      Expanded(child: Text(context.l10n.browseTitle, style: IosType.largeTitle.copyWith(color: palette.onSurface))),
                      toggle(),
                    ]),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
                    child: Text(context.l10n.browseTabletSubtitle(mode.label(context.l10n)), style: IosType.footnote.copyWith(color: palette.secondaryText)),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    child: CupertinoSearchTextField(
                      controller: _filter,
                      placeholder: context.l10n.browseFilterSources,
                      autocorrect: false,
                      style: IosType.body.copyWith(color: palette.onSurface),
                      placeholderStyle: IosType.body.copyWith(color: palette.secondaryText),
                      itemColor: palette.secondaryText,
                      decoration: BoxDecoration(color: palette.onSurface.withValues(alpha: 0.08), borderRadius: BorderRadius.circular(12)),
                      onChanged: (_) => setState(() {}),
                    ),
                  ),
                  Expanded(
                    child: ListView(
                      padding: const EdgeInsets.only(bottom: 24),
                      children: [
                        if (pinned.isNotEmpty) ...[header(context.l10n.browseSectionPinned), for (final e in pinned) row(e)],
                        if (rest.isNotEmpty) ...[
                          header(context.l10n.browseSectionSourcesCount(rest.length)),
                          for (final e in rest) row(e),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ) : SafeArea(right: false, child: Align(alignment: Alignment.topLeft, child: SizedBox(width: AdaptiveLayout.sourceListCollapsedWidth, child: Padding(padding: const EdgeInsets.only(top: 14), child: toggle())))),
              ),
            ),
          ),
          Container(width: 0.5, color: palette.separator),
          Expanded(
            child: selected == null
                ? Center(child: EmptyStateView(icon: CupertinoIcons.compass, title: context.l10n.browseNoSourceSelected, message: ''))
                : mode == LibraryMode.manga
                    ? TabletSourceCatalogue(key: ValueKey('manga/${selected.id}'), sourceId: selected.id, entry: selected)
                    : _MediaCatalogue(key: ValueKey('$mode/${selected.id}'), sourceId: selected.id, entry: selected),
          ),
        ],
      ),
    );
  }
}

/// An anime, movie or TV source's catalogue in the third pane: the same header, Popular | Latest, search and grid as a
/// manga source. Popular is the source's popular row (else the first row of its home page); Latest its "latest" row.
class _MediaCatalogue extends ConsumerStatefulWidget {
  const _MediaCatalogue({super.key, required this.sourceId, required this.entry});
  final int sourceId;
  final TabletBrowseEntry entry;

  @override
  ConsumerState<_MediaCatalogue> createState() => _MediaCatalogueState();
}

class _MediaCatalogueState extends ConsumerState<_MediaCatalogue> {
  final _query = TextEditingController();
  final _pager = MediaPager();
  var _segment = 0;
  var _searching = false;

  @override
  void initState() {
    super.initState();
    ref.read(intSettingProvider(BrowseKeys.lastMedia).notifier).set(widget.sourceId);
    _load();
  }

  @override
  void dispose() {
    _query.dispose();
    _pager.dispose();
    super.dispose();
  }

  Future<MediaSourceHost?> _host() async => (await ref.read(mediaSourceManagerProvider.future)).host(widget.sourceId);

  Future<void> _load() async {
    final host = await _host();
    if (!mounted || host == null) return;
    final text = _query.text.trim();
    if (text.isNotEmpty) {
      await _pager.reset((page) => host.search(text, page: page));
    } else if (_segment == 1) {
      await _pager.reset((page) => host.getHomePage('latest', page));
    } else {
      // The popular row when the source has one, else the first row of its home page, else its home items.
      String? rowId;
      List<MediaItem> first = const [];
      try {
        final home = await host.getHome();
        final rows = [for (final r in home) if (r.items.isNotEmpty) r];
        rowId = rows.where((r) => r.id == 'popular').firstOrNull?.id ?? rows.where((r) => r.id != null).firstOrNull?.id;
        first = [for (final r in rows) ...r.items];
      } on Object {
        // The pager shows the error of the row's own request.
      }
      if (!mounted) return;
      await _pager.reset(
        (page) async => rowId != null ? host.getHomePage(rowId, page) : (page == 1 ? first : const <MediaItem>[]),
      );
    }
  }

  void _search(String text) {
    setState(() => _searching = text.trim().isNotEmpty);
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final l10n = context.l10n;
    Widget segmentLabel(String text, bool on) => Padding(
          padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 6),
          child: Text(text, style: IosType.subheadline.semibold.copyWith(color: palette.onSurface.withValues(alpha: on ? 1 : 0.7))),
        );
    final showSegments = widget.entry.supportsLatest && !_searching;
    return SafeArea(
      left: false,
      child: ListenableBuilder(
        listenable: _pager,
        builder: (context, _) {
          final items = _pager.items;
          return CustomScrollView(
            slivers: [
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(Spacing.xl, 14, Spacing.xl, 12),
                  child: Row(
                    children: [
                      widget.entry.icon,
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(widget.entry.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: IosType.title2.bold.copyWith(color: palette.onSurface)),
                            Text(widget.entry.subtitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: IosType.footnote.copyWith(color: palette.secondaryText)),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(Spacing.xl, 0, Spacing.xl, 14),
                  child: Row(
                    children: [
                      if (showSegments) ...[
                        CupertinoSlidingSegmentedControl<int>(
                          groupValue: _segment,
                          children: {0: segmentLabel(l10n.browseListingPopular, _segment == 0), 1: segmentLabel(l10n.browseLatest, _segment == 1)},
                          onValueChanged: (i) {
                            setState(() => _segment = i ?? 0);
                            _load();
                          },
                        ),
                        const SizedBox(width: 12),
                      ],
                      Expanded(
                        child: CupertinoSearchTextField(
                          controller: _query,
                          placeholder: l10n.browseSearchSource(widget.entry.name).trim(),
                          autocorrect: false,
                          style: IosType.body.copyWith(color: palette.onSurface),
                          placeholderStyle: IosType.body.copyWith(color: palette.secondaryText),
                          itemColor: palette.secondaryText,
                          decoration: BoxDecoration(color: palette.onSurface.withValues(alpha: 0.08), borderRadius: BorderRadius.circular(12)),
                          onSubmitted: _search,
                          onSuffixTap: () {
                            _query.clear();
                            _search('');
                          },
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              if (items.isEmpty && !_pager.loading)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: _pager.error != null
                      ? ErrorStateView(message: _pager.error!)
                      : EmptyStateView(icon: CupertinoIcons.search, title: l10n.mediaNoResults, message: l10n.mediaTryDifferentSearch),
                )
              else
                SliverPadding(
                  padding: const EdgeInsets.symmetric(horizontal: Spacing.xl),
                  sliver: SliverGrid.builder(
                    gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                      maxCrossAxisExtent: AdaptiveLayout.posterWidth + 4,
                      mainAxisSpacing: 14,
                      crossAxisSpacing: Spacing.m,
                      childAspectRatio: 0.52,
                    ),
                    itemCount: items.length,
                    itemBuilder: (context, i) {
                      if (i >= items.length - 6) scheduleMicrotask(_pager.loadMore);
                      final item = items[i];
                      return MediaPosterCell(
                        title: item.title,
                        coverUrl: item.cover,
                        subtitle: MediaItemCaption.text(item),
                        onTap: () => pushTitle(
                          context,
                          MediaTarget(sourceId: widget.sourceId, url: item.url, title: item.title, coverUrl: item.cover, kind: MediaKind.anime),
                        ),
                      );
                    },
                  ),
                ),
              SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(0, Spacing.xl, 0, MediaQuery.paddingOf(context).bottom + 24),
                  child: _pager.loading ? const Center(child: CupertinoActivityIndicator()) : const SizedBox.shrink(),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// A manga source's catalogue: its name, Popular | Latest, a search field, Filters and the cover grid.
class TabletSourceCatalogue extends ConsumerStatefulWidget {
  const TabletSourceCatalogue({super.key, required this.sourceId, required this.entry});
  final int sourceId;
  final TabletBrowseEntry entry;

  @override
  ConsumerState<TabletSourceCatalogue> createState() => _TabletSourceCatalogueState();
}

class _TabletSourceCatalogueState extends ConsumerState<TabletSourceCatalogue> {
  final _query = TextEditingController();
  List<Object?> _defaults = const [];
  List<Object?>? _edited;

  BrowseListingNotifier get _notifier => ref.read(browseListingProvider(widget.sourceId).notifier);

  @override
  void initState() {
    super.initState();
    Future.microtask(() {
      if (!mounted) return;
      ref.read(sourcePrefsProvider).setLastUsed(widget.sourceId);
      _notifier.show(const Listing.popular());
      _loadFilters();
    });
  }

  Future<void> _loadFilters() async {
    final source = ref.read(sourceByIdProvider(widget.sourceId));
    if (source is! FilterableSource) return;
    try {
      final filters = await source.filters();
      if (mounted) setState(() => _defaults = filters);
    } catch (_) {
      // A source without a readable filter list just has no Filters button.
    }
  }

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  void _search(String text) {
    final edited = _edited;
    if (text.trim().isEmpty) {
      _notifier.show(const Listing.popular());
    } else if (edited != null && filtersChanged(edited, _defaults)) {
      _notifier.show(Listing.search(text.trim(), filters: edited));
    } else {
      _notifier.show(Listing.search(text.trim()));
    }
  }

  Future<void> _showFilters(FilterableSource source) async {
    final result = await showFilterSheet(context, filters: _edited ?? _defaults, defaults: source.filters);
    if (result == null || !mounted) return;
    setState(() => _edited = result);
    _notifier.show(Listing.search(_query.text.trim(), filters: result));
  }

  void _more(int index, BrowseListingState state) {
    if (index < state.items.length - 6 || state.loading || !state.hasNextPage || state.error != null) return;
    scheduleMicrotask(() {
      if (mounted) _notifier.loadNextPage();
    });
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final l10n = context.l10n;
    final source = ref.watch(sourceByIdProvider(widget.sourceId));
    final state = ref.watch(browseListingProvider(widget.sourceId));
    final inLibrary = {
      for (final m in ref.watch(libraryProvider).value ?? const [])
        if (m.manga.source == widget.sourceId) m.manga.url,
    };
    final filterable = source is FilterableSource && _defaults.isNotEmpty ? source : null;
    final kind = state.listing.kind;
    final canLatest = source?.supportsLatest ?? false;
    final segment = kind == ListingKind.latest ? 1 : 0;
    Widget segmentLabel(String text, bool on) => Padding(
          padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 6),
          child: Text(text, style: IosType.subheadline.semibold.copyWith(color: palette.onSurface.withValues(alpha: on ? 1 : 0.7))),
        );
    return SafeArea(
      left: false,
      child: CustomScrollView(
        slivers: [
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(Spacing.xl, 14, Spacing.xl, 12),
              child: Row(
                children: [
                  widget.entry.icon,
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(widget.entry.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: IosType.title2.bold.copyWith(color: palette.onSurface)),
                        Text(widget.entry.subtitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: IosType.footnote.copyWith(color: palette.secondaryText)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(Spacing.xl, 0, Spacing.xl, 14),
              child: Row(
                children: [
                  if (canLatest)
                    CupertinoSlidingSegmentedControl<int>(
                      groupValue: segment,
                      children: {0: segmentLabel(l10n.browseListingPopular, segment == 0), 1: segmentLabel(l10n.browseLatest, segment == 1)},
                      onValueChanged: (i) => _notifier.show(i == 1 ? const Listing.latest() : const Listing.popular()),
                    ),
                  if (canLatest) const SizedBox(width: 12),
                  Expanded(
                    child: CupertinoSearchTextField(
                      controller: _query,
                      placeholder: l10n.browseSearchSource(widget.entry.name).trim(),
                      autocorrect: false,
                      style: IosType.body.copyWith(color: palette.onSurface),
                      placeholderStyle: IosType.body.copyWith(color: palette.secondaryText),
                      itemColor: palette.secondaryText,
                      decoration: BoxDecoration(color: palette.onSurface.withValues(alpha: 0.08), borderRadius: BorderRadius.circular(12)),
                      onSubmitted: _search,
                    ),
                  ),
                  if (filterable != null) ...[
                    const SizedBox(width: 12),
                    CupertinoButton(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                      minimumSize: Size.zero,
                      color: palette.onSurface.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(12),
                      onPressed: () => _showFilters(filterable),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        Icon(CupertinoIcons.line_horizontal_3_decrease, size: 16, color: palette.onSurface),
                        const SizedBox(width: 6),
                        Text(l10n.browseFiltersButton, style: IosType.subheadline.semibold.copyWith(color: palette.onSurface)),
                      ]),
                    ),
                  ],
                ],
              ),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: Spacing.xl),
            sliver: SliverGrid(
              gridDelegate: const CoverGridDelegate(minCoverWidth: AdaptiveLayout.posterWidth + 4, runSpacing: 14),
              delegate: SliverChildBuilderDelegate(
                childCount: state.items.length,
                (context, index) {
                  _more(index, state);
                  final manga = state.items[index];
                  final favorite = inLibrary.contains(manga.url);
                  return MangaGridCell(
                    title: manga.title,
                    coverUrl: manga.thumbnailUrl,
                    headers: source?.headers ?? const {},
                    dimmed: favorite,
                    inLibrary: favorite,
                    onTap: () => context.push(Routes.manga(widget.sourceId), extra: manga),
                  );
                },
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: state.loading
                ? const Padding(padding: EdgeInsets.all(Spacing.xl), child: Center(child: CupertinoActivityIndicator()))
                : state.error != null
                    ? Padding(
                        padding: const EdgeInsets.all(Spacing.xl),
                        child: Column(children: [
                          Text(describeError(state.error!), textAlign: TextAlign.center, style: IosType.footnote.copyWith(color: palette.secondaryText)),
                          CupertinoButton(onPressed: _notifier.reload, child: Text(l10n.commonRetry)),
                        ]),
                      )
                    : const SizedBox.shrink(),
          ),
          SliverPadding(padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom + 24)),
        ],
      ),
    );
  }
}

/// The Browse tab's root: the three panes on a tablet, Browse as it was elsewhere (and in Books).
class BrowseRoot extends ConsumerWidget {
  const BrowseRoot({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tablet = AdaptiveLayout.isPadRegular(context) && tabletBrowseServes(ref.watch(modeProvider).mode);
    return tablet ? const TabletBrowse() : const SourcesScreen();
  }
}
