// Ids for a CloudStream engine title (iOS `EngineTitleIDsTests`, `StremioTests` for `cinemetaMatch` and `imdbRef`): the
// meta's IMDb id is used, `cs3:` is never one, and Cinemeta's name and year match fills in once per session.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/domain/media/media_http.dart';
import 'package:yorin/features/media_providers/nuvio_plugins.dart' show ExternalIdStore;
import 'package:yorin/features/media_sources/engine_title_ids.dart';
import 'package:yorin/features/stremio/core/stremio_library.dart';
import 'package:yorin/features/stremio/core/stremio_models.dart';

class _NoHttp extends MediaHttp {
  @override
  Future<MediaHttpResponse> get(String url, {Map<String, String> headers = const {}}) => throw const MediaHttpException('no network');
}

class _Ids implements ExternalIdStore {
  final stored = <int, Map<String, String>>{};
  @override
  Future<Map<String, String>> externalIds(int mediaId) async => {...?stored[mediaId]};
  @override
  Future<void> setExternalIds(int mediaId, Map<String, String> ids) async => stored[mediaId] = {...?stored[mediaId], ...ids};
}

List<int> _search(List<Map<String, Object?>> metas) => utf8.encode(jsonEncode({'metas': metas}));

void main() {
  tearDown(() {
    EngineTitleIds.searcher = null;
    EngineTitleIds.forgetSession();
  });

  group('engine-only ids', () {
    test('cs3 and other add-on ids are engine-only; IMDb and Kitsu ids are not', () {
      expect(StremioLibrary.hasEngineOnlyId(const StremioRef('series', 'cs3:ext:abc:1:2')), isTrue);
      expect(StremioLibrary.hasEngineOnlyId(const StremioRef('series', 'tt1:1:2')), isFalse);
      expect(StremioLibrary.hasEngineOnlyId(const StremioRef('series', 'kitsu:5:1')), isFalse);
    });

    test('the IMDb form of an engine id takes the id\'s own season and episode, else the given ones', () {
      expect(StremioLibrary.imdbRef(const StremioRef('movie', 'cs3:x:y'), imdb: 'tt9', number: 1), const StremioRef('movie', 'tt9'));
      expect(
        StremioLibrary.imdbRef(const StremioRef('series', 'cs3:x:abc:2:7'), imdb: 'tt9', number: 1)?.id,
        'tt9:2:7',
      );
      expect(StremioLibrary.imdbRef(const StremioRef('series', 'cs3:x:abc'), imdb: 'tt9', season: 3, number: 4)?.id, 'tt9:3:4');
      expect(StremioLibrary.imdbRef(const StremioRef('series', 'cs3:x:abc'), imdb: 'tt9', number: 0)?.id, 'tt9:1:1');
      // A cs3 id is never an IMDb id, an IMDb or Kitsu title needs no other form, and no id gives none.
      expect(StremioLibrary.imdbRef(const StremioRef('series', 'cs3:x:abc'), imdb: 'cs3:x:abc', number: 1), isNull);
      expect(StremioLibrary.imdbRef(const StremioRef('series', 'tt1:1:2'), imdb: 'tt9', number: 1), isNull);
      expect(StremioLibrary.imdbRef(const StremioRef('series', 'kitsu:5:1'), imdb: 'tt9', number: 1), isNull);
      expect(StremioLibrary.imdbRef(const StremioRef('series', 'cs3:x:abc'), imdb: null, number: 1), isNull);
    });
  });

  group('Cinemeta match', () {
    final metas = [
      {'type': 'movie', 'id': 'tt1', 'name': 'Tulsa King', 'releaseInfo': '2022'},
      {'type': 'series', 'id': 'tt16358384', 'name': 'Tulsa King', 'releaseInfo': '2022–', 'moviedb_id': 153312},
    ];

    test('the same type, a year within one and an equal normalized name', () {
      final hit = StremioLibrary.cinemetaMatch(_search(metas), name: 'tulsa  king', year: 2023, movie: false);
      expect(hit, (imdb: 'tt16358384', tmdb: 153312));
      expect(StremioLibrary.cinemetaMatch(_search(metas), name: 'Tulsa King', year: 2022, movie: true)?.imdb, 'tt1');
    });

    test('no year, a year two apart, another name or another type finds nothing', () {
      expect(StremioLibrary.cinemetaMatch(_search(metas), name: 'Tulsa King', year: null, movie: false), isNull);
      expect(StremioLibrary.cinemetaMatch(_search(metas), name: 'Tulsa King', year: 2025, movie: false), isNull);
      expect(StremioLibrary.cinemetaMatch(_search(metas), name: 'Tulsa', year: 2022, movie: false), isNull);
      expect(
        StremioLibrary.cinemetaMatch(_search([metas.first]), name: 'Tulsa King', year: 2022, movie: false),
        isNull,
      );
    });

    test('case, accents, "&", punctuation and a leading "the" do not matter', () {
      expect(StremioLibrary.normalizedTitle('The Pokémon & Friends!'), StremioLibrary.normalizedTitle('pokemon and friends'));
      expect(StremioLibrary.normalizedTitle('The'), 'the');
    });
  });

  group('the ids a title is asked with', () {
    test('an unsaved title is found once and kept for the session; a miss is not searched again', () async {
      var calls = 0;
      EngineTitleIds.searcher = (name, year, movie) async {
        calls++;
        return name == 'Nope' ? null : (imdb: 'tt16358384', tmdb: 153312);
      };
      Future<EngineTitleFound?> resolve(String name) =>
          EngineTitleIds.resolve(http: _NoHttp(), key: 'series/cs3:x:$name', name: name, year: 2022, movie: false);
      expect(await resolve('Tulsa'), (imdb: 'tt16358384', tmdb: 153312));
      expect(await resolve('Tulsa'), (imdb: 'tt16358384', tmdb: 153312));
      expect(await resolve('Nope'), isNull);
      expect(await resolve('Nope'), isNull);
      expect(calls, 2);
    });

    test('a saved title gets the ids stored without replacing what it has', () async {
      final ids = _Ids()..stored[7] = {'tmdb': '1'};
      EngineTitleIds.searcher = (_, _, _) async => (imdb: 'tt16358384', tmdb: 153312);
      await EngineTitleIds.resolve(http: _NoHttp(), ids: ids, key: 'k', mediaId: 7, name: 'Tulsa King', year: 2022, movie: false);
      expect(ids.stored[7], {'tmdb': '1', 'imdb': 'tt16358384'});
    });

    test('the stored IMDb id is used as it is; a cs3 id stored as one is ignored and searched', () async {
      var calls = 0;
      EngineTitleIds.searcher = (_, _, _) async {
        calls++;
        return (imdb: 'tt16358384', tmdb: 153312);
      };
      const ref = StremioRef('series', 'cs3:x:abc:1:2');
      final meta = await EngineTitleIds.askIds(
        http: _NoHttp(),
        ids: _Ids()..stored[1] = {'imdb': 'tt5', 'tmdb': '9'},
        mediaId: 1,
        ref: ref,
        titleKey: 'series/cs3:x:abc',
        name: 'Tulsa King',
        year: 2022,
        number: 2,
      );
      expect((meta.imdb, meta.tmdb, meta.via, meta.shared?.id), ('tt5', 9, 'meta', 'tt5:1:2'));
      expect(calls, 0);

      final found = await EngineTitleIds.askIds(
        http: _NoHttp(),
        ids: _Ids()..stored[2] = {'imdb': 'cs3:x:abc'},
        mediaId: 2,
        ref: ref,
        titleKey: 'series/cs3:x:abc',
        name: 'Tulsa King',
        year: 2022,
        number: 2,
      );
      expect((found.imdb, found.tmdb, found.via, found.shared?.id), ('tt16358384', 153312, 'cinemeta', 'tt16358384:1:2'));
      expect(calls, 1);
    });

    test('an IMDb title is not searched, and an engine title with no match leaves the other providers out', () async {
      var calls = 0;
      EngineTitleIds.searcher = (_, _, _) async {
        calls++;
        return null;
      };
      final plain = await EngineTitleIds.askIds(
        http: _NoHttp(),
        ref: const StremioRef('series', 'tt1:1:2'),
        titleKey: 'k1',
        name: 'A',
        year: 2020,
        number: 2,
      );
      expect((plain.imdb, plain.shared, calls), (null, null, 0));
      final none = await EngineTitleIds.askIds(
        http: _NoHttp(),
        ref: const StremioRef('movie', 'cs3:x:y'),
        titleKey: 'k2',
        name: 'A',
        year: 2020,
        number: 1,
      );
      expect((none.imdb, none.shared, none.via, calls), (null, null, 'none', 1));
    });
  });
}
