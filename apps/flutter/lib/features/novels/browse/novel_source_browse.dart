/// One plugin's listing (iOS `NovelSourceBrowseView`): Popular, Latest and Search, with the plugin's filters in a
/// sheet, its settings behind the ellipsis, a failure with Retry and the browser check.
library;

import '../../sources/source_group_rows.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/db/novel_records.dart';
import '../../../data/db/providers.dart';
import '../../../design/theme.dart';
import '../../../design/tokens.dart';
import '../../../design/widgets/grouped_section.dart';
import '../../../design/widgets/ios_type.dart';
import '../../../design/widgets/large_title_page.dart';
import '../../../design/widgets/search_field.dart';
import '../../../design/widgets/states.dart';
import '../../../sources/novel/novel_models.dart';
import '../../../sources/novel/novel_settings.dart';
import '../../sources/sheet_frame.dart';
import '../details/novel_catalog_service.dart';
import '../library/novel_components.dart';
import '../novels_routes.dart';
import 'novel_hub.dart';
import 'novel_plugin_settings_sheet.dart';
import '../../browse/browse_prefs.dart' show BrowseKeys, intSettingProvider;
import '../../../sources/novel/novel_site.dart';
import '../../../design/widgets/bottom_inset.dart';
import '../../../design/widgets/yorin_menu.dart';
import '../../../l10n/l10n.dart';

enum NovelBrowseTab {
  popular,
  latest,
  search;

  String title(L10n l10n) => switch (this) {
        popular => l10n.novelsBrowsePopular,
        latest => l10n.novelsBrowseLatest,
        search => l10n.novelsBrowseSearch,
      };
}

class NovelBrowseState {
  const NovelBrowseState({
    this.tab = NovelBrowseTab.popular,
    this.query = '',
    this.items = const [],
    this.loading = false,
    this.hasMore = true,
    this.failure,
    this.definitions = const [],
    this.filterValues = const {},
    this.site = '',
    this.page = 1,
    this.generation = 0,
  });

  final NovelBrowseTab tab;
  final String query;
  final List<NovelItem> items;
  final bool loading;
  final bool hasMore;
  final NovelLoadFailure? failure;
  final List<NovelFilterDefinition> definitions;
  final Map<String, Object?> filterValues;
  final String site;
  final int page;
  final int generation;

  int get activeFilterCount => NovelFilterDefinition.changed(filterValues, definitions).length;

  NovelBrowseState copyWith({
    NovelBrowseTab? tab,
    String? query,
    List<NovelItem>? items,
    bool? loading,
    bool? hasMore,
    NovelLoadFailure? failure,
    bool clearFailure = false,
    List<NovelFilterDefinition>? definitions,
    Map<String, Object?>? filterValues,
    String? site,
    int? page,
    int? generation,
  }) =>
      NovelBrowseState(
        tab: tab ?? this.tab,
        query: query ?? this.query,
        items: items ?? this.items,
        loading: loading ?? this.loading,
        hasMore: hasMore ?? this.hasMore,
        failure: clearFailure ? null : (failure ?? this.failure),
        definitions: definitions ?? this.definitions,
        filterValues: filterValues ?? this.filterValues,
        site: site ?? this.site,
        page: page ?? this.page,
        generation: generation ?? this.generation,
      );
}

/// The listing's state and loading (iOS `NovelSourceBrowseModel`).
class NovelBrowseNotifier extends Notifier<NovelBrowseState> {
  NovelBrowseNotifier(this.sourceId);
  final int sourceId;

  @override
  NovelBrowseState build() => const NovelBrowseState();

  void setTab(NovelBrowseTab tab) {
    if (tab == state.tab) return;
    state = state.copyWith(tab: tab);
    if (tab != NovelBrowseTab.search || state.query.trim().isNotEmpty) reload();
  }

  void setQuery(String query) => state = state.copyWith(query: query);

  /// Search submitted: the Search list for [query].
  void search(String query) {
    state = state.copyWith(query: query, tab: NovelBrowseTab.search);
    reload();
  }

  void applyFilters(Map<String, Object?> values) {
    state = state.copyWith(filterValues: values);
    reload();
  }

  Future<void> reload() async {
    state = state.copyWith(generation: state.generation + 1, items: const [], page: 1, hasMore: true, clearFailure: true, loading: false);
    await loadMore();
  }

  Future<void> loadMore() async {
    if (state.loading || !state.hasMore) return;
    if (state.tab == NovelBrowseTab.search && state.query.trim().isEmpty) {
      state = state.copyWith(hasMore: false);
      return;
    }
    state = state.copyWith(loading: true);
    final mine = state.generation;
    final hub = ref.read(novelHubProvider);
    final sourceState = ref.read(novelSourceStateProvider);
    try {
      final plugin = await hub.plugin(sourceId);
      var definitions = state.definitions;
      var values = state.filterValues;
      if (definitions.isEmpty && values.isEmpty) {
        definitions = NovelFilterDefinition.definitions(plugin.description.filters);
        values = {for (final d in definitions) d.key: d.defaultValue};
      }
      final site = NovelEffectiveSite.site(declared: plugin.description.site, known: [for (final i in state.items.take(5)) i.path]);
      final List<NovelItem> fetched;
      if (state.tab == NovelBrowseTab.search) {
        fetched = await plugin.searchNovels(state.query, state.page);
      } else {
        fetched = await plugin.popularNovels(
          state.page,
          showLatest: state.tab == NovelBrowseTab.latest,
          filters: NovelFilterDefinition.changed(values, definitions),
        );
      }
      if (!ref.mounted || mine != state.generation) return;
      final known = {for (final i in state.items) i.path};
      final fresh = [for (final i in fetched) if (!known.contains(i.path)) i];
      state = state.copyWith(
        items: [...state.items, ...fresh],
        hasMore: fresh.isNotEmpty,
        page: state.page + 1,
        definitions: definitions,
        filterValues: values,
        site: site,
        loading: false,
      );
      await sourceState.record(sourceId);
    } catch (error) {
      if (!ref.mounted || mine != state.generation) return;
      final site = state.site.isEmpty ? hub.effectiveSite(sourceId) : state.site;
      final failure = NovelLoadFailure.from(error, site: site);
      state = state.copyWith(failure: failure, hasMore: false, loading: false);
      await sourceState.record(sourceId, check: failure.challenge);
    }
  }
}

final novelBrowseProvider = NotifierProvider.autoDispose.family<NovelBrowseNotifier, NovelBrowseState, int>(NovelBrowseNotifier.new);

/// Opens a listing entry: it becomes a stored novel (not yet in the library) and its page fetches the details.
int? openNovelFromListing(WidgetRef ref, NovelItem item, int sourceId) {
  final record = NovelRecord(sourceId: sourceId, url: item.path, title: item.name, coverUrl: item.cover);
  return ref.read(novelRepositoryProvider).networkToLocal(record).id;
}

class NovelSourceBrowseScreen extends ConsumerStatefulWidget {
  const NovelSourceBrowseScreen({super.key, required this.sourceId});
  final int sourceId;

  @override
  ConsumerState<NovelSourceBrowseScreen> createState() => _NovelSourceBrowseScreenState();
}

class _NovelSourceBrowseScreenState extends ConsumerState<NovelSourceBrowseScreen> {
  final _search = TextEditingController();

  @override
  void initState() {
    super.initState();
    Future.microtask(() {
      if (!mounted) return;
      ref.read(intSettingProvider(BrowseKeys.lastNovel).notifier).set(widget.sourceId);
      ref.read(novelBrowseProvider(widget.sourceId).notifier).reload();
    });
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  NovelBrowseNotifier get _model => ref.read(novelBrowseProvider(widget.sourceId).notifier);

  Future<void> _openCheck(Uri url) async {
    await openNovelWebPage(ref, url, check: true);
    if (mounted) _model.reload();
  }

  Future<void> _openFilters(NovelBrowseState state) async {
    final values = await showSourcesSheet<Map<String, Object?>>(
      context,
      title: context.l10n.novelsBrowseFilters,
      heightFactor: 0.85,
      doneLabel: context.l10n.commonCancel,
      builder: (_) => _FilterSheet(definitions: state.definitions, initial: state.filterValues),
    );
    if (values != null && mounted) _model.applyFilters(values);
  }

  Future<void> _openSettings() async {
    await showNovelPluginSettings(context, ref, widget.sourceId, onChange: () async {
      await ref.read(novelHubProvider).reloadPlugin(widget.sourceId);
      if (mounted) _model.reload();
    });
  }

  @override
  Widget build(BuildContext context) {
    final id = widget.sourceId;
    final state = ref.watch(novelBrowseProvider(id));
    final hub = ref.watch(novelHubProvider);
    ref.watch(novelPluginScanProvider);
    final palette = context.palette;
    final hasSettings = ref.watch(novelPluginFactsProvider(id)).value != null;
    final tools = <Widget>[
      // iOS: the ellipsis `Menu` (a pull-down with Settings) comes before Filters.
      if (hasSettings)
        Builder(
          builder: (anchor) => CupertinoButton(
            padding: EdgeInsets.zero,
            minimumSize: const Size(36, 36),
            onPressed: () => showYorinMenu(anchor, [
              YorinMenuAction(label: context.l10n.novelsBrowseSettings, icon: CupertinoIcons.gear, symbol: 'gearshape', onTap: _openSettings),
            ]),
            child: Semantics(label: context.l10n.novelsBrowseMore, child: Icon(CupertinoIcons.ellipsis_circle, size: 24, color: palette.primary)),
          ),
        ),
      if (state.definitions.isNotEmpty)
        CupertinoButton(
          padding: EdgeInsets.zero,
          minimumSize: const Size(36, 36),
          onPressed: () => _openFilters(state),
          child: Semantics(
            label: context.l10n.novelsBrowseFilters,
            value: state.activeFilterCount > 0 ? context.l10n.novelsBrowseFiltersActive(state.activeFilterCount) : null,
            child: Icon(
              state.activeFilterCount > 0 ? CupertinoIcons.line_horizontal_3_decrease_circle_fill : CupertinoIcons.line_horizontal_3_decrease_circle,
              size: 24,
              color: palette.primary,
            ),
          ),
        ),
    ];
    return InlineTitlePage(
      title: hub.sourceName(id),
      titleWidget: SourceLanguageTitle(sourceId: id, kind: SourceTitleKind.novel, title: hub.sourceName(id)),
      trailing: tools.isEmpty ? null : Row(mainAxisSize: MainAxisSize.min, children: tools),
      child: SafeArea(
        bottom: false,
        child: CustomScrollView(
          slivers: [
            // iOS `.searchable`: the bar's search field, above the Popular | Latest | Search control.
            SliverToBoxAdapter(
              child: SearchFieldRow(
                controller: _search,
                placeholder: context.l10n.novelsBrowseSearch,
                onSubmitted: _model.search,
              ),
            ),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(Spacing.l, 8, Spacing.l, 8),
                child: CupertinoSlidingSegmentedControl<NovelBrowseTab>(
                  groupValue: state.tab,
                  backgroundColor: palette.onSurface.withValues(alpha: 0.08),
                  children: {
                    for (final tab in NovelBrowseTab.values)
                      tab: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Text(tab.title(context.l10n), style: IosType.footnote.semibold.copyWith(color: palette.onSurface)),
                      ),
                  },
                  onValueChanged: (tab) {
                    if (tab != null) _model.setTab(tab);
                  },
                ),
              ),
            ),
            ..._results(state),
            SliverPadding(padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom + 24)),
          ],
        ),
      ),
    );
  }

  List<Widget> _results(NovelBrowseState state) {
    if (state.items.isEmpty && state.loading) {
      return const [SliverToBoxAdapter(child: NovelSkeletonGrid(browse: true))];
    }
    if (state.failure != null && state.items.isEmpty) {
      return [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.only(top: 24),
            child: NovelErrorView(failure: state.failure!, retry: _model.reload, openWebView: _openCheck),
          ),
        ),
      ];
    }
    if (state.items.isEmpty) {
      final searching = state.tab == NovelBrowseTab.search;
      return [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.only(top: 40),
            child: EmptyStateView(
              icon: CupertinoIcons.search,
              title: searching ? context.l10n.novelsBrowseSearchSource : context.l10n.novelsBrowseNothingHere,
              message: searching ? context.l10n.novelsBrowseTypeTitle : context.l10n.novelsBrowseListEmpty,
            ),
          ),
        ),
      ];
    }
    return [
      SliverPadding(
        padding: const EdgeInsets.symmetric(horizontal: 10),
        sliver: SliverGrid.builder(
          gridDelegate: const NovelGridDelegate(minWidth: 110, maxWidth: 400, spacing: 10, runSpacing: 12, captionLines: 2),
          itemCount: state.items.length,
          itemBuilder: (context, i) {
            final item = state.items[i];
            if (i == state.items.length - 1) Future.microtask(_model.loadMore);
            return _ListingCell(
              item: item,
              sourceId: widget.sourceId,
              site: state.site,
              onTap: () {
                final novelId = openNovelFromListing(ref, item, widget.sourceId);
                if (novelId != null) pushNovelDetails(context, novelId);
              },
            );
          },
        ),
      ),
      if (state.loading) const SliverToBoxAdapter(child: LoadingView()),
      if (state.failure != null && state.items.isNotEmpty)
        SliverToBoxAdapter(child: ErrorStateView(message: state.failure!.message, onRetry: _model.reload)),
    ];
  }
}

class _ListingCell extends StatelessWidget {
  const _ListingCell({required this.item, required this.sourceId, required this.site, required this.onTap});
  final NovelItem item;
  final int sourceId;
  final String site;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: item.name,
        excludeSemantics: true,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              NovelCover(
                title: item.name,
                coverUrl: item.cover,
                headers: site.isEmpty ? const {} : {'Referer': site},
                lookup: NovelCoverLookup.card(sourceId: sourceId, path: item.path, name: item.name),
              ),
              const SizedBox(height: 6),
              Text(
                item.name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: IosType.subheadline.medium.copyWith(color: context.palette.onSurface, height: 1.25),
              ),
            ],
          ),
        ),
      );
}

/// The plugin's filters: pickers, switches, checkbox groups (include/exclude) and text fields.
class _FilterSheet extends StatefulWidget {
  const _FilterSheet({required this.definitions, required this.initial});
  final List<NovelFilterDefinition> definitions;
  final Map<String, Object?> initial;

  @override
  State<_FilterSheet> createState() => _FilterSheetState();
}

class _FilterSheetState extends State<_FilterSheet> {
  late final Map<String, Object?> _values = {...widget.initial};
  final _controllers = <String, TextEditingController>{};

  @override
  void dispose() {
    for (final c in _controllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  List<String> _list(Object? value) => value is List ? [for (final v in value) if (v is String) v] : <String>[];

  String _string(NovelFilterDefinition d) => (_values[d.key] ?? d.defaultValue) is String ? (_values[d.key] ?? d.defaultValue)! as String : '';

  void _reset() => setState(() {
        for (final d in widget.definitions) {
          _values[d.key] = d.defaultValue;
          _controllers[d.key]?.text = d.defaultValue is String ? d.defaultValue! as String : '';
        }
      });

  Widget _row(BuildContext context, {required String title, Widget? trailing, VoidCallback? onTap}) {
    final palette = context.palette;
    return PressableRow(
      onTap: onTap,
      child: Row(
        children: [
          Expanded(child: Text(title, style: IosType.body.copyWith(color: palette.onSurface))),
          ?trailing,
        ],
      ),
    );
  }

  Future<void> _pick(NovelFilterDefinition d) async {
    final choice = await showYorinChoices<String>(context, [for (final o in d.options) YorinMenuChoice(value: o.value, label: o.label, selected: o.value == _string(d))]);
    if (choice != null) setState(() => _values[d.key] = choice);
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return ListView(
      padding: const EdgeInsets.only(top: 12, bottom: 32).plusBottomInset(context),
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: Spacing.l),
          child: Row(
            children: [
              CupertinoButton(
                padding: EdgeInsets.zero,
                minimumSize: const Size(44, 36),
                onPressed: _reset,
                child: Text(context.l10n.novelsBrowseReset, style: IosType.body.copyWith(color: palette.primary)),
              ),
              const Spacer(),
              CupertinoButton(
                padding: EdgeInsets.zero,
                minimumSize: const Size(44, 36),
                onPressed: () => Navigator.of(context).pop(_values),
                child: Text(context.l10n.novelsBrowseApply, style: IosType.body.semibold.copyWith(color: palette.primary)),
              ),
            ],
          ),
        ),
        for (final d in widget.definitions) _definition(context, d),
      ],
    );
  }

  Widget _definition(BuildContext context, NovelFilterDefinition d) {
    final palette = context.palette;
    switch (d.kind) {
      case NovelFilterKind.picker:
        final current = d.options.where((o) => o.value == _string(d)).firstOrNull;
        return GroupedSection(children: [
          _row(
            context,
            title: d.label,
            onTap: () => _pick(d),
            trailing: Text(current?.label ?? '', style: IosType.body.copyWith(color: palette.secondaryText)),
          ),
        ]);
      case NovelFilterKind.toggle:
        return GroupedSection(children: [
          SwitchRow(
            title: d.label,
            value: _values[d.key] == true,
            onChanged: (on) => setState(() => _values[d.key] = on),
          ),
        ]);
      case NovelFilterKind.text:
        final controller = _controllers.putIfAbsent(d.key, () => TextEditingController(text: _string(d)));
        return GroupedSection(children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Spacing.l),
            child: CupertinoTextField(
              controller: controller,
              placeholder: d.label,
              autocorrect: false,
              decoration: null,
              style: IosType.body.copyWith(color: palette.onSurface),
              placeholderStyle: IosType.body.copyWith(color: palette.secondaryText),
              padding: const EdgeInsets.symmetric(vertical: 13),
              onChanged: (text) => _values[d.key] = text,
            ),
          ),
        ]);
      case NovelFilterKind.checkbox:
        final chosen = _list(_values[d.key]);
        return GroupedSection(header: d.label, children: [
          for (final o in d.options)
            SwitchRow(
              title: o.label,
              value: chosen.contains(o.value),
              onChanged: (on) => setState(() {
                final next = [...chosen]..remove(o.value);
                if (on) next.add(o.value);
                _values[d.key] = next;
              }),
            ),
        ]);
      case NovelFilterKind.excludable:
        final value = _values[d.key];
        final map = value is Map ? value : const {};
        final include = _list(map['include']);
        final exclude = _list(map['exclude']);
        return GroupedSection(header: d.label, children: [
          for (final o in d.options)
            () {
              final included = include.contains(o.value);
              final excluded = exclude.contains(o.value);
              return _row(
                context,
                title: o.label,
                onTap: () => setState(() {
                  final nextInclude = [...include]..remove(o.value);
                  final nextExclude = [...exclude]..remove(o.value);
                  // Off, included, excluded: a tap moves to the next.
                  if (!included && !excluded) {
                    nextInclude.add(o.value);
                  } else if (included) {
                    nextExclude.add(o.value);
                  }
                  _values[d.key] = {'include': nextInclude, 'exclude': nextExclude};
                }),
                trailing: Semantics(
                  value: included ? context.l10n.novelsBrowseIncluded : (excluded ? context.l10n.novelsBrowseExcluded : context.l10n.commonOff),
                  child: Icon(
                    included ? CupertinoIcons.checkmark_circle_fill : (excluded ? CupertinoIcons.minus_circle_fill : CupertinoIcons.circle),
                    color: excluded ? const Color(0xFFFF3B30) : (included ? const Color(0xFF34C759) : palette.secondaryText),
                  ),
                ),
              );
            }(),
        ]);
    }
  }
}
