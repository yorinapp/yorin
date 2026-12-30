/// The anime season row (port of `AnimeSeasonRow.swift`, `AnimeSeasonsStore.swift` and `MediaDetailModel+Seasons`,
/// docs/anime-seasons.md): `S1  S2  S3`, the open season filled; movies, specials and OVAs behind a "Movies & more"
/// chip, remembered app-wide. Picking a season finds its entry on the page's source; a miss shows "Not on <source>"
/// with a search across every installed anime source.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../../data/settings/setting_keys.dart';
import '../../../data/settings/setting_value.dart' show SettingKind;
import '../../../data/settings/settings_providers.dart' show boolSettingProvider, settingsStoreProvider;
import '../../../design/theme.dart';
import '../../../design/widgets/ios_type.dart';
import '../../../domain/media/anime_seasons.dart';
import '../../../domain/media/title_similarity.dart';
import '../../../sources/media/media_models.dart' show MediaItem;
import '../catalog/catalog_matcher.dart' show MatchableSource;
import '../catalog/catalog_providers.dart';
import '../../../l10n/l10n.dart';

/// Which entry on a source is which season: remembered per (source, AniList id), misses for a day.
class AnimeSeasonHit {
  const AnimeSeasonHit({required this.url, required this.title, this.cover});
  final String url;
  final String title;
  final String? cover;
}

class AnimeSeasonSourceMap {
  /// [stored] is the saved map's JSON; [save] receives it after each new hit. Both null keep it in memory.
  AnimeSeasonSourceMap({String? stored, this.save}) {
    if (stored != null) _hits.addAll(decodeHits(stored));
  }

  /// iOS `AnimeSeasonSourceMap.defaultsKey`. The value is the native JSON (hits by `"<source>|<anilist>"`, each
  /// `{url, title, cover}`), so the iOS importer carries it over as it is. Misses last a day and are not kept.
  static const storageKey = StringKey('anime.seasons.sourceMap', SettingKind.string, '', synced: false);
  static const missLifetime = Duration(hours: 24);
  final void Function(String json)? save;
  final Map<String, AnimeSeasonHit> _hits = {};
  final Map<String, DateTime> _misses = {};

  static String _key(int sourceId, int anilistId) => '$sourceId|$anilistId';

  AnimeSeasonHit? hit(int sourceId, int anilistId) => _hits[_key(sourceId, anilistId)];

  bool missedRecently(int sourceId, int anilistId, DateTime now) {
    final at = _misses[_key(sourceId, anilistId)];
    return at != null && now.difference(at) < missLifetime;
  }

  void remember(int sourceId, int anilistId, AnimeSeasonHit hit) {
    _hits[_key(sourceId, anilistId)] = hit;
    _misses.remove(_key(sourceId, anilistId));
    save?.call(encodeHits(_hits));
  }

  void rememberMiss(int sourceId, int anilistId, DateTime now) => _misses[_key(sourceId, anilistId)] = now;

  /// The hits of a saved map (iOS `Stored`), skipping entries that don't fit.
  static Map<String, AnimeSeasonHit> decodeHits(String json) {
    final out = <String, AnimeSeasonHit>{};
    try {
      final decoded = jsonDecode(json);
      final hits = decoded is Map ? decoded['hits'] : null;
      if (hits is! Map) return out;
      for (final MapEntry(:key, :value) in hits.entries) {
        if (key is! String || value is! Map) continue;
        final url = value['url'], title = value['title'], cover = value['cover'];
        if (url is! String || title is! String) continue;
        out[key] = AnimeSeasonHit(url: url, title: title, cover: cover is String ? cover : null);
      }
    } on FormatException {
      // A damaged value starts empty.
    }
    return out;
  }

  static String encodeHits(Map<String, AnimeSeasonHit> hits) => jsonEncode({
    'hits': {
      for (final MapEntry(:key, :value) in hits.entries)
        key: {'url': value.url, 'title': value.title, 'cover': ?value.cover},
    },
  });
}

final animeSeasonSourceMapProvider = Provider<AnimeSeasonSourceMap>((ref) {
  final store = ref.read(settingsStoreProvider).value;
  if (store == null) return AnimeSeasonSourceMap();
  final stored = store.get(AnimeSeasonSourceMap.storageKey);
  return AnimeSeasonSourceMap(
    stored: stored.isEmpty ? null : stored,
    save: (json) => unawaited(store.set(AnimeSeasonSourceMap.storageKey, json)),
  );
});

/// A franchise's season row from AniList (iOS `AnimeSeasonsStore`), cached on disk for a week under every member's
/// AniList id, so any season of a franchise opens with the row at once. A walk cut short by a failed round is kept
/// for a day.
class AnimeSeasonsStore {
  AnimeSeasonsStore(this._post, {Future<File?> Function()? file, DateTime Function()? now})
    : _file = file ?? _defaultFile,
      _now = now ?? DateTime.now;

  static const lifetime = Duration(days: 7);
  static const partialLifetime = Duration(hours: 24);
  static const maxFranchises = 300;

  final Future<String> Function(String body) _post;
  final Future<File?> Function() _file;
  final DateTime Function() _now;
  Map<int, _SeasonsEntry>? _entries;
  Future<void>? _loading;
  final Map<int, Future<AnimeSeasonList?>> _inFlight = {};

  static Future<File?> _defaultFile() async {
    try {
      return File(p.join((await getApplicationCacheDirectory()).path, 'anime-seasons.json'));
    } on Object {
      return null;
    }
  }

  /// Reads the disk cache once; [cached] answers from it afterwards.
  Future<void> ready() => _loading ??= _load();

  /// The cached row for [anilistId], fresh or not; null when never fetched (or the disk cache isn't read yet).
  AnimeSeasonList? cached(int anilistId) => _entries?[anilistId]?.list;

  /// The row for [anilistId]: the cache while fresh, else the AniList walk. Null when AniList can't be reached and
  /// nothing is cached.
  Future<AnimeSeasonList?> seasons(int anilistId) async {
    await ready();
    final entry = _entries?[anilistId];
    if (entry != null && _now().difference(entry.fetchedAt) < entry.lifetime) return entry.list;
    // The callback must not return the removed future: `whenComplete` would wait on it, that is on itself.
    final list = await (_inFlight[anilistId] ??= _fetch(anilistId).whenComplete(() {
      _inFlight.remove(anilistId);
    }));
    return list ?? cached(anilistId);
  }

  /// The graph and whether the walk finished (false after a failed round), as iOS `AnimeSeasonsClient.walk`.
  Future<(AnimeFranchiseGraph, bool)> walk(int anilistId) async {
    final graph = AnimeFranchiseGraph();
    for (var round = 0; round < AnimeFranchiseGraph.maxRounds; round++) {
      final ids = graph.frontier(anilistId);
      if (ids.isEmpty) return (graph, true);
      try {
        if (!graph.merge(await _post(AnimeFranchiseGraph.body(ids.take(50).toList())))) return (graph, false);
      } on Object {
        return (graph, false);
      }
    }
    return (graph, graph.frontier(anilistId).isEmpty);
  }

  Future<AnimeSeasonList?> _fetch(int anilistId) async {
    final (graph, complete) = await walk(anilistId);
    if (graph.nodes[anilistId] == null) return null;
    final list = AnimeSeasons.build(graph, anilistId);
    await _store(list, complete ? lifetime : partialLifetime);
    return list;
  }

  Future<void> _load() async {
    final result = <int, _SeasonsEntry>{};
    try {
      final file = await _file();
      if (file != null && file.existsSync()) {
        final decoded = jsonDecode(await file.readAsString());
        if (decoded is Map) {
          for (final e in decoded.entries) {
            final id = int.tryParse('${e.key}');
            final entry = e.value is Map ? _SeasonsEntry.fromJson((e.value as Map).cast<String, Object?>()) : null;
            if (id != null && entry != null) result[id] = entry;
          }
        }
      }
    } on Object {
      // An unreadable cache is an empty one.
    }
    // Rows stored while the file was being read win over the file's.
    _entries = {...result, ...?_entries};
  }

  Future<void> _store(AnimeSeasonList list, Duration lifetime) async {
    final all = {...?_entries};
    final entry = _SeasonsEntry(fetchedAt: _now(), lifetime: lifetime, list: list);
    for (final id in list.memberIds) {
      all[id] = entry;
    }
    final franchises = <int, List<int>>{};
    for (final e in all.entries) {
      franchises.putIfAbsent(e.value.list.key ?? e.key, () => []).add(e.key);
    }
    if (franchises.length > maxFranchises) {
      final oldest = franchises.values.toList()
        ..sort((a, b) => all[a.first]!.fetchedAt.compareTo(all[b.first]!.fetchedAt));
      for (final members in oldest.take(franchises.length - maxFranchises)) {
        members.forEach(all.remove);
      }
    }
    _entries = all;
    try {
      final file = await _file();
      if (file == null) return;
      await file.parent.create(recursive: true);
      await file.writeAsString(jsonEncode({for (final e in all.entries) '${e.key}': e.value.toJson()}));
    } on Object {
      // The cache is best effort.
    }
  }
}

class _SeasonsEntry {
  const _SeasonsEntry({required this.fetchedAt, required this.lifetime, required this.list});
  final DateTime fetchedAt;
  final Duration lifetime;
  final AnimeSeasonList list;

  Map<String, Object?> toJson() => {
    'fetchedAt': fetchedAt.millisecondsSinceEpoch,
    'lifetime': lifetime.inSeconds,
    'list': list.toJson(),
  };

  static _SeasonsEntry? fromJson(Map<String, Object?> json) {
    final at = json['fetchedAt'];
    final seconds = json['lifetime'];
    final list = json['list'];
    if (at is! int || seconds is! int || list is! Map) return null;
    return _SeasonsEntry(
      fetchedAt: DateTime.fromMillisecondsSinceEpoch(at),
      lifetime: Duration(seconds: seconds),
      list: AnimeSeasonList.fromJson(list.cast<String, Object?>()),
    );
  }
}

final animeSeasonsStoreProvider = Provider<AnimeSeasonsStore>(
  (ref) => AnimeSeasonsStore((body) => ref.read(aniListClientProvider).postRaw(body)),
);

/// Finds a season of the franchise on one source by its titles, strictly (docs/anime-seasons.md, section 3).
abstract final class AnimeSeasonFinder {
  static const searchTimeout = Duration(seconds: 12);

  /// Romaji, English and the first two synonyms, at most.
  static const maxQueries = 4;

  static Future<AnimeSeasonHit?> find(
    AnimeSeason season,
    AnimeSeasonList list, {
    required MatchableSource source,
    required AnimeSeasonSourceMap map,
  }) async {
    final remembered = map.hit(source.id, season.id);
    if (remembered != null) return remembered;
    final now = DateTime.now();
    if (map.missedRecently(source.id, season.id, now)) return null;
    for (final query in season.searchTitles.take(maxQueries)) {
      List<MediaItem> items;
      try {
        items = await source.search(query).timeout(searchTimeout);
      } on Object {
        items = const [];
      }
      final match = best(season, siblings: list.all, candidates: items.take(20).toList());
      if (match != null) {
        final hit = AnimeSeasonHit(url: match.url, title: match.title, cover: match.cover);
        map.remember(source.id, season.id, hit);
        return hit;
      }
    }
    map.rememberMiss(source.id, season.id, now);
    return null;
  }

  /// How well a source title matches a season: the best of its titles against the candidate's, 0–100.
  static int score(AnimeSeason season, MediaItem item) {
    final titles = season.searchTitles;
    if (titles.isEmpty) return 0;
    return TitleSimilarity.scoreWithAlternatives(
      title: titles.first,
      alternatives: titles.skip(1).toList(),
      remoteTitle: item.title,
      remoteAlternatives: [?item.englishTitle],
    );
  }

  /// The strong match among [candidates]: strong (≥ 90), the year within one when both are known, and not a better
  /// fit for another season of the franchise. The highest score wins, then the earlier result.
  static MediaItem? best(AnimeSeason season, {required List<AnimeSeason> siblings, required List<MediaItem> candidates}) {
    MediaItem? bestItem;
    var bestScore = -1;
    for (final item in candidates) {
      final wanted = season.year;
      final raw = item.year;
      final year = raw == null || raw.length < 4 ? null : int.tryParse(raw.substring(0, 4));
      if (wanted != null && year != null && (year - wanted).abs() > 1) continue;
      final value = score(season, item);
      if (value < TitleSimilarity.strongThreshold) continue;
      var other = 0;
      for (final s in siblings) {
        if (s.id == season.id) continue;
        final v = score(s, item);
        if (v > other) other = v;
      }
      if (other > value) continue;
      if (value > bestScore) {
        bestItem = item;
        bestScore = value;
      }
    }
    return bestItem;
  }
}

const _showExtrasKey = BoolKey('anime.seasons.showExtras', SettingKind.bool, false, synced: false);

/// `S1  S2  S3`, the open season filled, then "Movies & more".
class AnimeSeasonRow extends ConsumerStatefulWidget {
  const AnimeSeasonRow({
    super.key,
    required this.list,
    required this.current,
    required this.searching,
    required this.onSelect,
  });

  final AnimeSeasonList list;
  final int? current;
  final int? searching;
  final ValueChanged<AnimeSeason> onSelect;

  @override
  ConsumerState<AnimeSeasonRow> createState() => _AnimeSeasonRowState();
}

class _AnimeSeasonRowState extends ConsumerState<AnimeSeasonRow> {
  final _currentKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final ctx = _currentKey.currentContext;
      if (ctx != null) Scrollable.ensureVisible(ctx, alignment: 0.5);
    });
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final list = widget.list;
    final currentIsExtra = list.extras.any((s) => s.id == widget.current);
    final showExtras = ref.watch(boolSettingProvider(_showExtrasKey));
    final extrasShown = showExtras || currentIsExtra;
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 20),
        child: Row(children: [
          for (final s in list.seasons) _chip(context, s),
          if (list.extras.isNotEmpty) ...[
            if (extrasShown) ...[
              Container(
                width: 1,
                height: 20,
                margin: const EdgeInsets.symmetric(horizontal: 2),
                color: palette.onSurface.withValues(alpha: 0.15),
              ),
              const SizedBox(width: 8),
              for (final s in list.extras) _chip(context, s),
            ],
            if (!currentIsExtra) _extrasToggle(context, shown: extrasShown),
          ],
        ]),
      ),
    );
  }

  Widget _chip(BuildContext context, AnimeSeason season) {
    final palette = context.palette;
    final selected = season.id == widget.current;
    return Padding(
      key: selected ? _currentKey : null,
      padding: const EdgeInsets.only(right: 8),
      child: Semantics(
        button: true,
        selected: selected,
        label: _accessibilityName(season, context.l10n),
        hint: season.englishTitle ?? season.title,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => widget.onSelect(season),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            decoration: ShapeDecoration(
              shape: const StadiumBorder(),
              color: selected ? palette.primary : palette.onSurface.withValues(alpha: 0.07),
            ),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              if (widget.searching == season.id) ...[
                const CupertinoActivityIndicator(radius: 6),
                const SizedBox(width: 6),
              ],
              Text(
                season.label,
                style: IosType.subheadline.semibold.copyWith(color: selected ? palette.onPrimary : palette.onSurface),
              ),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _extrasToggle(BuildContext context, {required bool shown}) {
    final palette = context.palette;
    return Semantics(
      button: true,
      label: shown ? context.l10n.mediaHideMoviesSpecials : context.l10n.mediaShowMoviesSpecials(widget.list.extras.length),
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          HapticFeedback.selectionClick();
          unawaited(ref.read(boolSettingProvider(_showExtrasKey).notifier).set(!shown));
        },
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: ShapeDecoration(
            shape: StadiumBorder(side: BorderSide(color: palette.onSurface.withValues(alpha: 0.15))),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(shown ? CupertinoIcons.chevron_left : CupertinoIcons.add, size: 13, color: palette.secondaryText),
            const SizedBox(width: 5),
            Text(shown ? context.l10n.mediaLess : context.l10n.mediaMoviesAndMore, style: IosType.subheadline.medium.copyWith(color: palette.secondaryText)),
          ]),
        ),
      ),
    );
  }

  /// "Season 3, part 2" for S3 P2; extras read their label.
  static String _accessibilityName(AnimeSeason season, L10n l10n) {
    final number = season.number;
    if (number == null) return season.label;
    final part = season.part;
    return part == null ? l10n.mediaSeasonNumber('$number') : l10n.mediaSeasonPart('$number', '$part');
  }
}

/// "Not on <source>" under the row, with a search across every installed anime source.
class AnimeSeasonMissingCard extends StatelessWidget {
  const AnimeSeasonMissingCard({
    super.key,
    required this.season,
    required this.sourceName,
    required this.searching,
    required this.onSearchOthers,
  });

  final AnimeSeason season;
  final String sourceName;
  final bool searching;
  final VoidCallback onSearchOthers;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Container(
      margin: const EdgeInsets.fromLTRB(20, 10, 20, 0),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: palette.onSurface.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(context.l10n.mediaNotOnSource(sourceName), style: IosType.subheadline.semibold.copyWith(color: palette.onSurface)),
            const SizedBox(height: 3),
            Text(
              season.englishTitle ?? season.title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: IosType.footnote.copyWith(color: palette.secondaryText),
            ),
          ]),
        ),
        const SizedBox(width: 8),
        GestureDetector(
          onTap: searching ? null : onSearchOthers,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: ShapeDecoration(shape: const StadiumBorder(), color: palette.primary),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              if (searching) ...[
                CupertinoActivityIndicator(radius: 6, color: palette.onPrimary),
                const SizedBox(width: 6),
              ],
              Text(context.l10n.mediaSearchOtherSources, style: IosType.footnote.semibold.copyWith(color: palette.onPrimary)),
            ]),
          ),
        ),
      ]),
    );
  }
}
