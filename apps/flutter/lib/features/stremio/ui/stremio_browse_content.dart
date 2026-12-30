/// The Movies & TV entries of Browse: Discover and the Sources list with the Add-ons section.
library;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../design/haptics.dart';
import '../../../domain/manga.dart' show SourceManga;
import '../../browse/browse_mode_content.dart';
import '../../browse/modern_shelves.dart';
import '../../library/library_modes.dart' show LibraryMode;
import '../../media_show/media_widgets.dart' show GenreChips;
import '../../settings/browse_layout.dart' show BrowseSectionEntry, browseLayoutProvider;
import '../core/stremio_addons.dart' show StremioAddonRef;
import '../core/stremio_models.dart' show StremioMetaPreview;
import '../core/tv_discover_rows.dart';
import '../../sources/repositories.dart';
import 'addons_ui.dart';
import 'stremio_link_handler.dart';
import 'tv_discover_model.dart';
import 'tv_discover_screen.dart';
import '../data/stremio_hub.dart';
import 'stremio_nav.dart' show pushStremioPage, stremioOpenTitleProvider;
import '../../../design/widgets/yorin_alert.dart';
import '../../../l10n/l10n.dart';

/// The Movies & TV [BrowseModeContent]: the integrator puts it under `LibraryMode.movies` and `LibraryMode.tv`.
/// [extraSources] adds the mode's other source sections (Jellyfin servers, Nuvio and SkyStream plugins).
BrowseModeContent stremioBrowseContent({WidgetBuilder? extraSources}) => BrowseModeContent(
  discover: (_) => const TvDiscoverScreen(),
  // Modern Browse (iOS `ModernTVBrowseView`): Continue watching, Trakt's picks, a shelf per add-on catalog, genres.
  modernSection: (context, id, entry) => TvModernSection(id: id),
  // A pin or the all-add-ons tile opens the add-on's page (its catalogs, switches and health).
  openSource: (context, id) => pushStremioPage(context, StremioAddonPage(addonKey: id)),
  // iOS `ModernTVBrowseView.heroState`: Cinemeta's top rated movies with a backdrop.
  modernHero: tvModernHero,
  modernRefresh: (ref) => ref.read(tvDiscoverProvider.notifier).reload(),
  sources: (context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const StremioAddonsSections(),
      const StremioBrowseAddonsSection(),
      ?(extraSources == null ? null : extraSources(context)),
    ],
  ),
);

/// Registers the Stremio link handler in `sourceLinkHandlersProvider` (the integrator composes it with the others).
final stremioLinkHandlerProvider = Provider<SourceLinkHandler>((ref) => StremioLinkHandler(ref.read(stremioHubProvider.notifier)));

/// The catalog sections Customize Browse lists for Movies & TV besides the fixed ones: Cinemeta's popular / top rated /
/// new rows and every other add-on catalog (iOS `model.catalogRows`).
List<BrowseSectionEntry> stremioBrowseEntries(List<StremioAddonRef> addons, {int? year}) => [
  for (final row in TvDiscoverRows.catalogRows(addons, year: year ?? DateTime.now().year))
    BrowseSectionEntry(
      id: row.id,
      // iOS CustomizeBrowseSheet: fixed rows by name, others as "name · type · add-on", with the stack symbol.
      title: TvDiscoverText.fixedTitles[row.id] ??
          '${row.catalog.name} · ${TvDiscoverText.typeName(row.catalog.type)} · ${row.addon.name}',
      icon: CupertinoIcons.rectangle_stack,
      isShelf: true,
    ),
];

/// One Movies & TV section of Modern Browse (iOS `ModernTVBrowseView.section`): Continue watching, Trakt's picks,
/// each add-on catalog as a `ModernShelf` in Customize Browse's card style and cover size under a
/// `ModernSectionHeader`, and Genres under the same header. It spaces itself from the section above and leaves itself
/// out (with no gap) when empty.
class TvModernSection extends ConsumerStatefulWidget {
  const TvModernSection({super.key, required this.id});
  final String id;

  @override
  ConsumerState<TvModernSection> createState() => _TvModernSectionState();
}

class _TvModernSectionState extends ConsumerState<TvModernSection> {
  @override
  void initState() {
    super.initState();
    Future.microtask(() {
      if (mounted) ref.read(tvDiscoverProvider.notifier).start();
    });
  }

  static Widget _spaced(Widget child) =>
      Padding(padding: const EdgeInsets.only(top: ModernMetrics.sectionSpacing), child: child);

  static String _itemId(StremioMetaPreview p) => '${p.type}/${p.id}';

  static ShelfItem _item(StremioMetaPreview p) => ShelfItem(
        sourceId: 0,
        manga: SourceManga(url: _itemId(p), title: p.name, thumbnailUrl: p.poster),
        subtitle: TvDiscoverText.caption(p),
        art: p.background,
      );

  Widget _shelf(
    String id, {
    required String title,
    String? caption,
    required Loadable<List<StremioMetaPreview>> state,
    VoidCallback? seeAll,
  }) {
    final items = switch (state) {
      Ready(:final value) => value,
      _ => const <StremioMetaPreview>[],
    };
    if (state is Ready<List<StremioMetaPreview>> && items.isEmpty) return const SizedBox.shrink();
    final layout = ref.watch(browseLayoutProvider(LibraryMode.moviesTV));
    return _spaced(ModernShelf(
      title: title,
      header: ModernSectionHeader(title: title, caption: caption, onSeeAll: seeAll),
      items: [for (final p in items) _item(p)],
      style: layout.cardStyle,
      size: layout.coverSize,
      loading: state is Loading<List<StremioMetaPreview>>,
      error: state is Failed<List<StremioMetaPreview>> ? state.message : null,
      onRetry: () => ref.read(tvDiscoverProvider.notifier).loadRow(id),
      onOpen: (shelf) {
        final preview = items.where((p) => _itemId(p) == shelf.manga.url).firstOrNull;
        if (preview != null) ref.read(stremioOpenTitleProvider)(context, TvDiscoverNotifier.target(preview));
      },
    ));
  }

  /// See all, when the catalog pages with `skip` or the row has 10+ items (as Traditional's Discover).
  VoidCallback? _seeAll(String id, TvDiscoverState model, TvDiscoverNotifier notifier) {
    final row = model.row(id);
    final count = switch (model.rows[id]) {
      Ready(:final value) => value.length,
      _ => 0,
    };
    if (row == null || !(row.catalog.pagesWithSkip || count >= 10)) return null;
    return () => pushStremioPage(
          context,
          TvCatalogGridScreen(
            query: TvCatalogQuery(
              title: notifier.title(id),
              addonKey: row.addon.manifestUrl,
              type: row.catalog.type,
              catalogId: row.catalog.id,
              genre: row.extras['genre'],
            ),
          ),
        );
  }

  @override
  Widget build(BuildContext context) {
    final model = ref.watch(tvDiscoverProvider);
    final notifier = ref.read(tvDiscoverProvider.notifier);
    ref.listen(stremioHubProvider.select((s) => s.addons.length), (_, _) => notifier.start());
    final id = widget.id;
    switch (id) {
      case TvDiscoverRows.featured:
        return const SizedBox.shrink();
      case TvDiscoverRows.continueWatching:
        return TvContinueRow(items: model.continueWatching, modern: true);
      case TvDiscoverRows.recommended:
        if (model.recommended.isEmpty) return const SizedBox.shrink();
        return _shelf(id, title: notifier.title(id), caption: 'Trakt', state: Ready(model.recommended));
      case TvDiscoverRows.genres:
        if (model.genres.isEmpty) return const SizedBox.shrink();
        return _spaced(Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ModernSectionHeader(title: context.l10n.browseRowGenres),
            GenreChips(
              genres: model.genres,
              onPick: (genre) {
                final row = model.catalogRows.where((r) => r.fixed == TvFixedRow.popularMovies).firstOrNull;
                if (row == null) return;
                pushStremioPage(
                  context,
                  TvCatalogGridScreen(
                    query: TvCatalogQuery(
                      title: genre,
                      addonKey: row.addon.manifestUrl,
                      type: row.catalog.type,
                      catalogId: row.catalog.id,
                      genre: genre,
                    ),
                  ),
                );
              },
            ),
          ],
        ));
      default:
        final state = model.rows[id];
        if (state == null) return const SizedBox.shrink();
        return _shelf(id, title: notifier.title(id), caption: notifier.caption(id), state: state, seeAll: _seeAll(id, model, notifier));
    }
  }
}

/// The Movies & TV hero of Modern Browse (iOS `ModernTVBrowseView.heroEntry`): genres and year over the title, Watch,
/// and Add to library.
ModernHeroFeed tvModernHero(BuildContext context, WidgetRef ref) {
  final model = ref.watch(tvDiscoverProvider);
  Future.microtask(() {
    if (context.mounted) ref.read(tvDiscoverProvider.notifier).start();
  });
  return switch (model.featured) {
    Loading() => const ModernHeroLoading(),
    Failed() => const ModernHeroNone(),
    Ready(:final value) => ModernHeroReady([
        for (final item in value)
          HeroEntry(
            item: ShelfItem(
              sourceId: 0,
              manga: SourceManga(url: '${item.type}/${item.id}', title: item.name, thumbnailUrl: item.poster),
              subtitle: TvDiscoverText.caption(item),
              art: item.background,
            ),
            eyebrow: [...item.genres.take(2), ?item.year?.toString()].join(' · '),
            primaryLabel: context.l10n.browseWatch,
            primaryIcon: CupertinoIcons.play_fill,
            onPrimary: () => ref.read(stremioOpenTitleProvider)(context, TvDiscoverNotifier.target(item)),
            secondaryLabel: context.l10n.browseAddToLibrary,
            secondaryIcon: CupertinoIcons.plus,
            onSecondary: () async {
              final added = await ref.read(tvDiscoverProvider.notifier).addToLibrary(item);
              Haptics.play(added ? HapticEvent.success : HapticEvent.failure);
              if (!context.mounted) return;
              await showCupertinoDialog<void>(
                context: context,
                barrierDismissible: true,
                builder: (dialog) => YorinAlertDialog(
                  content: Text(added ? dialog.l10n.browseAddedToYourLibrary(item.name) : dialog.l10n.browseCouldNotAdd(item.name)),
                  actions: [CupertinoDialogAction(onPressed: () => Navigator.pop(dialog), child: Text(dialog.l10n.commonOk))],
                ),
              );
            },
          ),
      ]),
  };
}
