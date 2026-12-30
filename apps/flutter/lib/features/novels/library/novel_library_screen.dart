/// The Books (Novels) library mode (iOS `NovelLibraryView`): 2:3 covers with a progress bar and a badge, filter chips,
/// categories and a sort. It fills the Library's body for the Books mode through [novelLibrarySlivers] and its bar
/// button through [novelLibraryActions].
library;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/db/novel_records.dart';
import '../../../data/db/providers.dart';
import '../../../data/db/repositories/novel_repository.dart';
import '../../../data/settings/setting_keys.dart';
import '../../../data/settings/setting_value.dart';
import '../../../design/theme.dart';
import '../../../design/tokens.dart';
import '../../../design/widgets/ios_type.dart';
import '../../../design/widgets/palette_extras.dart';
import '../../../design/widgets/states.dart';
import '../../../domain/library_pins.dart';
import '../../../domain/novels/novel_page_state.dart';
import '../../../domain/novels/novel_reading.dart';
import '../../browse/browse_prefs.dart' show SettingNotifier;
import '../../library/anchored_menu.dart';
import '../../library/library_chrome.dart' show BarIconButton;
import '../../library/library_pinning.dart';
import '../../library/search_drawer.dart';
import '../../library/library_headers.dart' show ClosedBookIcon, LibraryUnavailableView;
import '../../../design/widgets/large_title_page.dart' show InlineTitlePage;
import '../../../design/widgets/yorin_page_route.dart';
import '../../library/library_options_sheet.dart' show CategoriesEditor, CategoryEditing;
import '../novel_hooks.dart';
import '../novels_routes.dart';
import 'novel_components.dart';
import 'novel_library_update.dart';
import '../../../design/widgets/search_field.dart' show ScrollQuiet;
import '../../../l10n/l10n.dart';

abstract final class NovelLibraryKeys {
  /// The sort, as `NovelLibrarySort.name`.
  static const sort = StringKey('novel_library_sort', SettingKind.string, 'title', synced: false);
}

final _sortProvider = NotifierProvider.family<SettingNotifier<String>, String, StringKey>(SettingNotifier<String>.new);

NovelLibrarySort _sortOf(String raw) =>
    NovelLibrarySort.values.where((s) => s.name == raw).firstOrNull ?? NovelLibrarySort.title;

/// The chips, the category and the search text; the sort comes from the setting.
class NovelFilterNotifier extends Notifier<NovelLibraryFilter> {
  @override
  NovelLibraryFilter build() => const NovelLibraryFilter();

  void _set({Set<NovelKind>? kinds, bool? downloadedOnly, bool? unreadOnly, Object? category = _keep, String? query}) {
    state = NovelLibraryFilter(
      kinds: kinds ?? state.kinds,
      downloadedOnly: downloadedOnly ?? state.downloadedOnly,
      unreadOnly: unreadOnly ?? state.unreadOnly,
      categoryId: identical(category, _keep) ? state.categoryId : category as int?,
      query: query ?? state.query,
      sort: state.sort,
    );
  }

  static const _keep = Object();

  void toggleKind(NovelKind kind) => _set(kinds: {...state.kinds}..toggle(kind));
  void toggleDownloaded() => _set(downloadedOnly: !state.downloadedOnly);
  void toggleUnread() => _set(unreadOnly: !state.unreadOnly);
  void toggleCategory(int id) => _set(category: state.categoryId == id ? null : id);
  void setQuery(String text) => _set(query: text);
  void clear() => state = const NovelLibraryFilter();
}

extension on Set<NovelKind> {
  void toggle(NovelKind kind) => contains(kind) ? remove(kind) : add(kind);
}

final novelLibraryFilterProvider = NotifierProvider<NovelFilterNotifier, NovelLibraryFilter>(NovelFilterNotifier.new);

/// Novels with a downloaded chapter, again whenever the library changes.
final novelDownloadedIdsProvider = Provider<Set<int>>((ref) {
  ref.watch(novelLibraryProvider);
  return ref.read(novelRepositoryProvider).idsWithDownloads();
});

/// The library as shown: filtered and sorted.
final novelLibraryVisibleProvider = Provider<List<LibraryNovel>>((ref) {
  final items = ref.watch(novelLibraryProvider).value ?? const <LibraryNovel>[];
  final filter = ref.watch(novelLibraryFilterProvider);
  final sort = _sortOf(ref.watch(_sortProvider(NovelLibraryKeys.sort)));
  final platform = ref.watch(novelPlatformProvider);
  final shown = NovelLibraryFilter(
    kinds: filter.kinds,
    downloadedOnly: filter.downloadedOnly,
    unreadOnly: filter.unreadOnly,
    categoryId: filter.categoryId,
    query: filter.query,
    sort: sort,
  ).apply(items, downloaded: ref.watch(novelDownloadedIdsProvider), isBookSource: platform.isBookSource);
  // Pinned titles first, most recently pinned first, whatever the sort (`LibraryPins.pinnedFirst`).
  return LibraryPins.pinnedFirst(shown, (i) => i.pinnedAt);
});

/// The body of the Books mode, as slivers under the Library's bar and title.
List<Widget> novelLibrarySlivers(BuildContext context, WidgetRef ref) {
  final library = ref.watch(novelLibraryProvider);
  final loaded = library.hasValue;
  final all = library.value ?? const <LibraryNovel>[];
  // iOS `.searchable`: the search field is there in every state, loading included, whether or not the library has
  // novels, so the content does not jump when the library loads.
  if (!loaded) {
    return [
      const SliverToBoxAdapter(child: _NovelSearch()),
      const SliverToBoxAdapter(child: Padding(padding: EdgeInsets.only(top: 12), child: NovelSkeletonGrid())),
    ];
  }
  if (all.isEmpty) return [const SliverToBoxAdapter(child: _NovelSearch()), const SliverToBoxAdapter(child: _EmptyLibrary())];
  final items = ref.watch(novelLibraryVisibleProvider);
  final filter = ref.watch(novelLibraryFilterProvider);
  final l10n = context.l10n;
  return [
    const SliverToBoxAdapter(child: _NovelSearch()),
    const SliverToBoxAdapter(child: _Chips()),
    if (items.isEmpty)
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.only(top: 40),
          child: EmptyStateView(
            icon: CupertinoIcons.line_horizontal_3_decrease_circle,
            title: l10n.novelsLibraryNoMatches,
            message: l10n.novelsLibraryNoMatchesMessage,
            // iOS `.bordered`: a grey capsule, the label in the tint. The filter and the search text reset; the sort
            // stays (it is a setting).
            actions: [
              CupertinoButton(
                color: context.palette.onSurface.withValues(alpha: 0.08),
                minimumSize: const Size(44, 44),
                padding: const EdgeInsets.symmetric(horizontal: 18),
                borderRadius: BorderRadius.circular(100),
                onPressed: ref.read(novelLibraryFilterProvider.notifier).clear,
                child: Text(l10n.novelsLibraryClearFilters, style: IosType.body.copyWith(color: context.palette.readableAccent(context.palette.background))),
              ),
            ],
          ),
        ),
      )
    else
      SliverPadding(
        padding: EdgeInsets.fromLTRB(Spacing.l, 4, Spacing.l, 24 + (filter.isActive ? 0 : 0)),
        sliver: SliverGrid.builder(
          gridDelegate: const NovelGridDelegate(),
          itemCount: items.length,
          itemBuilder: (context, i) => NovelLibraryCell(item: items[i]),
        ),
      ),
  ];
}

/// The trailing bar buttons of the Books mode: Library options (sort, import, manage sources).
List<Widget> novelLibraryActions(BuildContext context, WidgetRef ref) => [
      Builder(
        builder: (anchor) => BarIconButton(
          icon: CupertinoIcons.ellipsis_circle,
          label: context.l10n.novelsLibraryOptions,
          onPressed: () => _showOptions(anchor, ref),
        ),
      ),
    ];

Future<void> _import(BuildContext context, WidgetRef ref) async {
  final id = await ref.read(novelPlatformProvider).importBooks(context);
  if (id != null && context.mounted) pushNovelDetails(context, id);
}

void _showOptions(BuildContext anchor, WidgetRef ref) {
  final platform = ref.read(novelPlatformProvider);
  final current = _sortOf(ref.read(_sortProvider(NovelLibraryKeys.sort)));
  final items = ref.read(novelLibraryProvider).value ?? const <LibraryNovel>[];
  final visible = ref.read(novelLibraryVisibleProvider);
  final categories = ref.read(novelCategoriesProvider).value ?? const <NovelCategoryRecord>[];
  final updater = ref.read(novelLibraryUpdaterProvider.notifier);
  final running = ref.read(novelLibraryUpdaterProvider).updating != null;
  final l10n = anchor.l10n;
  showAnchoredMenu(
    anchor,
    [
      // iOS: Update library, Update category (a submenu of the categories), Surprise me, then the sort.
      MenuAction(
        label: l10n.novelsLibraryUpdateLibrary,
        icon: CupertinoIcons.arrow_clockwise,
        symbol: 'arrow.clockwise',
        disabled: running || items.isEmpty,
        onTap: () => updater.update(items),
      ),
      if (categories.isNotEmpty)
        YorinSubmenu(
          label: l10n.novelsLibraryUpdateCategory,
          icon: CupertinoIcons.arrow_clockwise_circle,
          symbol: 'arrow.clockwise.circle',
          entries: [
            for (final category in categories)
              MenuAction(label: category.name, disabled: running, onTap: () => updater.update(items, categoryId: category.id)),
          ],
        ),
      MenuAction(
        label: l10n.novelsLibrarySurpriseMe,
        icon: CupertinoIcons.cube,
        symbol: 'dice',
        disabled: visible.isEmpty,
        onTap: () {
          final pick = NovelLibraryUpdate.surprise(visible);
          if (pick != null) pushNovelDetails(anchor, pick.id);
        },
      ),
      const MenuDivider(),
      for (final sort in NovelLibrarySort.values)
        MenuAction(
          label: _sortTitle(l10n, sort),
          selected: sort == current,
          onTap: () => ref.read(_sortProvider(NovelLibraryKeys.sort).notifier).set(sort.name),
        ),
      const MenuDivider(),
      if (platform.canImport)
        MenuAction(label: l10n.novelsLibraryImportBook, icon: CupertinoIcons.square_arrow_down, onTap: () => _import(anchor, ref)),
      if (platform.canImportFromTrackers)
        MenuAction(
          label: l10n.novelsLibraryImportFromTrackers,
          icon: CupertinoIcons.chart_bar_alt_fill,
          onTap: () => platform.importFromTrackers(anchor),
        ),
      MenuAction(
        label: l10n.mediaEditCategories,
        icon: CupertinoIcons.folder,
        symbol: 'folder',
        onTap: () => Navigator.of(anchor).push(
          YorinPageRoute<void>(title: l10n.mediaEditCategories, builder: (_) => const NovelCategoriesScreen()),
        ),
      ),
      MenuAction(label: l10n.novelsLibraryManageSources, icon: CupertinoIcons.slider_horizontal_3, onTap: () => pushNovelPage(anchor, NovelRoutes.manageSources)),
    ],
    alignEnd: true,
    width: 260,
  );
}

String _sortTitle(L10n l10n, NovelLibrarySort sort) => switch (sort) {
      NovelLibrarySort.title => l10n.novelsLibrarySortTitle,
      NovelLibrarySort.lastRead => l10n.novelsLibrarySortLastRead,
      NovelLibrarySort.dateAdded => l10n.novelsLibrarySortDateAdded,
      NovelLibrarySort.unread => l10n.novelsLibrarySortUnread,
    };

class _EmptyLibrary extends ConsumerWidget {
  const _EmptyLibrary();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    // iOS `ContentUnavailableView`: `book.closed`, then "Add a plugin repo" (prominent, the novels accent) and
    // "Import a book" (`.bordered`: a grey capsule, the label in the tint), both always there.
    return Padding(
      padding: const EdgeInsets.only(top: 60),
      child: LibraryUnavailableView(
        icon: CupertinoIcons.book,
        iconWidget: ClosedBookIcon(color: palette.secondaryText),
        title: context.l10n.novelsLibraryEmptyTitle,
        message: context.l10n.novelsLibraryEmptyMessage,
        actions: [
          NovelAccentButton(label: context.l10n.novelsLibraryAddPluginRepo, onPressed: () => pushNovelPage(context, NovelRoutes.manageSources)),
          CupertinoButton(
            color: palette.onSurface.withValues(alpha: 0.08),
            minimumSize: const Size(44, 44),
            padding: const EdgeInsets.symmetric(horizontal: 18),
            borderRadius: BorderRadius.circular(100),
            onPressed: () => _import(context, ref),
            child: Text(context.l10n.novelsLibraryImportBook, style: IosType.body.copyWith(color: palette.readableAccent(palette.background))),
          ),
        ],
      ),
    );
  }
}

class _NovelSearch extends ConsumerStatefulWidget {
  const _NovelSearch();

  @override
  ConsumerState<_NovelSearch> createState() => _NovelSearchState();
}

class _NovelSearchState extends ConsumerState<_NovelSearch> {
  late final _controller = TextEditingController(text: ref.read(novelLibraryFilterProvider).query);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LibrarySearchDrawer(child: _field(context));

  Widget _field(BuildContext context) {
    final palette = context.palette;
    // The field is bound to the filter's query (iOS `$model.filter.query`), so "Clear filters" clears it too.
    final query = ref.watch(novelLibraryFilterProvider.select((f) => f.query));
    if (query != _controller.text) _controller.text = query;
    return Padding(
      padding: const EdgeInsets.fromLTRB(Spacing.l, Spacing.xs, Spacing.l, Spacing.xs),
      child: SizedBox(
        height: 44,
        child: ScrollQuiet(child: CupertinoSearchTextField(
          controller: _controller,
          placeholder: context.l10n.novelsLibrarySearch,
          autocorrect: false,
          style: IosType.body.copyWith(color: palette.onSurface),
          placeholderStyle: IosType.body.copyWith(color: palette.secondaryText),
          itemColor: palette.secondaryText,
          padding: const EdgeInsetsDirectional.fromSTEB(10, 0, 10, 0),
          decoration: BoxDecoration(color: palette.onSurface.withValues(alpha: 0.08), borderRadius: BorderRadius.circular(22)),
          onChanged: ref.read(novelLibraryFilterProvider.notifier).setQuery,
          onSubmitted: ref.read(novelLibraryFilterProvider.notifier).setQuery,
        )),
      ),
    );
  }
}

class _Chips extends ConsumerWidget {
  const _Chips();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final filter = ref.watch(novelLibraryFilterProvider);
    final notifier = ref.read(novelLibraryFilterProvider.notifier);
    final categories = ref.watch(novelCategoriesProvider).value ?? const <NovelCategoryRecord>[];
    final l10n = context.l10n;
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: Spacing.l, vertical: 4),
      child: Row(
        children: [
          for (final kind in NovelKind.values) ...[
            NovelChip(title: kind.label(l10n), isOn: filter.kinds.contains(kind), onTap: () => notifier.toggleKind(kind)),
            const SizedBox(width: 8),
          ],
          NovelChip(title: l10n.novelsLibraryDownloaded, isOn: filter.downloadedOnly, onTap: notifier.toggleDownloaded),
          const SizedBox(width: 8),
          NovelChip(title: l10n.novelsLibraryUnread, isOn: filter.unreadOnly, onTap: notifier.toggleUnread),
          for (final category in categories)
            if (category.id case final id?) ...[
              const SizedBox(width: 8),
              // iOS `.contextMenu`: "Update category" on a long press.
              YorinContextMenu(
                cornerRadius: 100,
                onTap: () => notifier.toggleCategory(id),
                entries: () => [
                  YorinMenuAction(
                    label: l10n.novelsLibraryUpdateCategory,
                    icon: CupertinoIcons.arrow_clockwise,
                    symbol: 'arrow.clockwise',
                    onTap: () => ref
                        .read(novelLibraryUpdaterProvider.notifier)
                        .update(ref.read(novelLibraryProvider).value ?? const <LibraryNovel>[], categoryId: id),
                  ),
                ],
                child: NovelChip(title: category.name, isOn: filter.categoryId == id, onTap: () => notifier.toggleCategory(id)),
              ),
            ],
        ],
      ),
    );
  }
}

/// One cover of the grid: a progress bar along the bottom, a badge top leading, the title under it.
class NovelLibraryCell extends ConsumerWidget {
  const NovelLibraryCell({super.key, required this.item});
  final LibraryNovel item;

  /// `62%` for a book, `Ch. 48/312` for a list of chapters.
  static String? badgeFor(LibraryNovel item, NovelPlatform platform, {L10n? l10n}) {
    final novel = item.novel;
    final state = NovelPageState.of(NovelPageInput(
      url: NovelPageState.entryUrl(url: novel.url, filePath: novel.filePath, fileSha256: novel.fileSha256),
      fileFormat: platform.fileFormat(novel),
      hasBookFiles: false,
      chapterCount: 0,
      fileMissing: false,
    ));
    if (item.totalChapters <= 0) {
      // A book with no chapters (a format Yorin does not read) shows its format.
      return state.isBook && novel.filePath != null ? state.badge : null;
    }
    if (state.isBook) return NovelReadingMath.percentLabel(item.progress);
    return (l10n ?? currentL10n()).novelsLibraryChapterBadge(item.readCount, item.totalChapters);
  }

  String _semantics(NovelPlatform platform, L10n l10n) {
    final novel = item.novel;
    final isBook = platform.fileFormat(novel) != null;
    final parts = [novel.title, isBook ? l10n.novelsKindBook : novel.kind.label(l10n)];
    final percent = NovelReadingMath.percentLabel(item.progress);
    if (percent != null) parts.add(l10n.novelsLibraryPercentRead(percent.substring(0, percent.length - 1)));
    if (item.unread > 0 && !isBook) parts.add(l10n.novelsLibraryUnreadChapters(item.unread));
    if (item.pinnedAt > 0) parts.add(l10n.libraryPinned);
    return parts.join(', ');
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final platform = ref.watch(novelPlatformProvider);
    final novel = item.novel;
    final badge = badgeFor(item, platform, l10n: context.l10n);
    final palette = context.palette;
    // iOS `.contextMenu`: the cover lifts with "Remove from library" beside it.
    return Semantics(
      button: true,
      label: _semantics(platform, context.l10n),
      excludeSemantics: true,
      child: YorinContextMenu(
        cornerRadius: 8,
        onTap: () => pushNovelDetails(context, item.id),
        entries: () => [
          YorinMenuAction(
            label: PinAction.title(context.l10n, allPinned: item.pinnedAt > 0),
            icon: PinAction.icon(allPinned: item.pinnedAt > 0),
            symbol: PinAction.symbol(allPinned: item.pinnedAt > 0),
            onTap: () => ref.read(novelRepositoryProvider).setPinned([item.id], item.pinnedAt <= 0, at: pinClockNowOf(ref)),
          ),
          YorinMenuAction(
            label: context.l10n.novelsLibraryRemove,
            icon: CupertinoIcons.trash,
            symbol: 'trash',
            destructive: true,
            onTap: () => ref.read(novelRepositoryProvider).setFavorite(item.id, false),
          ),
        ],
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Stack(
              children: [
                NovelCover.novel(novel),
                if (item.progress > 0)
                  Positioned(left: 6, right: 6, bottom: 6, child: NovelProgressBar(value: item.progress)),
                if (badge != null || item.pinnedAt > 0)
                  Positioned(
                    left: 6,
                    top: 6,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      spacing: 3,
                      children: [
                        // iOS: an 18-point circle on black at 62% with a white `pin.fill`, before the badge.
                        if (item.pinnedAt > 0)
                          Container(
                            width: 18,
                            height: 18,
                            alignment: Alignment.center,
                            decoration: const BoxDecoration(color: Color(0x9E000000), shape: BoxShape.circle),
                            child: const Icon(CupertinoIcons.pin_fill, size: 10, color: Color(0xF2FFFFFF)),
                          ),
                        if (badge != null)
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            decoration: ShapeDecoration(color: context.novelsAccent, shape: const StadiumBorder()),
                            child: Text(badge, maxLines: 1, style: IosType.caption2.bold.tabular.copyWith(color: context.novelsOnAccent)),
                          ),
                      ],
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              novel.title,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: IosType.subheadline.medium.copyWith(color: palette.onSurface, height: 1.25),
            ),
          ],
        ),
      ),
    );
  }
}

/// iOS `updateStatus` (`.safeAreaInset(edge: .bottom)`): "Updating 3 of 12 · Title" with Cancel while an update runs,
/// then what it found.
class NovelLibraryUpdateStatus extends ConsumerWidget {
  const NovelLibraryUpdateStatus({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(novelLibraryUpdaterProvider);
    final palette = context.palette;
    final updating = state.updating;
    final summary = state.summary;
    Widget capsule(Widget child, EdgeInsets padding) => Container(
          padding: padding,
          decoration: ShapeDecoration(
            color: palette.card(dark: context.isDark).withValues(alpha: 0.94),
            shape: const StadiumBorder(),
            shadows: const [BoxShadow(color: Color(0x22000000), blurRadius: 12, offset: Offset(0, 2))],
          ),
          child: child,
        );
    if (updating != null) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: capsule(
          Row(
            children: [
              SizedBox(
                width: 20,
                height: 20,
                child: CupertinoActivityIndicator.partiallyRevealed(
                  progress: updating.total <= 0 ? 0 : (updating.done / updating.total).clamp(0.0, 1.0),
                  color: context.novelsAccent,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  context.l10n.novelsLibraryUpdating(updating.done + 1, updating.total, updating.current),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: IosType.footnote.copyWith(color: palette.onSurface),
                ),
              ),
              const SizedBox(width: 4),
              CupertinoButton(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                minimumSize: const Size(44, 44),
                onPressed: ref.read(novelLibraryUpdaterProvider.notifier).cancel,
                child: Text(context.l10n.commonCancel, style: IosType.footnote.semibold.copyWith(color: palette.readableAccent(palette.background))),
              ),
            ],
          ),
          const EdgeInsets.only(left: 16, right: 12),
        ),
      );
    }
    if (summary == null) return const SizedBox.shrink();
    return Center(
      child: Semantics(
        liveRegion: true,
        child: capsule(
          Text(summary, textAlign: TextAlign.center, style: IosType.footnote.semibold.copyWith(color: palette.onSurface)),
          const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        ),
      ),
    );
  }
}


/// The novel categories for [CategoriesEditor]: names are trimmed and must be free (Android `NovelCategoriesScreen`:
/// Novels edit their own categories, not the manga list).
CategoryEditing novelCategoryEditing(WidgetRef ref) {
  final records = ref.watch(novelCategoriesProvider).value ?? const <NovelCategoryRecord>[];
  final repo = ref.read(novelRepositoryProvider);
  bool taken(String name, {int? excluding}) =>
      records.any((c) => c.id != excluding && c.name.trim().toLowerCase() == name.trim().toLowerCase());
  return CategoryEditing(
    categories: [for (final c in records) if (c.id != null) (id: c.id!, name: c.name)],
    create: (name) {
      final trimmed = name.trim();
      if (trimmed.isNotEmpty && !taken(trimmed)) repo.createCategory(trimmed);
    },
    rename: (category, name) async {
      final trimmed = name.trim();
      if (trimmed.isNotEmpty && !taken(trimmed, excluding: category.id)) repo.renameCategory(category.id, trimmed);
    },
    delete: repo.deleteCategory,
    reorder: repo.reorderCategories,
    isTaken: taken,
  );
}

/// Create, rename, reorder and delete the Books categories.
class NovelCategoriesScreen extends StatelessWidget {
  const NovelCategoriesScreen({super.key});

  @override
  Widget build(BuildContext context) => InlineTitlePage(
        title: context.l10n.mediaEditCategories,
        child: SafeArea(
          bottom: false,
          child: ListView(children: const [CategoriesEditor(editing: novelCategoryEditing)]),
        ),
      );
}
