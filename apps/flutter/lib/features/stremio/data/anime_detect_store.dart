/// Which Stremio titles are anime (`docs/stremio-anime-detect.md`, port of `AnimeDetectStore.swift` and
/// `AnimeOnAdd.swift`): the domain's `AnimeDetect` steps with ani.zip and AniList asked one title at a time, the
/// answers kept on disk by IMDb id (anime 30 days, not anime 1 day, failures never).
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../../domain/media/anime_detect.dart';
import '../../../domain/media/media_http.dart';
import '../core/stremio_models.dart';
import 'stremio_hub.dart';

/// What adding a Stremio title to the library does about anime (port of `MediaCore/AnimeOnAdd.swift`).
sealed class AnimeOnAddPlan {
  const AnimeOnAddPlan();

  /// How long adding waits for the detection.
  static const wait = Duration(seconds: 3);

  /// [detection] is null when the wait ran out.
  static AnimeOnAddPlan plan(Detection? detection) => switch (detection) {
    DetectedAnime(:final animeIds) => SaveAsAnime(animeIds),
    DetectedNotAnime() || DetectedUnknown() => const SaveAsIs(),
    null => const SaveAndRecheck(),
  };

  /// [work]'s result, or null when it takes longer than [timeout] (it keeps running; its result is dropped here).
  static Future<T?> awaitAtMost<T>(Duration timeout, Future<T> Function() work) {
    final completer = Completer<T?>();
    work().then((value) {
      if (!completer.isCompleted) completer.complete(value);
    }, onError: (Object _) {
      if (!completer.isCompleted) completer.complete(null);
    });
    Timer(timeout, () {
      if (!completer.isCompleted) completer.complete(null);
    });
    return completer.future;
  }
}

/// Detected: saved as anime with its ids.
class SaveAsAnime extends AnimeOnAddPlan {
  const SaveAsAnime(this.ids);
  final AnimeIds ids;
}

/// Not anime, or the lookup failed (the page checks again when it opens): saved as it is.
class SaveAsIs extends AnimeOnAddPlan {
  const SaveAsIs();
}

/// The detection took too long: saved as it is now, moved to Anime if the detection still finds it.
class SaveAndRecheck extends AnimeOnAddPlan {
  const SaveAndRecheck();
}

class _Entry {
  _Entry({this.ids, required this.savedAt, required this.days});
  final AnimeIds? ids;
  final DateTime savedAt;
  final int days;

  bool get fresh => DateTime.now().difference(savedAt).inSeconds < days * 86400;

  Map<String, Object?> toJson() => {'ids': ids?.toJson(), 'savedAt': savedAt.millisecondsSinceEpoch, 'days': days};

  static _Entry? fromJson(Object? json) {
    if (json is! Map) return null;
    final saved = json['savedAt'];
    final days = json['days'];
    if (saved is! num || days is! num) return null;
    final ids = json['ids'];
    return _Entry(
      ids: ids is Map ? AnimeIds.fromJson(ids.cast<String, Object?>()) : null,
      savedAt: DateTime.fromMillisecondsSinceEpoch(saved.toInt()),
      days: days.toInt(),
    );
  }
}

class AnimeDetectStore {
  AnimeDetectStore({required this.http, this.file}) {
    _load();
  }

  final MediaHttp http;
  final File? file;
  final Map<String, _Entry> _entries = {};
  final Map<String, Future<Detection>> _running = {};

  /// The last lookup queued: the next one waits for it (one detection in flight per app).
  Future<void> _tail = Future.value();

  void _load() {
    final f = file;
    if (f == null) return;
    try {
      if (!f.existsSync()) return;
      final decoded = jsonDecode(f.readAsStringSync());
      if (decoded is! Map) return;
      for (final MapEntry(:key, :value) in decoded.entries) {
        final entry = _Entry.fromJson(value);
        if (entry != null && entry.fresh) _entries['$key'] = entry;
      }
    } catch (_) {}
  }

  /// The cached answer, when there is a fresh one.
  Detection? cached(String? imdbId) {
    if (imdbId == null) return null;
    final entry = _entries[imdbId];
    if (entry == null || !entry.fresh) return null;
    final ids = entry.ids;
    return ids == null ? const DetectedNotAnime() : DetectedAnime(ids);
  }

  /// The card label's question: known to be anime.
  bool isAnime(String? imdbId) => cached(imdbId)?.ids != null;

  Future<Detection> detect(DetectTitle title) async {
    final early = AnimeDetect.beforeLookup(title);
    if (early != null) return early;
    final hit = cached(title.imdbId);
    if (hit != null) return hit;
    final running = _running[title.imdbId];
    if (running != null) return running;
    final previous = _tail;
    final task = () async {
      await previous;
      return _lookup(title);
    }();
    _running[title.imdbId] = task;
    _tail = task.then<void>((_) {}, onError: (Object _) {});
    final detection = await task;
    _running.remove(title.imdbId);
    final days = detection.cacheDays;
    if (days != null) {
      _entries[title.imdbId] = _Entry(ids: detection.ids, savedAt: DateTime.now(), days: days);
      _save();
    }
    return detection;
  }

  /// Adding to the library: the detection, waited for at most [AnimeOnAddPlan.wait] (it goes on in the background
  /// after that, and its answer is cached).
  Future<AnimeOnAddPlan> planForAdding(DetectTitle title) async =>
      AnimeOnAddPlan.plan(await AnimeOnAddPlan.awaitAtMost(AnimeOnAddPlan.wait, () => detect(title)));

  /// A catalog card's title (no country there); only cards with an animation genre are worth a lookup.
  static DetectTitle? titleOf(StremioMetaPreview item) {
    if (!item.id.startsWith('tt') || (item.type != 'series' && item.type != 'movie')) return null;
    return DetectTitle(
      imdbId: item.id,
      isMovie: item.type == 'movie',
      name: item.name,
      year: AnimeDetect.year(item.releaseInfo),
      genres: item.genres,
    );
  }

  /// Looks up the cards with an animation genre in the background (cached, one at a time).
  Future<void> detectCards(List<StremioMetaPreview> items) async {
    final worth = [
      for (final item in items)
        if (titleOf(item) case final title?
            when title.genres.any((g) => const ['animation', 'anime'].contains(g.toLowerCase())) &&
                cached(title.imdbId) == null)
          title,
    ];
    for (final title in worth.take(20)) {
      await detect(title);
    }
  }

  void _save() {
    final f = file;
    if (f == null) return;
    try {
      f.parent.createSync(recursive: true);
      f.writeAsStringSync(jsonEncode({for (final e in _entries.entries) e.key: e.value.toJson()}));
    } catch (_) {}
  }

  // Lookups

  static const _timeout = Duration(seconds: 10);

  Future<Detection> _lookup(DetectTitle title) async {
    final aniZip = await _aniZip(title.imdbId);
    final decided = AnimeDetect.afterAniZip(title, aniZip);
    if (decided != null) return decided;
    return AnimeDetect.afterAniList(
      title,
      aniZipFailed: aniZip is LookupFailed,
      answer: await _aniList(title.name),
    );
  }

  Future<LookupAnswer<Map<String, Object?>>> _aniZip(String imdbId) async {
    try {
      final response = await http
          .get('https://api.ani.zip/mappings?imdb_id=${Uri.encodeQueryComponent(imdbId)}', headers: const {'Accept': 'application/json'})
          .timeout(_timeout);
      if (response.status == 404) return const LookupNotFound();
      if (response.status != 200) return const LookupFailed();
      final body = jsonDecode(response.text);
      return body is Map ? LookupFound(body.cast<String, Object?>()) : const LookupFailed();
    } catch (_) {
      return const LookupFailed();
    }
  }

  Future<LookupAnswer<List<DetectCandidate>>> _aniList(String search) async {
    try {
      final response = await http
          .send(
            MediaHttpMethod.post,
            'https://graphql.anilist.co',
            headers: const {'Content-Type': 'application/json', 'Accept': 'application/json'},
            body: Uint8List.fromList(
              utf8.encode(jsonEncode({'query': AnimeDetect.anilistQuery, 'variables': {'search': search}})),
            ),
          )
          .timeout(_timeout);
      if (response.status != 200) return const LookupFailed();
      final json = jsonDecode(response.text);
      final page = json is Map && json['data'] is Map ? (json['data'] as Map)['Page'] : null;
      final media = page is Map ? page['media'] : null;
      if (media is! List) return const LookupFailed();
      return LookupFound([
        for (final m in media)
          if (m is Map)
            ?AnimeDetect.candidate(m.cast<String, Object?>()),
      ]);
    } catch (_) {
      return const LookupFailed();
    }
  }
}

final animeDetectStoreProvider = Provider<AnimeDetectStore>((ref) {
  File? file;
  final dir = ref.watch(stremioCacheDirectoryProvider).value;
  if (dir != null) file = File(p.join(dir.parent.path, 'anime-detect-v2.json'));
  return AnimeDetectStore(http: ref.watch(stremioHttpProvider), file: file);
});
