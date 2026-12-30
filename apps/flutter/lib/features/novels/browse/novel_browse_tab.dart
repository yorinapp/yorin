/// The Browse tab in the Books mode. Discover (Traditional's Discover segment and Modern) is iOS `NovelBrowseView`: one
/// inset-grouped list with the Discover shelves and the book servers (the Books part's, through
/// [novelBrowseSectionsProvider]), the plugins, Needs attention, then Extensions and Import. The Sources segment is iOS
/// `BrowseSourcesView(mode: .novels)`: the plugins grouped as every mode's are, then Catalogs.
library;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../design/theme.dart';
import '../../../design/tokens.dart';
import '../../../design/widgets/grouped_section.dart';
import '../../../design/widgets/ios_type.dart';
import '../../../design/widgets/sf_symbol.dart';
import '../../../sources/novel/novel_providers.dart';
import '../../browse/browse_mode_content.dart';
import '../../browse/browse_prefs.dart';
import '../../browse/media_browse_sources.dart' show MediaBrowseSourcesSections, MediaSourceItem;
import '../../browse/sources_screen.dart' show BrowseSourcesList;
import '../../library/library_headers.dart' show LibraryUnavailableView;
import '../../library/library_modes.dart' show LibraryMode;
import '../../browse/source_sections.dart' show languageName;
import '../../sources/repositories.dart';
import '../../sources/source_links.dart';
import '../library/novel_components.dart';
import '../novel_hooks.dart';
import '../novels_routes.dart';
import 'novel_hub.dart';
import 'novel_manage_sources.dart';
import 'novel_plugin_settings_sheet.dart';
import '../../../design/widgets/yorin_page_route.dart';
import '../../../l10n/l10n.dart';

/// What the Books mode registers in Browse's [browseModeContentProvider]: [NovelBrowseView] as Discover (Traditional's
/// Discover segment, and Modern's, which iOS draws the same) and the plugins list as Sources.
BrowseModeContent novelBrowseContent({
  void Function(BuildContext context, String id)? openSource,
}) => BrowseModeContent(
  discover: (context) => const NovelBrowseView(),
  sources: (context) => const NovelBrowseSourcesList(),
  openSource: openSource,
);

/// Opens "Import an EPUB or PDF": the picker, then the book when iOS would open it.
Future<void> importNovelBooks(BuildContext context, NovelPlatform platform) async {
  final id = await platform.importBooks(context);
  if (id != null && context.mounted) pushNovelDetails(context, id);
}

/// iOS `NovelBrowseView`.
class NovelBrowseView extends ConsumerWidget {
  const NovelBrowseView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final installed = ref.watch(novelInstalledSortedProvider);
    final corrupt = ref.watch(novelCorruptProvider);
    final started = ref.watch(novelPluginsStartedProvider);
    final hidden = ref.watch(novelHiddenSourcesProvider);
    final platform = ref.watch(novelPlatformProvider);
    final palette = context.palette;
    final sections = ref.watch(novelBrowseSectionsProvider);
    final pinned = ref.watch(pinnedSourcesProvider);
    final visible = [for (final p in installed) if (!hidden.contains(p.id)) p];
    // iOS `browseSources`: the plugins not hidden from Browse, pinned ones first.
    final shown = [
      for (final p in visible) if (pinned.contains('${p.id}')) p,
      for (final p in visible) if (!pinned.contains('${p.id}')) p,
    ];
    final accent = context.novelsAccentText;

    Widget action(Widget icon, String title, VoidCallback onTap) => PressableRow(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44),
            child: Row(
              children: [
                SizedBox.square(dimension: 22, child: Center(child: icon)),
                const SizedBox(width: 12),
                Expanded(child: Text(title, style: IosType.body.copyWith(color: palette.onSurface))),
              ],
            ),
          ),
        );

    return ListView(
      padding: EdgeInsets.only(top: Spacing.s, bottom: MediaQuery.paddingOf(context).bottom + 96),
      children: [
        for (final section in sections) section(context, ref),
        if (installed.isEmpty && started)
          // iOS: `ContentUnavailableView` with `puzzlepiece.extension` in a clear row; the button is
          // `.borderedProminent`.
          Padding(
            padding: const EdgeInsets.only(bottom: Spacing.xl),
            child: LibraryUnavailableView(
              icon: CupertinoIcons.square_grid_2x2,
              iconWidget: SfSymbol(
                'puzzlepiece.extension',
                size: 42,
                color: palette.secondaryText,
                fallback: CupertinoIcons.square_grid_2x2,
              ),
              title: context.l10n.novelsBrowseNoSources,
              message: context.l10n.novelsBrowseNoSourcesMessage,
              actions: [NovelAccentButton(label: context.l10n.novelsLibraryAddPluginRepo, onPressed: () => pushNovelPage(context, NovelRoutes.manageSources))],
            ),
          )
        else
          GroupedSection(header: context.l10n.novelsBrowseSources, children: [
            for (final plugin in shown)
              NovelPluginRow(
                name: plugin.name,
                detail: '${languageName(plugin.lang)} · v${plugin.version}',
                iconUrl: plugin.iconUrl,
                bookFiles: ref.watch(novelPluginFactsProvider(plugin.id)).value?.bookFiles,
                sourceId: plugin.id,
                onOpen: () => pushNovelPage(context, NovelRoutes.source(plugin.id)),
                onSettings: () => showNovelPluginSettings(
                  context,
                  ref,
                  plugin.id,
                  onChange: () => ref.read(novelHubProvider).reloadPlugin(plugin.id),
                ),
              ),
          ]),
        if (corrupt.isNotEmpty) NovelNeedsAttention(corrupt: [for (final p in corrupt) p.name], where: context.l10n.novelsBrowseManageSources),
        GroupedSection(children: [
          action(
            SfSymbol('puzzlepiece.extension', size: 19, color: accent, fallback: CupertinoIcons.square_grid_2x2),
            context.l10n.novelsBrowseExtensions,
            () => pushNovelPage(context, NovelRoutes.manageSources),
          ),
          if (platform.canImport)
            action(
              Icon(CupertinoIcons.square_arrow_down, size: 20, color: accent),
              context.l10n.novelsBrowseImportBook,
              () => importNovelBooks(context, platform),
            ),
        ]),
      ],
    );
  }
}

/// iOS "Needs attention": a plugin whose files changed on disk, in orange.
class NovelNeedsAttention extends StatelessWidget {
  const NovelNeedsAttention({super.key, required this.corrupt, required this.where});
  final List<String> corrupt;

  /// Where to reinstall it: "Manage sources" (Discover) or "Settings › Sources" (the Sources list).
  final String where;

  @override
  Widget build(BuildContext context) => GroupedSection(header: context.l10n.novelsBrowseNeedsAttention, children: [
        for (final name in corrupt)
          Padding(
            padding: const EdgeInsets.all(Spacing.l),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(CupertinoIcons.exclamationmark_triangle, size: 16, color: Color(0xFFFF9500)),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    context.l10n.novelsBrowseChangedOnDisk(name, where),
                    style: IosType.footnote.copyWith(color: const Color(0xFFFF9500)),
                  ),
                ),
              ],
            ),
          ),
      ]);
}

/// The Books Sources list's "Catalogs" section (Project Gutenberg and the book servers), built by the Books part.
final novelBrowseCatalogsProvider = Provider<NovelBrowseSection?>((ref) => null);

/// iOS `BrowseSourcesView(mode: .novels)`: Browse's sources list (the search field and options, the kind chips, the
/// updates strip and installs, pull to refresh, Get more) around the plugins shown in Browse, grouped in Last used,
/// Pinned and one section per language (or one list) and filtered by the search field; then Catalogs and Needs
/// attention. With nothing installed, no book server and nothing to get, the first-run card.
class NovelBrowseSourcesList extends ConsumerWidget {
  const NovelBrowseSourcesList({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final installed = ref.watch(novelInstalledSortedProvider);
    final hidden = ref.watch(novelHiddenSourcesProvider);
    final corrupt = ref.watch(novelCorruptProvider);
    final catalogs = ref.watch(novelBrowseCatalogsProvider);
    // iOS `NovelSourceState.isShownInBrowse`; the global hidden list (swipe Hide) is applied by the list.
    final items = [
      for (final p in installed)
        if (!hidden.contains(p.id)) MediaSourceItem(id: p.id, name: p.name, lang: p.lang, iconUrl: p.iconUrl),
    ];
    return BrowseSourcesList(
      mode: LibraryMode.novels,
      items: items,
      loaded: ref.watch(novelPluginsStartedProvider),
      hasExtras: ref.watch(novelHasBookServersProvider),
      children: [
        MediaBrowseSourcesSections(
          mode: LibraryMode.novels,
          items: items,
          onOpen: (context, source) {
            ref.read(intSettingProvider(BrowseKeys.lastNovel).notifier).set(source.id);
            pushNovelPage(context, NovelRoutes.source(source.id));
          },
        ),
        ?catalogs?.call(context, ref),
        if (corrupt.isNotEmpty) NovelNeedsAttention(corrupt: [for (final p in corrupt) p.name], where: context.l10n.novelsBrowseSettingsSources),
      ],
    );
  }
}

/// Whether the user saved a book server (iOS `hasServers` for `.novels`), set by the Books part.
final novelHasBookServersProvider = Provider<bool>((ref) => false);

/// The Sources screen's row for Books: how many plugins are installed, opening Manage sources. Register it in
/// `sourcesTabExtrasProvider[SourcesTab.novels]`.
Widget novelSourcesExtraRow(BuildContext context) => Consumer(
      builder: (context, ref, _) {
        final count = ref.watch(novelInstalledSortedProvider).length;
        final palette = context.palette;
        return PressableRow(
          onTap: () => Navigator.of(context).push(YorinPageRoute<void>(builder: (_) => const NovelManageSourcesScreen())),
          child: Row(
            children: [
              Icon(CupertinoIcons.square_grid_2x2, size: 20, color: context.novelsAccentText),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(context.l10n.novelsBrowseBookSources, style: IosType.body.copyWith(color: palette.onSurface)),
                    Text(count == 0 ? context.l10n.novelsBrowseNoPlugins : context.l10n.novelsBrowsePluginsInstalled(count), style: IosType.caption.copyWith(color: palette.secondaryText)),
                  ],
                ),
              ),
              Icon(CupertinoIcons.chevron_right, size: 14, color: palette.secondaryText),
            ],
          ),
        );
      },
    );

/// Adds a novel plugin repository from a link (Sources' "Add"): register it in `sourceLinkHandlersProvider`.
class NovelRepoLinkHandler implements SourceLinkHandler {
  NovelRepoLinkHandler(this._ref);
  final Ref _ref;

  @override
  bool handles(SourceLinkKind kind) => kind == SourceLinkKind.novelRepo;

  @override
  Future<String> add(SourceLinkKind kind, String url, String? body) async {
    final uri = Uri.tryParse(url);
    if (uri == null) throw currentL10n().novelsBrowseNotALink;
    final manager = await _ref.read(novelSourceManagerProvider.future);
    final index = await manager.addRepository(uri);
    final name = index.name.isEmpty ? (uri.host.isEmpty ? url : uri.host) : index.name;
    return currentL10n().novelsBrowseAddedRepo(name, index.entries.length);
  }
}

final novelRepoLinkHandlerProvider = Provider<SourceLinkHandler>(NovelRepoLinkHandler.new);
