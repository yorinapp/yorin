/// Discover's rows and how they load (port of `DiscoverModel`).
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../sources/media/media_models.dart';
import '../catalog/anilist_queries.dart';
import '../catalog/catalog_matcher.dart';
import '../catalog/catalog_models.dart';
import '../catalog/catalog_providers.dart';
import 'discover_layout.dart';
import 'schedule_model.dart';
import '../../../l10n/l10n.dart';

/// The home row a source offers as its latest.
class SourceLatest {
  const SourceLatest({required this.sourceId, this.rowId, required this.title, required this.items});
  final int sourceId;
  final String? rowId;
  final String title;
  final List<MediaItem> items;

  static final _latest = RegExp('latest|recent|new|update', caseSensitive: false);

  /// The row named like "latest", or the first with items.
  static SourceLatest? pick(List<MediaHomeSection> sections, int sourceId) {
    final rows = [for (final s in sections) if (s.items.isNotEmpty) s];
    if (rows.isEmpty) return null;
    final row = rows.where((s) => _latest.hasMatch('${s.id ?? ''} ${s.title}')).firstOrNull ?? rows.first;
    return SourceLatest(sourceId: sourceId, rowId: row.id, title: row.title, items: row.items);
  }
}

class BecauseRow {
  const BecauseRow({required this.seed, required this.state});
  final DiscoverSeed seed;
  final Loadable<List<CatalogMedia>> state;
}

class DiscoverState {
  const DiscoverState({
    this.rows = const {},
    this.airingToday = const LoadPending(),
    this.because = const [],
    this.sources = const {},
    required this.season,
  });

  final Map<DiscoverRow, Loadable<List<CatalogMedia>>> rows;
  final Loadable<List<AiringEntry>> airingToday;
  final List<BecauseRow> because;
  final Map<int, Loadable<SourceLatest>> sources;
  final (CatalogSeason, int) season;

  static const featuredCount = 6;

  Loadable<List<CatalogMedia>> get featured => switch (rows[DiscoverRow.trending] ?? const LoadPending()) {
        LoadReady<List<CatalogMedia>>(:final value) =>
          LoadReady([for (final m in value) if (m.banner != null) m].take(featuredCount).toList()),
        LoadFailed<List<CatalogMedia>>(:final message) => LoadFailed(message),
        _ => const LoadPending(),
      };

  String get seasonCaption => '${season.$1.title} ${season.$2}';

  DiscoverState copyWith({
    Map<DiscoverRow, Loadable<List<CatalogMedia>>>? rows,
    Loadable<List<AiringEntry>>? airingToday,
    List<BecauseRow>? because,
    Map<int, Loadable<SourceLatest>>? sources,
    (CatalogSeason, int)? season,
  }) =>
      DiscoverState(
        rows: rows ?? this.rows,
        airingToday: airingToday ?? this.airingToday,
        because: because ?? this.because,
        sources: sources ?? this.sources,
        season: season ?? this.season,
      );
}

final discoverModelProvider = NotifierProvider<DiscoverModel, DiscoverState>(DiscoverModel.new);

class DiscoverModel extends Notifier<DiscoverState> {
  int _generation = 0;

  @override
  DiscoverState build() {
    // The adult switch reloads everything, as on iOS; a new source only adds its own row.
    final adult = ref.watch(discoverPrefsProvider.select((p) => p.adult));
    ref.listen(animeSourcesProvider, (_, next) => _syncSources(next));
    final initial = DiscoverState(season: AniListQueries.season(DateTime.now()));
    Future.microtask(() => _reload(adult));
    return initial;
  }

  bool get _adult => ref.read(discoverPrefsProvider).adult;

  /// The source ids and names whose "Latest on …" rows exist.
  List<({int id, String name})> get sourceNames =>
      [for (final s in ref.read(animeSourcesProvider)) (id: s.id, name: s.name)];

  List<String> get allRowIds => [...DiscoverLayout.defaultOrder, for (final s in sourceNames) DiscoverLayout.sourceRowId(s.id)];

  List<String> get available => DiscoverLayout.ordered(stored: ref.read(discoverPrefsProvider).order, available: allRowIds);

  List<String> get order {
    final prefs = ref.read(discoverPrefsProvider);
    return DiscoverLayout.visible(stored: prefs.order, hidden: prefs.hidden, available: allRowIds);
  }

  String title(String id) {
    final row = DiscoverRow.parse(id);
    if (row != null) return row.title;
    final sourceId = DiscoverLayout.sourceIdOf(id);
    if (sourceId != null) {
      final name = sourceNames.where((s) => s.id == sourceId).firstOrNull?.name ?? currentL10n().mediaSourceLower;
      return currentL10n().mediaLatestOn(name);
    }
    return id;
  }

  CatalogQuery query(DiscoverRow row) {
    final adult = _adult;
    final season = state.season;
    return switch (row) {
      DiscoverRow.season => CatalogQuery(sort: CatalogSort.popularity, season: season.$1, year: season.$2, adult: adult),
      DiscoverRow.popular => CatalogQuery(sort: CatalogSort.popularity, adult: adult),
      DiscoverRow.topRated => CatalogQuery(sort: CatalogSort.score, adult: adult),
      _ => CatalogQuery(sort: CatalogSort.trending, adult: adult),
    };
  }

  /// Pull to refresh.
  Future<void> reload() => _reload(_adult);

  Future<void> _reload(bool adult) async {
    final generation = ++_generation;
    state = DiscoverState(season: AniListQueries.season(DateTime.now()));
    for (final row in DiscoverRow.catalogRows) {
      unawaited(loadRow(row, generation: generation));
    }
    unawaited(loadAiringToday(generation: generation));
    final seeds = ref.read(catalogLibraryProvider).seeds;
    state = state.copyWith(because: [for (final s in seeds) BecauseRow(seed: s, state: const LoadPending())]);
    for (final seed in seeds) {
      unawaited(loadBecause(seed, generation: generation));
    }
    _syncSources(ref.read(animeSourcesProvider), generation: generation);
  }

  bool _stale(int? generation) => generation != null && generation != _generation;

  Future<void> loadRow(DiscoverRow row, {int? generation}) async {
    state = state.copyWith(rows: {...state.rows, row: const LoadPending()});
    final result = await _load(() async => (await ref.read(aniListClientProvider).browse(query(row))).items);
    if (_stale(generation) || !ref.mounted) return;
    state = state.copyWith(rows: {...state.rows, row: result});
  }

  Future<void> loadAiringToday({int? generation}) async {
    state = state.copyWith(airingToday: const LoadPending());
    final adult = _adult;
    final (from, to) = ScheduleModel.bounds(DateTime.now());
    final result = await _load(() async {
      final list = await ref.read(aniListClientProvider).schedule(from, to);
      return [for (final e in list) if (adult || !e.media.isAdult) e];
    });
    if (_stale(generation) || !ref.mounted) return;
    state = state.copyWith(airingToday: result);
  }

  Future<void> loadBecause(DiscoverSeed seed, {int? generation}) async {
    _setBecause(seed, const LoadPending());
    final adult = _adult;
    final library = ref.read(catalogLibraryProvider).links.inLibrary;
    final result = await _load(() async {
      final list = await ref.read(aniListClientProvider).recommendations(seed.anilistId);
      return [for (final m in list) if (library[m.id] == null && (adult || !m.isAdult)) m];
    });
    if (_stale(generation) || !ref.mounted) return;
    _setBecause(seed, result);
  }

  void _setBecause(DiscoverSeed seed, Loadable<List<CatalogMedia>> value) {
    state = state.copyWith(because: [
      for (final r in state.because) r.seed == seed ? BecauseRow(seed: seed, state: value) : r,
    ]);
  }

  Future<void> loadSource(int sourceId) async {
    state = state.copyWith(sources: {...state.sources, sourceId: const LoadPending()});
    final source = ref.read(animeSourcesProvider).where((s) => s.id == sourceId).firstOrNull;
    final result = await _load(() async {
      if (source == null) throw StateError('This source is missing.');
      // A source with no home rows reads as empty, and the row is left out.
      return SourceLatest.pick(await source.host.getHome(), sourceId) ??
          SourceLatest(sourceId: sourceId, title: '', items: const []);
    });
    if (!ref.mounted) return;
    state = state.copyWith(sources: {...state.sources, sourceId: result});
  }

  void _syncSources(List<MatchableSource> installed, {int? generation}) {
    final known = state.sources.keys.toSet();
    final ids = {for (final s in installed) s.id};
    state = state.copyWith(sources: {
      for (final e in state.sources.entries) if (ids.contains(e.key)) e.key: e.value,
    });
    for (final s in installed) {
      if (!known.contains(s.id)) unawaited(loadSource(s.id));
    }
  }

  Future<Loadable<T>> _load<T>(Future<T> Function() work) async {
    try {
      return LoadReady(await work());
    } on Object catch (e) {
      return LoadFailed(e.toString());
    }
  }
}
