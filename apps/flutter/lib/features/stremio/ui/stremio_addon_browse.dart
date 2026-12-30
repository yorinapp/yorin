/// Browsing one installed add-on, like opening a manga source (iOS `StremioAddonBrowseView`): a shelf per catalog, and
/// search when the add-on has a searching catalog. A title opens the same show page as the Movies & TV catalogs. The
/// info button opens its settings.
library;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../design/theme.dart';
import '../../../design/widgets/ios_type.dart';
import '../../../design/widgets/search_field.dart';
import '../../../design/widgets/states.dart';
import '../../../design/widgets/yorin_nav_bar.dart';
import '../../browse/modern_shelves.dart' show ModernSectionHeader;
import '../../media_show/media_widgets.dart' show RowFailedLine;
import '../core/stremio_manifest.dart';
import '../core/stremio_models.dart' show StremioMetaPreview;
import '../data/anime_detect_store.dart' show animeDetectStoreProvider;
import '../data/stremio_hub.dart';
import 'addons_ui.dart' show StremioAddonLogo, StremioAddonPage;
import 'stremio_nav.dart' show pushStremioPage;
import 'tv_discover_screen.dart' show LoadingPad, TvCatalogGridLayout, TvPosterButton, TvPosterRow;
import '../../../l10n/l10n.dart';

/// A catalog with its extras filled in when it needs none the reader must type: the first genre for a required one.
typedef StremioAddonShelf = ({StremioCatalog catalog, List<StremioExtraValue> extras});

abstract final class StremioAddonBrowse {
  /// iOS `shelves`: catalogs with no required extra, or whose only required extra is a genre (its first option).
  static List<StremioAddonShelf> shelves(StremioManifest manifest) => [
        for (final catalog in manifest.catalogs)
          if (catalog.required().isEmpty)
            (catalog: catalog, extras: const <StremioExtraValue>[])
          else if (catalog.required() case [final genre] when genre.name == 'genre' && genre.options.isNotEmpty)
            (catalog: catalog, extras: [(name: 'genre', value: genre.options.first)]),
      ];

  /// The catalogs a search asks.
  static List<StremioCatalog> searchCatalogs(StremioManifest manifest) => [
        for (final c in manifest.catalogs)
          if (c.supportsSearch) c,
      ];

  /// Results of several catalogs, each title once (by type and id), in the order they came.
  static List<StremioMetaPreview> merge(Iterable<List<StremioMetaPreview>> lists) {
    final seen = <String>{};
    return [
      for (final list in lists)
        for (final item in list)
          if (seen.add('${item.type}:${item.id}')) item,
    ];
  }
}

sealed class _Load {
  const _Load();
}

class _Loading extends _Load {
  const _Loading();
}

class _Failed extends _Load {
  const _Failed(this.message);
  final String message;
}

class _Ready extends _Load {
  const _Ready(this.items);
  final List<StremioMetaPreview> items;
}

class StremioAddonBrowseScreen extends ConsumerStatefulWidget {
  const StremioAddonBrowseScreen({super.key, required this.addonKey});
  final String addonKey;

  @override
  ConsumerState<StremioAddonBrowseScreen> createState() => _StremioAddonBrowseScreenState();
}

class _StremioAddonBrowseScreenState extends ConsumerState<StremioAddonBrowseScreen> {
  final _rows = <String, _Load>{};
  final _text = TextEditingController();
  var _submitted = '';
  _Load _results = const _Loading();

  InstalledStremioAddon? get _addon => ref.read(stremioHubProvider).byKey(widget.addonKey);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final addon = _addon;
      if (addon == null) return;
      for (final shelf in StremioAddonBrowse.shelves(addon.manifest)) {
        _load(shelf, addon);
      }
    });
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _load(StremioAddonShelf shelf, InstalledStremioAddon addon) async {
    setState(() => _rows[shelf.catalog.key] = const _Loading());
    try {
      final items = await ref.read(stremioHubProvider.notifier).catalog(addon.ref, shelf.catalog, extras: shelf.extras);
      if (mounted) setState(() => _rows[shelf.catalog.key] = _Ready(items));
    } on Object catch (error) {
      if (mounted) setState(() => _rows[shelf.catalog.key] = _Failed('$error'));
    }
  }

  Future<void> _search(String query, InstalledStremioAddon addon) async {
    setState(() => _results = const _Loading());
    final lists = <List<StremioMetaPreview>>[];
    Object? failure;
    var answered = false;
    for (final catalog in StremioAddonBrowse.searchCatalogs(addon.manifest)) {
      try {
        lists.add(await ref.read(stremioHubProvider.notifier).catalog(addon.ref, catalog, extras: [(name: 'search', value: query)]));
        answered = true;
      } on Object catch (error) {
        failure = error;
      }
    }
    if (!mounted || query != _submitted) return;
    setState(() => _results = !answered && failure != null ? _Failed('$failure') : _Ready(StremioAddonBrowse.merge(lists)));
  }

  void _submit(String text, InstalledStremioAddon addon) {
    final query = text.trim();
    setState(() => _submitted = query);
    if (query.isNotEmpty) _search(query, addon);
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final addon = ref.watch(stremioHubProvider).byKey(widget.addonKey);
    final icon = ref.watch(stremioAddonIconProvider(widget.addonKey));
    return CupertinoPageScaffold(
      backgroundColor: palette.background,
      navigationBar: YorinNavigationBar(
        middle: addon == null
            ? Text(context.l10n.browseAddon)
            : Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  StremioAddonLogo(url: icon ?? addon.manifest.logo, size: 24),
                  const SizedBox(width: 8),
                  Flexible(child: Text(addon.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: IosType.headline)),
                ],
              ),
        trailing: CupertinoButton(
          padding: EdgeInsets.zero,
          minimumSize: const Size(44, 44),
          onPressed: () => pushStremioPage(context, StremioAddonPage(addonKey: widget.addonKey)),
          child: Semantics(label: context.l10n.browseAddonSettings, child: Icon(CupertinoIcons.info_circle, color: palette.primary)),
        ),
      ),
      child: addon == null
          ? Center(child: EmptyStateView(icon: CupertinoIcons.square_grid_2x2, title: context.l10n.browseAddonRemoved))
          : _content(addon),
    );
  }

  Widget _content(InstalledStremioAddon addon) {
    final searchable = StremioAddonBrowse.searchCatalogs(addon.manifest).isNotEmpty;
    final shelves = StremioAddonBrowse.shelves(addon.manifest);
    return SafeArea(
      bottom: false,
      child: CustomScrollView(
        slivers: [
          if (searchable)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                child: SearchFieldRow(
                  controller: _text,
                  placeholder: context.l10n.browseSearchSource(addon.name),
                  onChanged: (value) {
                    if (value.isEmpty) setState(() => _submitted = '');
                  },
                  onSubmitted: (value) => _submit(value, addon),
                ),
              ),
            ),
          if (searchable && _submitted.isNotEmpty)
            ..._searchResults(addon)
          else
            SliverPadding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              sliver: SliverList.separated(
                itemCount: shelves.length,
                separatorBuilder: (_, _) => const SizedBox(height: 24),
                itemBuilder: (context, i) => _shelf(shelves[i], addon),
              ),
            ),
          SliverPadding(padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom + 16)),
        ],
      ),
    );
  }

  Widget _shelf(StremioAddonShelf shelf, InstalledStremioAddon addon) {
    final state = _rows[shelf.catalog.key] ?? const _Loading();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ModernSectionHeader(title: shelf.catalog.name, caption: _capitalized(shelf.catalog.type)),
        switch (state) {
          _Loading() => const LoadingPad(),
          _Failed(:final message) => RowFailedLine(title: message, onRetry: () => _load(shelf, addon)),
          _Ready(:final items) when items.isEmpty => Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Text(context.l10n.browseNothingHereYet, style: IosType.subheadline.copyWith(color: context.palette.secondaryText)),
            ),
          _Ready(:final items) => TvPosterRow(items: items),
        },
      ],
    );
  }

  static String _capitalized(String text) => text.isEmpty ? text : text[0].toUpperCase() + text.substring(1);

  List<Widget> _searchResults(InstalledStremioAddon addon) {
    switch (_results) {
      case _Loading():
        return const [SliverToBoxAdapter(child: LoadingPad())];
      case _Failed(:final message):
        return [
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.only(top: 40),
              child: EmptyStateView(
                icon: CupertinoIcons.exclamationmark_triangle,
                title: context.l10n.browseCouldNotSearchTitle,
                message: message,
                actions: [
                  CupertinoButton(onPressed: () => _search(_submitted, addon), child: Text(context.l10n.browseTryAgain)),
                ],
              ),
            ),
          ),
        ];
      case _Ready(:final items) when items.isEmpty:
        return [
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.only(top: 40),
              child: EmptyStateView(
                icon: CupertinoIcons.search,
                title: context.l10n.browseNoResultsFor(_submitted),
                message: context.l10n.browseCheckSpelling,
              ),
            ),
          ),
        ];
      case _Ready(:final items):
        final anime = ref.watch(animeDetectStoreProvider);
        final width = MediaQuery.sizeOf(context).width - 32;
        final columns = TvCatalogGridLayout.columns(width);
        final tile = (width - 12 * (columns - 1)) / columns;
        final scaler = MediaQuery.textScalerOf(context);
        final height = tile * 1.5 + 6 + scaler.scale(12) * 1.2 * 2 + 2 + scaler.scale(11) * 1.2;
        return [
          SliverPadding(
            padding: const EdgeInsets.all(16),
            sliver: SliverGrid.builder(
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: columns,
                crossAxisSpacing: 12,
                mainAxisSpacing: 16,
                mainAxisExtent: height,
              ),
              itemCount: items.length,
              itemBuilder: (context, i) => TvPosterButton(item: items[i], isAnime: anime.isAnime(items[i].id)),
            ),
          ),
        ];
    }
  }
}
