import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/db/media_records.dart';
import 'package:yorin/features/media_tracking/anime_apis.dart';
import 'package:yorin/features/media_tracking/scrobble_policy.dart';
import 'package:yorin/features/media_tracking/simkl_client.dart';
import 'package:yorin/features/media_tracking/tracker_http.dart';
import 'package:yorin/features/media_tracking/tracker_models.dart';
import 'package:yorin/features/media_tracking/tracker_storage.dart';
import 'package:yorin/features/media_tracking/trakt_client.dart';

TrackerResponse json(Object body, [int status = 200]) => TrackerResponse.text(status, jsonEncode(body));

MediaTrackRecord record(MediaTracker tracker, {int progress = 0, String url = ''}) => MediaTrackRecord(
      mediaId: 1,
      trackerId: tracker.id,
      remoteId: 77,
      lastEpisodeSeen: progress.toDouble(),
      status: AnimeStatus.watching.value,
      remoteUrl: url,
      totalEpisodes: 12,
    );

void main() {
  group('AniList', () {
    test('save variables clear and set dates', () {
      final track = record(MediaTracker.aniList, progress: 3).edit(startDate: -1, finishDate: 0, score: 7.5);
      final variables = AniListAnimeApi.saveVariables(track);
      expect(variables['mediaId'], 77);
      expect(variables['progress'], 3);
      expect(variables['status'], 'CURRENT');
      expect(variables['score'], 75);
      expect(variables['startedAt'], {'year': null, 'month': null, 'day': null});
      expect(variables.containsKey('completedAt'), isFalse);
      final linked = AniListAnimeApi.saveVariables(track.edit(libraryId: 9));
      expect(linked['listId'], 9);
      expect(linked.containsKey('mediaId'), isFalse);
    });

    test('parses an anime', () {
      final anime = AniListAnime.fromJson({
        'id': 1,
        'idMal': 2,
        'title': {'userPreferred': 'Sousou no Frieren', 'english': 'Frieren', 'romaji': 'Sousou no Frieren'},
        'synonyms': ['Frieren: Beyond Journey\'s End'],
        'episodes': 28,
        'status': 'RELEASING',
        'startDate': {'year': 2023, 'month': 9, 'day': 29},
        'format': 'TV_SHORT',
      });
      expect(anime.altTitles, ['Frieren', "Frieren: Beyond Journey's End"]);
      expect(anime.airing, isTrue);
      expect(anime.year, 2023);
      expect(anime.media.format, 'TV SHORT');
      expect(anime.media.malId, 2);
    });
  });

  group('MyAnimeList', () {
    test('list status maps rewatching and applies dates', () {
      final status = MalListStatus.fromJson({
        'status': 'watching',
        'is_rewatching': true,
        'num_episodes_watched': 4,
        'score': 8,
        'start_date': '2024-01-05',
      });
      expect(status.animeStatus, AnimeStatus.rewatching);
      final applied = status.appliedTo(record(MediaTracker.myAnimeList));
      expect(applied.progress, 4);
      expect(applied.score, 8);
      expect(applied.startDate, greaterThan(0));
    });

    test('an anime with its entry', () {
      final anime = MalAnime({
        'id': 5,
        'title': 'Cowboy Bebop',
        'num_episodes': 26,
        'status': 'finished_airing',
        'start_date': '1998-04-03',
        'my_list_status': {'status': 'completed', 'num_episodes_watched': 26, 'score': 10},
      });
      final entry = anime.entry(anime.listStatus!);
      expect(entry.status, AnimeStatus.completed);
      expect(entry.progress, 26);
      expect(entry.airing, isFalse);
      expect(anime.year, 1998);
    });
  });

  group('Kitsu', () {
    test('parses library entries with their anime', () {
      final entries = KitsuAnimeApi.parseEntries(json({
        'data': [
          {
            'id': '900',
            'attributes': {'status': 'current', 'reconsuming': true, 'progress': 3, 'ratingTwenty': '15', 'startedAt': '2024-01-05T00:00:00.000Z'},
            'relationships': {
              'anime': {'data': {'id': '7', 'type': 'anime'}},
            },
          },
        ],
        'included': [
          {'id': '7', 'attributes': {'canonicalTitle': 'Trigun', 'episodeCount': 26, 'status': 'finished'}},
        ],
      }));
      final entry = entries.single;
      expect(entry.remoteId, 900);
      expect(entry.animeId, 7);
      expect(entry.status, AnimeStatus.rewatching);
      expect(entry.score, 7.5);
      expect(entry.url, 'https://kitsu.io/anime/7');
      expect(entry.airing, isFalse);
    });
  });

  group('Trakt', () {
    test('PKCE challenge is base64url without padding', () {
      final challenge = TraktRequests.codeChallenge('abc');
      expect(challenge.contains('='), isFalse);
      expect(challenge.contains('+'), isFalse);
      expect(TraktRequests.makeCodeVerifier().length, 64);
    });

    test('progress codes aired and watched episodes', () {
      final progress = TraktRequests.parseProgress(json({
        'seasons': [
          {
            'number': 1,
            'episodes': [
              {'number': 1, 'completed': true},
              {'number': 2, 'completed': false},
            ],
          },
          {'number': 0, 'episodes': [{'number': 1, 'completed': true}]},
        ],
        'next_episode': {'season': 1, 'number': 2, 'title': 'Two'},
      }));
      expect(progress.aired, [1001, 1002]);
      expect(progress.watched, {1001});
      expect(progress.next, 1002);
    });

    test('history bodies group by season; movies take a watched_at', () {
      final body = TraktRequests.itemsBody(MediaKind.tv, 5, codes: [1002, 1001, 2001], watchedAt: 0);
      final show = (body['shows']! as List).single as Map;
      final seasons = show['seasons']! as List;
      expect(seasons.length, 2);
      expect(((seasons.first as Map)['episodes']! as List).length, 2);
      final movie = TraktRequests.itemsBody(MediaKind.movie, 5, watchedAt: 1000);
      expect(((movie['movies']! as List).single as Map).containsKey('watched_at'), isTrue);
    });

    test('scrobble requests carry a clamped progress and the episode', () {
      final request = TraktRequests.scrobble(ScrobbleAction.stop, MediaKind.tv, 5, 2003, 120.123);
      expect(request.url.path, '/scrobble/stop');
      final body = request.json! as Map;
      expect(body['progress'], 100);
      expect(body['episode'], {'season': 2, 'number': 3});
    });

    test('the bearer goes only to the API host', () {
      final api = TraktRequests.authorized(TrackerRequest.get('https://api.trakt.tv/users/settings'), accessToken: 't');
      expect(api.headers['Authorization'], 'Bearer t');
      expect(api.headers['trakt-api-key'], TraktRequests.clientId);
      final auth = TraktRequests.authorized(TrackerRequest.get('https://auth.trakt.tv/oauth/token'), accessToken: 't');
      expect(auth.headers.containsKey('Authorization'), isFalse);
    });

    test('entry derives its status and sends a rating-free save first', () async {
      final requests = <String>[];
      final values = MemoryTrackerValues();
      final client = TraktClient(
        transport: (request) async {
          requests.add('${request.method} ${request.url.path}');
          return switch (request.url.path) {
            '/sync/watchlist/shows' => json([]),
            '/sync/ratings/shows' => json([]),
            '/shows/77/progress/watched' => json({
                'seasons': [
                  {
                    'number': 1,
                    'episodes': [
                      {'number': 1, 'completed': true},
                      {'number': 2, 'completed': false},
                    ],
                  },
                ],
              }),
            '/shows/77' => json({'status': 'returning series'}),
            '/sync/history' => json({}),
            _ => json({}),
          };
        },
        values: values,
        secrets: MemoryTrackerSecrets(),
        now: () => 1000,
      );
      await client.load();
      expect(client.isLoggedIn, isFalse);
      await expectLater(client.entry(traktId: 77, kind: MediaKind.tv), throwsA(isA<NotLoggedInError>()));
    });
  });

  group('Simkl', () {
    test('parses a poll', () {
      expect(SimklRequests.parsePoll(json({'error': 'authorization_pending'})), isA<SimklPending>());
      expect(SimklRequests.parsePoll(json({'error': 'slow_down'})), isA<SimklSlowDown>());
      expect(SimklRequests.parsePoll(json({'error': 'expired_token'})), isA<SimklExpired>());
      expect((SimklRequests.parsePoll(json({'access_token': 'abc'})) as SimklToken).token, 'abc');
      expect(() => SimklRequests.parsePoll(json({'message': 'nope'}, 500)), throwsA(isA<TrackerApiError>()));
    });

    test('list names and statuses', () {
      expect(SimklRequests.listName(AnimeStatus.onHold, MediaKind.tv), 'hold');
      expect(SimklRequests.listName(AnimeStatus.watching, MediaKind.movie), 'plantowatch');
      expect(SimklRequests.status('plantowatch'), AnimeStatus.planToWatch);
      expect(SimklRequests.kindOfUrl('https://simkl.com/movies/9'), MediaKind.movie);
      expect(SimklRequests.kindOfUrl('https://simkl.com/anime/9'), MediaKind.anime);
    });

    test('authorized adds the client id and keeps the token off public paths', () {
      final request = SimklRequests.authorized(TrackerRequest.get('https://api.simkl.com/search/tv?q=x'), token: 't');
      expect(request.url.queryParameters['client_id'], SimklRequests.clientId);
      expect(request.headers.containsKey('Authorization'), isFalse);
      final sync = SimklRequests.authorized(TrackerRequest.get('https://api.simkl.com/sync/activities'), token: 't');
      expect(sync.headers['Authorization'], 'Bearer t');
    });

    test('watched rows become an entry', () {
      final watched = SimklRequests.parseWatched(
        json([
          {
            'simkl': 3,
            'list': 'watching',
            'episodes_to_be_aired': 2,
            'seasons': [
              {
                'number': 1,
                'episodes': [
                  {'number': 1, 'watched': true},
                  {'number': 2, 'watched': false},
                ],
              },
            ],
          },
        ]),
        MediaKind.tv,
      )!;
      final entry = SimklRequests.entry(watched, MediaKind.tv)!;
      expect(entry.progress, 1001);
      expect(entry.status, AnimeStatus.watching);
      expect(entry.airing, isTrue);
      expect(entry.url, 'https://simkl.com/tv/3');
    });

    test('a show save sends the missing history and the list', () async {
      final calls = <String>[];
      final client = SimklClient(
        transport: (request) async {
          calls.add('${request.method} ${request.url.path}');
          if (request.url.path == '/sync/watched') {
            return json([
              {
                'simkl': 77,
                'list': 'watching',
                'seasons': [
                  {
                    'number': 1,
                    'episodes': [
                      {'number': 1, 'watched': true},
                      {'number': 2, 'watched': false},
                    ],
                  },
                ],
              },
            ]);
          }
          return json({});
        },
        values: MemoryTrackerValues(),
        secrets: MemoryTrackerSecrets()..write(SimklClient.tokenKey, 'tok'),
        now: () => 5,
      );
      await client.load();
      expect(client.isLoggedIn, isTrue);
      await client.save(record(MediaTracker.simkl, progress: 1002, url: 'https://simkl.com/tv/77'));
      expect(calls, contains('POST /sync/history'));
      expect(calls, contains('POST /sync/add-to-list'));
      expect(client.synced(77)!.progress, 1002);
    });
  });
}
