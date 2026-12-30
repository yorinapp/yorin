/// Ids for a title from a CloudStream engine's catalog (`cs3:…`) whose meta gave neither `imdb_id` nor `moviedb_id`
/// (port of `App/Media/Stremio/EngineTitleIDs.swift` and the id step of `StreamJobs.stremio`). Every other add-on and
/// plugin is asked with an IMDb id: the one stored from the meta, else Cinemeta's search by name and year (kept in
/// memory for the session and stored with the entry), else they are left out.
library;

import '../../domain/media/media_http.dart';
import '../media_providers/nuvio_plugins.dart' show ExternalIdStore;
import '../stremio/core/anime_stremio.dart';
import '../stremio/core/stremio_library.dart';
import '../stremio/core/stremio_models.dart';

typedef EngineTitleFound = ({String imdb, int? tmdb});

/// What a title's providers are asked with.
class StremioAskIds {
  const StremioAskIds({this.imdb, this.tmdb, this.shared, this.via = 'none'});

  final String? imdb;
  final int? tmdb;

  /// The IMDb form of an engine title's id, for the providers that don't know the engine's own.
  final StremioRef? shared;

  /// Where the ids came from: `none`, `meta` or `cinemeta` (the log line's word).
  final String via;
}

abstract final class EngineTitleIds {
  /// Titles searched this session; a null value is a search that found nothing (not repeated).
  static final Map<String, EngineTitleFound?> _session = {};

  /// Replaces the Cinemeta search (tests).
  static Future<EngineTitleFound?> Function(String name, int? year, bool movie)? searcher;

  static void forgetSession() => _session.clear();

  /// Cinemeta's match for the title by name and year (the same type, a year within one, an equal normalized name).
  static Future<EngineTitleFound?> search(MediaHttp http, {required String name, int? year, required bool movie}) async {
    if (year == null) return null;
    final url = AnimeStremio.cinemetaSearchUrl(name, movie: movie);
    if (url == null) return null;
    try {
      final response = await http.get(url.toString()).timeout(const Duration(seconds: 8));
      if (response.status != 200) return null;
      return StremioLibrary.cinemetaMatch(response.body, name: name, year: year, movie: movie);
    } on Object {
      return null;
    }
  }

  /// The ids for the title, from the session or Cinemeta; stored with [mediaId]'s entry when it has one.
  static Future<EngineTitleFound?> resolve({
    required MediaHttp http,
    ExternalIdStore? ids,
    required String key,
    int? mediaId,
    required String name,
    int? year,
    required bool movie,
  }) async {
    if (_session.containsKey(key)) return _session[key];
    final found = await (searcher?.call(name, year, movie) ?? search(http, name: name, year: year, movie: movie));
    _session[key] = found;
    if (found != null && mediaId != null && ids != null) {
      try {
        final stored = await ids.externalIds(mediaId);
        final fresh = {'imdb': found.imdb, if (found.tmdb != null) 'tmdb': '${found.tmdb}'};
        fresh.removeWhere((k, _) => stored[k] != null);
        if (fresh.isNotEmpty) await ids.setExternalIds(mediaId, fresh);
      } on Object {
        // The ids are still used this time.
      }
    }
    return found;
  }

  /// The ids a title's add-ons and plugins are asked with (iOS `StreamJobs.stremio`): the stored IMDb and TMDB ids, and
  /// for an engine-only id the Cinemeta match when there are none.
  static Future<StremioAskIds> askIds({
    required MediaHttp http,
    ExternalIdStore? ids,
    int? mediaId,
    required StremioRef ref,
    required String titleKey,
    String? name,
    int? year,
    int? season,
    required double number,
  }) async {
    String? imdb;
    int? tmdb;
    if (mediaId != null && ids != null) {
      try {
        final stored = await ids.externalIds(mediaId);
        final candidate = stored['imdb'];
        if (candidate != null && StremioParser.isImdbId(candidate)) imdb = candidate;
        tmdb = int.tryParse(stored['tmdb'] ?? '');
      } on Object {
        // Nothing stored.
      }
    }
    var via = imdb == null ? 'none' : 'meta';
    if (StremioLibrary.hasEngineOnlyId(ref) && imdb == null) {
      final found = await resolve(
        http: http,
        ids: ids,
        key: titleKey,
        mediaId: mediaId,
        name: name ?? '',
        year: year,
        movie: ref.type == 'movie',
      );
      if (found != null) {
        imdb = found.imdb;
        tmdb ??= found.tmdb;
        via = 'cinemeta';
      }
    }
    return StremioAskIds(
      imdb: imdb,
      tmdb: tmdb,
      shared: StremioLibrary.imdbRef(ref, imdb: imdb, season: season, number: number),
      via: via,
    );
  }
}
