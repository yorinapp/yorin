/// A See-all grid with its filters (port of `DiscoverGridView`).
library;

import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../design/theme.dart';
import '../../../design/widgets/ios_type.dart';
import '../../../design/widgets/states.dart';
import '../catalog/anilist_queries.dart';
import '../catalog/catalog_models.dart';
import '../catalog/catalog_providers.dart';
import '../media_widgets.dart';
import 'catalog_actions.dart';
import '../../../design/widgets/yorin_nav_bar.dart';
import '../../../design/widgets/yorin_menu.dart';
import '../../../l10n/l10n.dart';

class DiscoverGridArgs {
  const DiscoverGridArgs({required this.title, required this.query});
  final String title;
  final CatalogQuery query;
}

class DiscoverGridScreen extends ConsumerStatefulWidget {
  const DiscoverGridScreen({super.key, required this.args});
  final DiscoverGridArgs args;

  @override
  ConsumerState<DiscoverGridScreen> createState() => _DiscoverGridScreenState();
}

class _DiscoverGridScreenState extends ConsumerState<DiscoverGridScreen> {
  static const perPage = 30;

  late CatalogQuery _query = widget.args.query;
  final _items = <CatalogMedia>[];
  int _page = 0;
  bool _hasMore = true;
  bool _loading = false;
  String? _error;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    unawaited(_reload());
  }

  Future<void> _reload() async {
    _generation++;
    setState(() {
      _items.clear();
      _page = 0;
      _hasMore = true;
      _error = null;
      _loading = false;
    });
    await _loadMore();
  }

  Future<void> _loadMore() async {
    if (!_hasMore || _loading) return;
    final generation = _generation;
    final request = _query;
    final next = _page + 1;
    setState(() => _loading = true);
    try {
      final result = await ref.read(aniListClientProvider).browse(request, page: next, perPage: perPage);
      if (!mounted || generation != _generation) return;
      final seen = {for (final m in _items) m.id};
      setState(() {
        _items.addAll([for (final m in result.items) if (seen.add(m.id)) m]);
        _page = next;
        _hasMore = result.hasNextPage;
        _loading = false;
      });
    } on Object catch (e) {
      if (!mounted || generation != _generation) return;
      setState(() {
        _error = e.toString();
        _page = _page < 1 ? 1 : _page;
        _hasMore = false;
        _loading = false;
      });
    }
  }

  void _setQuery(CatalogQuery query) {
    _query = query;
    unawaited(_reload());
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final links = ref.watch(catalogLibraryProvider).links;
    return CupertinoPageScaffold(
      backgroundColor: palette.background,
      navigationBar: YorinNavigationBar(
        middle: Text(widget.args.title),
        backgroundColor: palette.background.withValues(alpha: 0.92),
      ),
      child: CatalogOpener(
        child: Column(
          children: [
            SafeArea(
              bottom: false,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: DiscoverFilterBar(query: _query, onChanged: _setQuery),
              ),
            ),
            Expanded(
              child: NotificationListener<ScrollNotification>(
                onNotification: (n) {
                  if (n.metrics.extentAfter < 600) unawaited(_loadMore());
                  return false;
                },
                child: CustomScrollView(
                  slivers: [
                    SliverPadding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                      sliver: SliverGrid(
                        gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                          maxCrossAxisExtent: 130,
                          mainAxisSpacing: 16,
                          crossAxisSpacing: 12,
                          childAspectRatio: 0.5,
                        ),
                        delegate: SliverChildBuilderDelegate(
                          (context, i) {
                            if (_items.isEmpty) return const AspectRatio(aspectRatio: 2 / 3, child: SkeletonShape());
                            return CatalogPosterButton(media: _items[i], inLibrary: links.inLibrary.containsKey(_items[i].id));
                          },
                          childCount: _items.isEmpty && _loading ? 9 : _items.length,
                        ),
                      ),
                    ),
                    if (_loading && _items.isNotEmpty)
                      const SliverToBoxAdapter(child: Padding(padding: EdgeInsets.all(16), child: CupertinoActivityIndicator())),
                    if (_error != null && _items.isEmpty)
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.only(top: 40),
                          child: RowFailedLine(title: widget.args.title, onRetry: _reload),
                        ),
                      )
                    else if (!_loading && _items.isEmpty && _page > 0)
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.only(top: 40),
                          child: EmptyStateView(
                            icon: CupertinoIcons.line_horizontal_3_decrease_circle,
                            title: context.l10n.mediaNothingMatches,
                            message: context.l10n.mediaTryAnotherFilter,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Sort, year, season, format and genre chips (`DiscoverFilterBar`).
class DiscoverFilterBar extends StatelessWidget {
  const DiscoverFilterBar({super.key, required this.query, required this.onChanged});
  final CatalogQuery query;
  final ValueChanged<CatalogQuery> onChanged;

  static List<int> get years {
    final current = DateTime.now().year;
    return [for (var y = current + 1; y >= 1970; y--) y];
  }

  @override
  Widget build(BuildContext context) => SizedBox(
        height: 36,
        child: ListView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          children: [
            _chip(context, query.sort.label(context.l10n), false, true, [
              for (final s in CatalogSort.browsable) (s.label(context.l10n), query.sort == s, () => onChanged(query.copyWith(sort: s))),
            ]),
            _chip(context, query.year?.toString() ?? context.l10n.mediaFilterYear, query.year != null, false, [
              (context.l10n.mediaFilterAny, query.year == null, () => onChanged(query.copyWith(clearYear: true))),
              for (final y in years) ('$y', query.year == y, () => onChanged(query.copyWith(year: y))),
            ]),
            _chip(context, query.season?.title ?? context.l10n.mediaFilterSeason, query.season != null, false, [
              (context.l10n.mediaFilterAny, query.season == null, () => onChanged(query.copyWith(clearSeason: true))),
              for (final s in CatalogSeason.values)
                (
                  s.title,
                  query.season == s,
                  // A season needs a year: the current one unless one is set.
                  () => onChanged(query.copyWith(season: s, year: query.year ?? AniListQueries.season(DateTime.now()).$2)),
                ),
            ]),
            _chip(context, query.format?.title ?? context.l10n.mediaFilterFormat, query.format != null, false, [
              (context.l10n.mediaFilterAny, query.format == null, () => onChanged(query.copyWith(clearFormat: true))),
              for (final f in CatalogFormat.values) (f.title, query.format == f, () => onChanged(query.copyWith(format: f))),
            ]),
            _chip(context, query.genre ?? context.l10n.mediaFilterGenre, query.genre != null, false, [
              (context.l10n.mediaFilterAny, query.genre == null, () => onChanged(query.copyWith(clearGenre: true))),
              for (final g in AniListQueries.genres) (g, query.genre == g, () => onChanged(query.copyWith(genre: g))),
            ]),
          ],
        ),
      );

  Widget _chip(BuildContext context, String title, bool filled, bool tinted, List<(String, bool, VoidCallback)> options) {
    final palette = context.palette;
    final fg = filled ? palette.onPrimary : (tinted ? palette.primary : palette.onSurface);
    final bg = filled
        ? palette.primary
        : (tinted ? palette.primary.withValues(alpha: 0.14) : palette.onSurface.withValues(alpha: 0.07));
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: GestureDetector(
        onTap: () => showYorinMenu(context, [for (final (label, selected, action) in options) YorinMenuAction(label: selected ? '✓ $label' : label, selected: selected, onTap: () { action(); })]),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          decoration: ShapeDecoration(shape: const StadiumBorder(), color: bg),
          alignment: Alignment.center,
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Text(title, style: IosType.subheadline.semibold.copyWith(color: fg)),
            const SizedBox(width: 4),
            Icon(CupertinoIcons.chevron_down, size: 10, color: fg),
          ]),
        ),
      ),
    );
  }
}
