/// ani.zip's `mappings` for one anime: its ids on other services and the episode map (port of
/// `AniZipMappings.swift`). Fetched only when tracking needs them, and cached on disk for 7 days.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

import '../../data/db/records.dart';
import '../../domain/media/episode_mapper.dart';
import 'tracker_http.dart';

class AniZipMappings {
  const AniZipMappings({required this.ids, this.mapper});

  /// `anilist`, `mal`, `kitsu`, ... as in `media_external_id`.
  final Map<String, String> ids;
  final EpisodeMapper? mapper;

  static AniZipMappings parse(String body) {
    final decoded = jsonDecode(body);
    if (decoded is! Map) throw const EpisodeMapperException();
    final root = decoded.cast<String, Object?>();
    final raw = jsonMap(root['mappings']) ?? const {};
    const names = {
      'anilist_id': 'anilist',
      'mal_id': 'mal',
      'kitsu_id': 'kitsu',
      'anidb_id': 'anidb',
      'thetvdb_id': 'tvdb',
      'themoviedb_id': 'tmdb',
      'imdb_id': 'imdb',
    };
    final ids = <String, String>{};
    names.forEach((key, provider) {
      final value = raw[key];
      if (value is num) {
        ids[provider] = '${value is double && value == value.roundToDouble() ? value.toInt() : value}';
      } else if (value is String && value.isNotEmpty) {
        ids[provider] = value;
      }
    });
    EpisodeMapper? mapper;
    try {
      final parsed = EpisodeMapper.fromAniZip(root);
      mapper = parsed.mappings.isEmpty ? null : parsed;
    } on EpisodeMapperException {
      mapper = null;
    }
    return AniZipMappings(ids: ids, mapper: mapper);
  }
}

class AniZipClient {
  AniZipClient({required this.transport, this.directory, Millis Function()? now}) : now = now ?? nowMillis;

  static const maxAge = 7 * 24 * 3600 * 1000;

  final TrackerTransport transport;

  /// The cache folder; null keeps it in memory only (tests).
  final Directory? directory;
  final Millis Function() now;
  final Map<String, AniZipMappings> _memory = {};

  /// The query for the best known id: AniList, else MAL, else Kitsu.
  static ({String name, String value})? query(Map<String, String> ids) {
    for (final (provider, name) in const [('anilist', 'anilist_id'), ('mal', 'mal_id'), ('kitsu', 'kitsu_id')]) {
      final value = ids[provider];
      if (value != null && value.isNotEmpty) return (name: name, value: value);
    }
    return null;
  }

  /// The mappings for an anime with any of these ids; null when none is known or ani.zip has nothing.
  Future<AniZipMappings?> mappings(Map<String, String> ids) async {
    final q = query(ids);
    if (q == null) return null;
    final key = '${q.name}-${q.value}';
    final cached = _memory[key];
    if (cached != null) return cached;
    final file = directory == null ? null : File('${directory!.path}/$key.json');
    if (file != null && file.existsSync()) {
      final age = now() - file.lastModifiedSync().millisecondsSinceEpoch;
      if (age < maxAge) {
        try {
          final parsed = AniZipMappings.parse(file.readAsStringSync());
          _memory[key] = parsed;
          return parsed;
        } on Object {
          // Fetched again below.
        }
      }
    }
    try {
      final response = await transport(
        TrackerRequest('GET', Uri.parse('https://api.ani.zip/mappings').replace(queryParameters: {q.name: q.value})),
      );
      if (response.status != 200) return null;
      final parsed = AniZipMappings.parse(response.text);
      if (file != null) {
        try {
          directory!.createSync(recursive: true);
          file.writeAsStringSync(response.text);
        } on Object {
          // The cache is optional.
        }
      }
      _memory[key] = parsed;
      return parsed;
    } on Object {
      return null;
    }
  }
}

final aniZipClientProvider = FutureProvider<AniZipClient>((ref) async {
  Directory? directory;
  try {
    directory = Directory('${(await getTemporaryDirectory()).path}/anizip');
  } on Object {
    directory = null;
  }
  return AniZipClient(transport: ref.watch(trackerTransportProvider), directory: directory);
});
