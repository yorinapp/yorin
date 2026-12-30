/// Kitsu's mappings API (AniList/MAL id to Kitsu id) for anime add-on streams (`docs/stremio-anime.md`, port of
/// `KitsuMappingClient.swift`). Answers are cached on disk for 30 days ("no mapping" for a day); after a 429 or 5xx
/// Kitsu is left alone for 10 minutes, and one lookup per id runs at a time.
library;

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../../domain/media/media_http.dart';
import '../core/anime_stremio.dart';
import 'stremio_hub.dart';

class KitsuMappingClient {
  KitsuMappingClient({required this.http, this.directory});

  final MediaHttp http;
  final Directory? directory;
  DateTime _pausedUntil = DateTime.fromMillisecondsSinceEpoch(0);
  final Map<String, Future<KitsuEntry?>> _running = {};

  /// The Kitsu entry for an AniList id, else a MAL id; null when neither maps.
  Future<KitsuEntry?> entry({int? anilist, int? mal}) async {
    if (anilist != null) {
      final found = await _entry(AnimeSite.anilist, anilist);
      if (found != null) return found;
    }
    if (mal != null) return _entry(AnimeSite.mal, mal);
    return null;
  }

  Future<KitsuEntry?> _entry(AnimeSite site, int id) {
    final key = '${site == AnimeSite.anilist ? 'anilist' : 'mal'}-$id';
    final running = _running[key];
    if (running != null) return running;
    final task = _lookUp(site, id, key).whenComplete(() {
      _running.remove(key); // a block: returning the removed future would make whenComplete wait on itself
    });
    _running[key] = task;
    return task;
  }

  Future<KitsuEntry?> _lookUp(AnimeSite site, int id, String key) async {
    final now = DateTime.now();
    final file = directory == null ? null : File(p.join(directory!.path, '$key.json'));
    Uint8List? stale;
    if (file != null && file.existsSync()) {
      try {
        final data = file.readAsBytesSync();
        final entry = AnimeStremio.parseKitsuMapping(data);
        final maxAge = entry == null ? AnimeStremio.missMaxAge : AnimeStremio.mappingMaxAge;
        if (now.difference(file.lastModifiedSync()) < maxAge) return entry;
        stale = data;
      } catch (_) {}
    }
    KitsuEntry? fallback() => stale == null ? null : AnimeStremio.parseKitsuMapping(stale);
    if (now.isBefore(_pausedUntil)) return fallback();
    try {
      final response = await http
          .get(AnimeStremio.kitsuMappingUrl(site, id), headers: const {'Accept': AnimeStremio.kitsuAccept})
          .timeout(const Duration(seconds: 10));
      if (response.status == 429 || response.status >= 500) _pausedUntil = now.add(AnimeStremio.kitsuPause);
      if (response.status != 200) return fallback();
      if (file != null) {
        try {
          directory!.createSync(recursive: true);
          file.writeAsBytesSync(response.body, flush: true);
        } catch (_) {}
      }
      return AnimeStremio.parseKitsuMapping(response.body);
    } catch (_) {
      return fallback();
    }
  }
}

final kitsuMappingClientProvider = Provider<KitsuMappingClient>((ref) {
  final dir = ref.watch(stremioCacheDirectoryProvider).value;
  return KitsuMappingClient(
    http: ref.watch(stremioHttpProvider),
    directory: dir == null ? null : Directory(p.join(dir.parent.path, 'kitsu-mappings')),
  );
});
