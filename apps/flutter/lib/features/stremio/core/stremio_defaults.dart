/// Cinemeta and OpenSubtitles v3, seeded once from these bundled manifest snapshots so they work offline at first
/// launch (port of `MediaCore/Stremio/StremioDefaults.swift`). Removing them is allowed and sticks.
library;

import 'dart:convert';

import 'stremio_manifest.dart';

/// One bundled default: its manifest URL, snapshot JSON and seed position.
class StremioDefaultSnapshot {
  const StremioDefaultSnapshot({required this.manifestUrl, required this.manifestJson, required this.position});
  final String manifestUrl;
  final String manifestJson;
  final int position;

  StremioManifest? get manifest => StremioManifest.parseText(manifestJson);
}

abstract final class StremioDefaults {
  static const cinemetaUrl = 'https://v3-cinemeta.strem.io/manifest.json';
  static const openSubtitlesUrl = 'https://opensubtitles-v3.strem.io/manifest.json';

  static final List<StremioDefaultSnapshot> snapshots = [
    StremioDefaultSnapshot(manifestUrl: cinemetaUrl, manifestJson: cinemetaManifestJson, position: 0),
    StremioDefaultSnapshot(manifestUrl: openSubtitlesUrl, manifestJson: openSubtitlesManifestJson, position: 1),
  ];

  static bool isDefault(String manifestUrl) => snapshots.any((s) => s.manifestUrl == manifestUrl);

  static const _genres = [
    'Action', 'Adventure', 'Animation', 'Biography', 'Comedy', 'Crime', 'Documentary', 'Drama', 'Family', //
    'Fantasy', 'History', 'Horror', 'Mystery', 'Romance', 'Sci-Fi', 'Sport', 'Thriller', 'War', 'Western',
  ];
  static const _seriesExtraGenres = ['Reality-TV', 'Talk-Show', 'Game-Show'];

  static List<String> _years(int from, int to) => [for (var y = from; y >= to; y--) '$y'];

  static Map<String, Object?> _catalog(
    String type,
    String id,
    String name,
    List<String> genres, {
    bool search = false,
    bool required = false,
  }) => {
    'type': type,
    'id': id,
    'genres': genres,
    'extra': [
      {'name': 'genre', 'options': genres, if (required) 'isRequired': true},
      if (search) {'name': 'search'},
      {'name': 'skip'},
    ],
    'extraSupported': [if (search) 'search', 'genre', 'skip'],
    if (required) 'extraRequired': ['genre'],
    'name': name,
  };

  /// Cinemeta's manifest as bundled (catalogs: Popular, New, Featured per type).
  static final String cinemetaManifestJson = () {
    final seriesGenres = [..._genres, ..._seriesExtraGenres];
    final map = <String, Object?>{
      'id': 'com.linvo.cinemeta',
      'version': '3.0.14',
      'description': 'The official addon for movie and series catalogs',
      'name': 'Cinemeta',
      'resources': ['catalog', 'meta', 'addon_catalog'],
      'types': ['movie', 'series'],
      'idPrefixes': ['tt'],
      'catalogs': [
        _catalog('movie', 'top', 'Popular', _genres, search: true),
        _catalog('series', 'top', 'Popular', seriesGenres, search: true),
        _catalog('movie', 'year', 'New', _years(2026, 1920), required: true),
        _catalog('series', 'year', 'New', _years(2026, 1960), required: true),
        _catalog('movie', 'imdbRating', 'Featured', _genres),
        _catalog('series', 'imdbRating', 'Featured', seriesGenres),
        {
          'type': 'series',
          'id': 'last-videos',
          'extra': [
            {'name': 'lastVideosIds', 'isRequired': true, 'optionsLimit': 100},
          ],
          'extraSupported': ['lastVideosIds'],
          'extraRequired': ['lastVideosIds'],
          'name': 'Last videos',
        },
        {
          'type': 'series',
          'id': 'calendar-videos',
          'extra': [
            {'name': 'calendarVideosIds', 'isRequired': true, 'optionsLimit': 100},
          ],
          'extraSupported': ['calendarVideosIds'],
          'extraRequired': ['calendarVideosIds'],
          'name': 'Calendar videos',
        },
      ],
      'behaviorHints': {'newEpisodeNotifications': true},
    };
    return jsonEncode(map);
  }();

  static const openSubtitlesManifestJson =
      '{"id":"org.stremio.opensubtitlesv3","version":"1.0.0","name":"OpenSubtitles v3",'
      '"description":"OpenSubtitles v3 Addon for Stremio","catalogs":[],"resources":["subtitles"],'
      '"types":["movie","series"],"idPrefixes":["tt"],'
      '"logo":"http://www.strem.io/images/addons/opensubtitles-logo.png"}';
}
