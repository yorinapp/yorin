/// The anime side of AniList, MyAnimeList and Kitsu on the shared logins (ports of `AniList+Anime.swift`,
/// `MyAnimeList+Anime.swift` and `Kitsu+Anime.swift`).
library;

import '../../data/db/media_records.dart';
import '../../data/db/records.dart';
import 'tracker_http.dart';
import 'tracker_logins.dart';
import 'tracker_models.dart';
import '../../l10n/l10n.dart';

/// Sends authorized requests: a token from the login, one refresh and retry on 401, the login marked expired when
/// that fails too, and HTTP 429 as [RateLimitedError].
class TrackerCaller {
  TrackerCaller(this.transport, this.logins);

  final TrackerTransport transport;
  final TrackerLogins logins;

  Future<TrackerResponse> send(
    MediaTracker tracker,
    TrackerRequest Function(String? token) build, {
    bool authorized = true,
    bool Function(TrackerResponse)? isUnauthorized,
  }) async {
    String? token;
    if (authorized) token = await logins.accessToken(tracker);
    var response = await transport(build(token));
    bool rejected(TrackerResponse r) => r.status == 401 || (isUnauthorized?.call(r) ?? false);
    if (authorized && rejected(response)) {
      token = await logins.accessToken(tracker, forceRefresh: true);
      response = await transport(build(token));
      if (rejected(response)) {
        logins.markExpired(tracker);
        throw LoginExpiredError(tracker);
      }
    }
    if (response.status == 429) throw RateLimitedError(tracker, retryAfter: response.retryAfter);
    return response;
  }
}

String _bearer(String? token) => 'Bearer ${token ?? ''}';

/// A date AniList takes: year, month, day.
class FuzzyDate {
  const FuzzyDate({this.year, this.month, this.day});

  factory FuzzyDate.fromJson(Object? json) {
    final map = jsonMap(json);
    return FuzzyDate(year: jsonInt(map?['year']), month: jsonInt(map?['month']), day: jsonInt(map?['day']));
  }

  final int? year;
  final int? month;
  final int? day;

  /// Milliseconds since 1970, 0 when incomplete.
  Millis get millis =>
      year == null || month == null || day == null ? 0 : DateTime(year!, month!, day!).millisecondsSinceEpoch;

  /// The input for a stored date: null leaves it alone, -1 clears it.
  static FuzzyDate? from(Millis millis) {
    if (millis == -1) return const FuzzyDate();
    if (millis <= 0) return null;
    final d = DateTime.fromMillisecondsSinceEpoch(millis);
    return FuzzyDate(year: d.year, month: d.month, day: d.day);
  }

  Map<String, Object?> toJson() => {'year': year, 'month': month, 'day': day};
}

/// An anime as AniList sends it.
class AniListAnime {
  AniListAnime({
    required this.id,
    this.idMal,
    required this.title,
    this.altTitles = const [],
    this.cover,
    this.format,
    this.status,
    this.episodes,
    this.summary,
    this.year,
  });

  factory AniListAnime.fromJson(Map<String, Object?> json) {
    final titles = jsonMap(json['title']) ?? const {};
    final preferred = jsonString(titles['userPreferred']) ?? '';
    final synonyms = [for (final s in (json['synonyms'] as List?) ?? const []) if (s is String) s];
    final names = [
      for (final key in ['romaji', 'english', 'native'])
        ?jsonString(titles[key]),
      ...synonyms,
    ];
    return AniListAnime(
      id: jsonInt(json['id']) ?? 0,
      idMal: jsonInt(json['idMal']),
      title: preferred,
      altTitles: [for (final n in names) if (n.isNotEmpty && n != preferred) n],
      cover: jsonString(jsonMap(json['coverImage'])?['large']),
      format: jsonString(json['format'])?.replaceAll('_', ' '),
      status: jsonString(json['status']),
      episodes: jsonInt(json['episodes']),
      summary: jsonString(json['description']),
      year: FuzzyDate.fromJson(json['startDate']).year,
    );
  }

  final int id;
  final int? idMal;
  final String title;
  final List<String> altTitles;
  final String? cover;
  final String? format;
  final String? status;
  final int? episodes;
  final String? summary;
  final int? year;

  String get url => 'https://anilist.co/anime/$id';

  /// `RELEASING` / `NOT_YET_RELEASED` mean the show isn't finished.
  bool? get airing => status == null ? null : (status == 'RELEASING' || status == 'NOT_YET_RELEASED');

  TrackerMedia get media => TrackerMedia(
        tracker: MediaTracker.aniList,
        id: id,
        title: title,
        cover: cover,
        format: format,
        status: status == null ? null : _capitalized(status!.replaceAll('_', ' ')),
        chapters: episodes,
        summary: summary,
        url: url,
        year: year,
        altTitles: altTitles,
        malId: idMal,
      );
}

String _capitalized(String text) => text
    .split(' ')
    .map((w) => w.isEmpty ? w : w[0].toUpperCase() + w.substring(1).toLowerCase())
    .join(' ');

class AniListAnimeApi {
  AniListAnimeApi(this.caller);

  final TrackerCaller caller;

  static const endpoint = 'https://graphql.anilist.co/';

  static const _media = 'id idMal title { userPreferred romaji english native } synonyms coverImage { large } '
      'format status episodes description startDate { year month day }';
  static const _entry = 'id status scoreRaw: score(format: POINT_100) progress private updatedAt '
      'startedAt { year month day } completedAt { year month day } media { $_media }';
  static const searchQuery =
      r'query Search($query: String) { Page (perPage: 50) { media(search: $query, type: ANIME) { ' '$_media } } }';
  static const byIdQuery = r'query ($id: Int, $idMal: Int) { Media(id: $id, idMal: $idMal, type: ANIME) { '
      '$_media } }';
  static const libraryEntryQuery = r'query ($id: Int!, $media_id: Int!) { Page { '
      r'mediaList(userId: $id, type: ANIME, mediaId: $media_id) { ' '$_entry } } }';
  static const saveMutation = r'mutation SaveAnime($listId: Int, $mediaId: Int, $progress: Int, '
      r'$status: MediaListStatus, $score: Int, $private: Boolean, $startedAt: FuzzyDateInput, '
      r'$completedAt: FuzzyDateInput) { SaveMediaListEntry (id: $listId, mediaId: $mediaId, progress: $progress, '
      r'status: $status, scoreRaw: $score, private: $private, startedAt: $startedAt, completedAt: $completedAt) '
      '{ id status progress updatedAt } }';
  static const listQuery = r'query ($userId: Int) { MediaListCollection(userId: $userId, type: ANIME) { '
      'lists { entries { $_entry } } } }';
  static const removeMutation = r'mutation ($id: Int) { DeleteMediaListEntry(id: $id) { deleted } }';

  /// Variables for [saveMutation]: the list entry id when there is one, otherwise the anime id (which adds it). A
  /// date of -1 clears it (Undo of a first episode), 0 leaves it alone.
  static Map<String, Object?> saveVariables(MediaTrackRecord track) {
    final variables = <String, Object?>{
      'progress': track.progress,
      'status': track.animeStatus.aniListName,
      'score': (track.score * 10).round(),
      'private': track.isPrivate,
    };
    final listId = track.libraryId;
    if (listId != null && listId > 0) {
      variables['listId'] = listId;
    } else {
      variables['mediaId'] = track.remoteId;
    }
    final started = FuzzyDate.from(track.startDate);
    if (started != null) variables['startedAt'] = started.toJson();
    final completed = FuzzyDate.from(track.finishDate);
    if (completed != null) variables['completedAt'] = completed.toJson();
    return variables;
  }

  Future<Map<String, Object?>> _run(String query, Map<String, Object?> variables, {bool authorized = true}) async {
    final response = await caller.send(
      MediaTracker.aniList,
      (token) => TrackerRequest.postJson(
        endpoint,
        {'query': query, 'variables': variables},
        headers: {if (token != null) 'Authorization': _bearer(token)},
      ),
      authorized: authorized,
      isUnauthorized: (r) => r.status == 400 && r.text.contains('Invalid token'),
    );
    final root = response.object;
    final errors = jsonMaps(root['errors']);
    if (errors.isNotEmpty) {
      throw TrackerApiError(jsonString(errors.first['message']) ?? currentL10n().mediaTrackerReturnedError('AniList'));
    }
    if (!response.ok) throw TrackerApiError(currentL10n().mediaTrackerReturnedHttp('AniList', response.status));
    return jsonMap(root['data']) ?? const {};
  }

  Future<List<TrackerMedia>> search(String query) async {
    final data = await _run(searchQuery, {'query': query});
    return [
      for (final m in jsonMaps(jsonMap(data['Page'])?['media'])) AniListAnime.fromJson(m).media,
    ];
  }

  /// One anime by AniList or MAL id, for auto-binding; public, so it works without a login.
  Future<AniListAnime?> anime({int? id, int? malId}) async {
    final variables = <String, Object?>{'id': ?id, 'idMal': ?malId};
    if (variables.isEmpty) return null;
    final data = await _run(byIdQuery, variables, authorized: false);
    final media = jsonMap(data['Media']);
    return media == null ? null : AniListAnime.fromJson(media);
  }

  RemoteEntry? _entryOf(Map<String, Object?> json) {
    final media = jsonMap(json['media']);
    if (media == null) return null;
    final anime = AniListAnime.fromJson(media);
    return RemoteEntry(
      tracker: MediaTracker.aniList,
      remoteId: anime.id,
      animeId: anime.id,
      libraryId: jsonInt(json['id']),
      title: anime.title,
      progress: jsonInt(json['progress']) ?? 0,
      totalEpisodes: anime.episodes ?? 0,
      status: AnimeStatus.fromAniList(jsonString(json['status']) ?? ''),
      score: (jsonInt(json['scoreRaw']) ?? 0) / 10,
      startDate: FuzzyDate.fromJson(json['startedAt']).millis,
      finishDate: FuzzyDate.fromJson(json['completedAt']).millis,
      updatedAt: (jsonInt(json['updatedAt']) ?? 0) * 1000,
      isPrivate: jsonBool(json['private']) ?? false,
      url: anime.url,
      airing: anime.airing,
      malId: anime.idMal,
      altTitles: anime.altTitles,
      cover: anime.cover,
      year: anime.year,
    );
  }

  /// The user's list entry for an anime, if any.
  Future<RemoteEntry?> entry({required int mediaId, required int userId}) async {
    final data = await _run(libraryEntryQuery, {'id': userId, 'media_id': mediaId});
    final list = jsonMaps(jsonMap(data['Page'])?['mediaList']);
    return list.isEmpty ? null : _entryOf(list.first);
  }

  /// Adds or updates; returns the list entry id and AniList's `updatedAt`.
  Future<({int listId, Millis updatedAt})> save(MediaTrackRecord track) async {
    final data = await _run(saveMutation, saveVariables(track));
    final saved = jsonMap(data['SaveMediaListEntry']) ?? const {};
    return (listId: jsonInt(saved['id']) ?? 0, updatedAt: (jsonInt(saved['updatedAt']) ?? 0) * 1000);
  }

  Future<void> remove(int listId) async {
    await _run(removeMutation, {'id': listId});
  }

  /// Every anime on the user's lists, for "Track your library".
  Future<List<RemoteEntry>> list(int userId) async {
    final data = await _run(listQuery, {'userId': userId});
    final seen = <int>{};
    final out = <RemoteEntry>[];
    for (final list in jsonMaps(jsonMap(data['MediaListCollection'])?['lists'])) {
      for (final entry in jsonMaps(list['entries'])) {
        final parsed = _entryOf(entry);
        if (parsed != null && seen.add(parsed.remoteId)) out.add(parsed);
      }
    }
    return out;
  }
}

// MARK: MyAnimeList

/// The user's entry on their MAL anime list. MAL answers with `num_episodes_watched`; the update takes
/// `num_watched_episodes`.
class MalListStatus {
  MalListStatus({
    this.status = 'watching',
    this.score = 0,
    this.episodesWatched = 0,
    this.isRewatching = false,
    this.startDate,
    this.finishDate,
    this.updatedAt,
  });

  factory MalListStatus.fromJson(Map<String, Object?> json) => MalListStatus(
        status: jsonString(json['status']) ?? 'watching',
        score: jsonInt(json['score']) ?? 0,
        episodesWatched: jsonInt(json['num_episodes_watched']) ?? 0,
        isRewatching: jsonBool(json['is_rewatching']) ?? false,
        startDate: jsonString(json['start_date']),
        finishDate: jsonString(json['finish_date']),
        updatedAt: jsonString(json['updated_at']),
      );

  final String status;
  final int score;
  final int episodesWatched;
  final bool isRewatching;
  final String? startDate;
  final String? finishDate;
  final String? updatedAt;

  AnimeStatus get animeStatus => AnimeStatus.fromMal(status, rewatching: isRewatching);

  /// Copies MAL's saved copy onto a local row.
  MediaTrackRecord appliedTo(MediaTrackRecord track) {
    final started = millisFromIso(startDate);
    final finished = millisFromIso(finishDate);
    return track.edit(
      status: animeStatus.value,
      lastEpisodeSeen: episodesWatched.toDouble(),
      score: score.toDouble(),
      startDate: track.startDate <= 0 || started > 0 ? started : null,
      finishDate: track.finishDate <= 0 || finished > 0 ? finished : null,
    );
  }
}

/// An anime as MAL's API sends it.
class MalAnime {
  MalAnime(this.json);

  final Map<String, Object?> json;

  int get id => jsonInt(json['id']) ?? 0;
  String get title => jsonString(json['title']) ?? '';
  int? get numEpisodes => jsonInt(json['num_episodes']);
  String? get status => jsonString(json['status']);
  String get url => 'https://myanimelist.net/anime/$id';
  String? get cover {
    final picture = jsonMap(json['main_picture']);
    return jsonString(picture?['large']) ?? jsonString(picture?['medium']);
  }

  int? get year => int.tryParse((jsonString(json['start_date']) ?? '').padRight(4).substring(0, 4).trim());

  MalListStatus? get listStatus {
    final map = jsonMap(json['my_list_status']);
    return map == null ? null : MalListStatus.fromJson(map);
  }

  List<String> get altTitles {
    final alt = jsonMap(json['alternative_titles']);
    final names = [
      ?jsonString(alt?['en']),
      ?jsonString(alt?['ja']),
      for (final s in (alt?['synonyms'] as List?) ?? const []) if (s is String) s,
    ];
    return [for (final n in names) if (n.isNotEmpty && n != title) n];
  }

  /// `currently_airing` / `not_yet_aired` mean it isn't finished.
  bool? get airing => status == null ? null : status != 'finished_airing';

  TrackerMedia get media {
    final episodes = numEpisodes;
    return TrackerMedia(
      tracker: MediaTracker.myAnimeList,
      id: id,
      title: title,
      cover: cover,
      format: jsonString(json['media_type'])?.replaceAll('_', ' ').toUpperCase(),
      status: status == null ? null : _capitalized(status!.replaceAll('_', ' ')),
      chapters: episodes != null && episodes > 0 ? episodes : null,
      summary: jsonString(json['synopsis']),
      url: url,
      year: year,
      altTitles: altTitles,
    );
  }

  RemoteEntry entry(MalListStatus status) => RemoteEntry(
        tracker: MediaTracker.myAnimeList,
        remoteId: id,
        animeId: id,
        title: title,
        progress: status.episodesWatched,
        totalEpisodes: numEpisodes ?? 0,
        status: status.animeStatus,
        score: status.score.toDouble(),
        startDate: millisFromIso(status.startDate),
        finishDate: millisFromIso(status.finishDate),
        updatedAt: millisFromIso(status.updatedAt),
        url: url,
        airing: airing,
        malId: id,
        altTitles: altTitles,
        cover: cover,
        year: year,
      );
}

class MalAnimeApi {
  MalAnimeApi(this.caller);

  final TrackerCaller caller;

  static const apiBase = 'https://api.myanimelist.net/v2';
  static const animeFields = 'id,title,alternative_titles,synopsis,num_episodes,main_picture,status,media_type,start_date';

  Map<String, String> _auth(String? token) => {'Authorization': _bearer(token)};

  Future<TrackerResponse> _send(TrackerRequest Function(String?) build) async {
    final response = await caller.send(MediaTracker.myAnimeList, build);
    if (!response.ok) {
      final message = jsonString(response.object['message']) ?? jsonString(response.object['error']);
      throw TrackerApiError(message == null
          ? currentL10n().mediaTrackerReturnedHttp('MyAnimeList', response.status)
          : currentL10n().mediaTrackerReturnedHttpDetail('MyAnimeList', response.status, message));
    }
    return response;
  }

  Future<List<TrackerMedia>> search(String query) async {
    if (query.startsWith('id:')) {
      final id = int.tryParse(query.substring(3));
      if (id != null) return [(await entry(id)).anime.media];
    }
    final url = Uri.parse('$apiBase/anime').replace(queryParameters: {
      'q': query.length > 64 ? query.substring(0, 64) : query,
      'nsfw': 'true',
      'fields': animeFields,
    });
    final response = await _send((t) => TrackerRequest('GET', url, headers: _auth(t)));
    return [
      for (final item in jsonMaps(response.object['data']))
        if (jsonMap(item['node']) case final node?) MalAnime(node).media,
    ];
  }

  /// The anime and the user's entry, null entry when it isn't on their list.
  Future<({MalAnime anime, RemoteEntry? entry})> entry(int animeId) async {
    final url = Uri.parse('$apiBase/anime/$animeId')
        .replace(queryParameters: {'fields': '$animeFields,my_list_status{start_date,finish_date,updated_at}'});
    final response = await _send((t) => TrackerRequest('GET', url, headers: _auth(t)));
    final anime = MalAnime(response.object);
    final status = anime.listStatus;
    return (anime: anime, entry: status == null ? null : anime.entry(status));
  }

  Uri _statusUrl(int animeId) => Uri.parse('$apiBase/anime/$animeId/my_list_status');

  /// Saves the entry; returns MAL's copy. An empty date clears it on MAL.
  Future<MalListStatus> update(MediaTrackRecord track) async {
    final status = track.animeStatus;
    final form = {
      'status': status.malName,
      'is_rewatching': status == AnimeStatus.rewatching ? 'true' : 'false',
      'score': '${track.score.toInt()}',
      'num_watched_episodes': '${track.progress}',
      'start_date': isoDay(track.startDate),
      'finish_date': isoDay(track.finishDate),
    };
    final response = await _send(
      (t) => TrackerRequest('PATCH', _statusUrl(track.remoteId), headers: _auth(t), form: form),
    );
    return MalListStatus.fromJson(response.object);
  }

  Future<void> remove(int animeId) async {
    final response = await caller.send(
      MediaTracker.myAnimeList,
      (t) => TrackerRequest('DELETE', _statusUrl(animeId), headers: _auth(t)),
    );
    // 404: it wasn't on the list any more.
    if (!response.ok && response.status != 404) {
      throw TrackerApiError(currentL10n().mediaTrackerReturnedHttp('MyAnimeList', response.status));
    }
  }

  /// The user's whole anime list, for "Track your library".
  Future<List<RemoteEntry>> list() async {
    final entries = <RemoteEntry>[];
    var offset = 0;
    while (true) {
      final url = Uri.parse('$apiBase/users/@me/animelist').replace(queryParameters: {
        'fields': 'list_status{start_date,finish_date,updated_at},num_episodes,alternative_titles,status,'
            'main_picture,start_date',
        'limit': '500',
        'offset': '$offset',
        'nsfw': 'true',
      });
      final response = await _send((t) => TrackerRequest('GET', url, headers: _auth(t)));
      final data = jsonMaps(response.object['data']);
      for (final item in data) {
        final node = jsonMap(item['node']);
        final status = jsonMap(item['list_status']);
        if (node != null && status != null) entries.add(MalAnime(node).entry(MalListStatus.fromJson(status)));
      }
      final hasNext = jsonMap(response.object['paging'])?['next'] != null;
      if (!hasNext || data.isEmpty || offset >= 20000) break;
      offset += data.length;
    }
    return entries;
  }
}

// MARK: Kitsu

class KitsuAnimeApi {
  KitsuAnimeApi(this.caller);

  final TrackerCaller caller;

  static const baseUrl = 'https://kitsu.io/api/edge/';
  static const algoliaKeyUrl = 'https://kitsu.io/api/edge/algolia-keys/media/';
  static const algoliaUrl = 'https://AWQO5J657S-dsn.algolia.net/1/indexes/production_media/query/';
  static const algoliaAppId = 'AWQO5J657S';
  static const jsonApi = 'application/vnd.api+json';
  static const _algoliaAnimeFilter = '&facetFilters=%5B%22kind%3Aanime%22%5D&attributesToRetrieve=%5B%22synopsis%22%2C'
      '%22canonicalTitle%22%2C%22episodeCount%22%2C%22posterImage%22%2C%22startDate%22%2C%22subtype%22%2C'
      '%22endDate%22%2C%20%22id%22%5D';

  static String animeUrl(int id) => 'https://kitsu.io/anime/$id';

  Map<String, String> _auth(String? token) => {
        'Authorization': _bearer(token),
        'Accept': jsonApi,
        'Content-Type': jsonApi,
      };

  Future<TrackerResponse> _send(TrackerRequest Function(String?) build) async {
    final response = await caller.send(MediaTracker.kitsu, build);
    if (!response.ok) throw TrackerApiError(_failure(response));
    return response;
  }

  static String _failure(TrackerResponse response) {
    final errors = jsonMaps(response.object['errors']);
    final detail = errors.isEmpty ? null : (jsonString(errors.first['detail']) ?? jsonString(errors.first['title']));
    return detail == null
        ? currentL10n().mediaTrackerReturnedHttp('Kitsu', response.status)
        : currentL10n().mediaTrackerReturnedHttpDetail('Kitsu', response.status, detail);
  }

  Future<List<TrackerMedia>> search(String query) async {
    final keyResponse = await _send((t) => TrackerRequest('GET', Uri.parse(algoliaKeyUrl), headers: _auth(t)));
    final key = jsonString(jsonMap(keyResponse.object['media'])?['key']);
    if (key == null) throw TrackerApiError(currentL10n().mediaKitsuNoSearchKey);
    final encoded = Uri.encodeQueryComponent(query).replaceAll('+', '%20');
    final response = await caller.transport(TrackerRequest.postJson(
      algoliaUrl,
      {'params': 'query=$encoded$_algoliaAnimeFilter'},
      headers: {'X-Algolia-Application-Id': algoliaAppId, 'X-Algolia-API-Key': key},
    ));
    if (response.status == 429) throw RateLimitedError(MediaTracker.kitsu, retryAfter: response.retryAfter);
    if (!response.ok) throw TrackerApiError(currentL10n().mediaKitsuSearchHttp(response.status));
    return parseSearch(response);
  }

  static List<TrackerMedia> parseSearch(TrackerResponse response) => [
        for (final hit in jsonMaps(response.object['hits']))
          if (jsonInt(hit['id']) case final id? when hit['canonicalTitle'] is String)
            TrackerMedia(
              tracker: MediaTracker.kitsu,
              id: id,
              title: hit['canonicalTitle']! as String,
              cover: jsonString(jsonMap(hit['posterImage'])?['original']),
              format: jsonString(hit['subtype'])?.toUpperCase(),
              status: hit['endDate'] is String ? currentL10n().mediaKitsuFinished : currentL10n().mediaKitsuAiring,
              chapters: (jsonInt(hit['episodeCount']) ?? 0) > 0 ? jsonInt(hit['episodeCount']) : null,
              summary: jsonString(hit['synopsis']),
              url: animeUrl(id),
              year: int.tryParse((jsonString(hit['startDate']) ?? '').padRight(4).substring(0, 4).trim()),
            ),
      ];

  Uri _library(Map<String, String> filter) => Uri.parse('${baseUrl}library-entries').replace(
        query: [
          for (final e in filter.entries) 'filter%5B${e.key}%5D=${e.value}',
          'include=anime',
        ].join('&'),
      );

  Future<RemoteEntry?> findEntry({required int animeId, required String userId}) async {
    final url = _library({'anime_id': '$animeId', 'user_id': userId});
    final response = await _send((t) => TrackerRequest('GET', url, headers: _auth(t)));
    return parseEntries(response).firstOrNull;
  }

  Future<RemoteEntry?> entry(int libraryId) async {
    final url = _library({'id': '$libraryId'});
    final response = await _send((t) => TrackerRequest('GET', url, headers: _auth(t)));
    return parseEntries(response).firstOrNull;
  }

  /// Adds the anime; returns the new library entry id.
  Future<int> add(MediaTrackRecord track, {required int animeId, required String userId}) async {
    final status = track.animeStatus;
    final body = {
      'data': {
        'type': 'libraryEntries',
        'attributes': {
          'status': status.kitsuName,
          'progress': track.progress,
          'reconsuming': status == AnimeStatus.rewatching,
          'private': track.isPrivate,
        },
        'relationships': {
          'user': {'data': {'id': userId, 'type': 'users'}},
          'media': {'data': {'id': '$animeId', 'type': 'anime'}},
        },
      },
    };
    final response = await _send(
      (t) => TrackerRequest('POST', Uri.parse('${baseUrl}library-entries'), headers: _auth(t), json: body),
    );
    final id = jsonInt(jsonMap(response.object['data'])?['id']);
    if (id == null) throw TrackerApiError(currentL10n().mediaKitsuNoEntry);
    return id;
  }

  /// Progress capped at the total, score in twentieths, `null` clearing an unset score or date.
  Future<void> update(MediaTrackRecord track) async {
    final status = track.animeStatus;
    final progress = track.totalEpisodes > 0 && track.progress > track.totalEpisodes ? track.totalEpisodes : track.progress;
    final libraryId = track.libraryId ?? track.remoteId;
    final body = {
      'data': {
        'type': 'libraryEntries',
        'id': '$libraryId',
        'attributes': {
          'status': status.kitsuName,
          'progress': progress,
          'reconsuming': status == AnimeStatus.rewatching,
          'ratingTwenty': track.score > 0 ? '${(track.score * 2).toInt()}' : null,
          'startedAt': isoDateTime(track.startDate),
          'finishedAt': isoDateTime(track.finishDate),
          'private': track.isPrivate,
        },
      },
    };
    await _send(
      (t) => TrackerRequest('PATCH', Uri.parse('${baseUrl}library-entries/$libraryId'), headers: _auth(t), json: body),
    );
  }

  Future<void> remove(int libraryId) async {
    final response = await caller.send(
      MediaTracker.kitsu,
      (t) => TrackerRequest('DELETE', Uri.parse('${baseUrl}library-entries/$libraryId'), headers: _auth(t)),
    );
    if (!response.ok && response.status != 404) throw TrackerApiError(_failure(response));
  }

  /// Library entries with their included anime.
  static List<RemoteEntry> parseEntries(TrackerResponse response) {
    final root = response.object;
    final included = jsonMaps(root['included']);
    final out = <RemoteEntry>[];
    for (final entry in jsonMaps(root['data'])) {
      final libraryId = jsonInt(entry['id']);
      final attributes = jsonMap(entry['attributes']);
      if (libraryId == null || attributes == null) continue;
      final relationships = jsonMap(entry['relationships']);
      final ref = jsonMap(jsonMap(relationships?['anime'] ?? relationships?['media'])?['data']);
      Map<String, Object?>? anime;
      for (final candidate in included) {
        if (jsonString(candidate['id']) == jsonString(ref?['id'])) {
          anime = candidate;
          break;
        }
      }
      anime ??= included.firstOrNull;
      final animeAttributes = jsonMap(anime?['attributes']) ?? const {};
      final animeId = jsonInt(anime?['id']) ?? 0;
      out.add(RemoteEntry(
        tracker: MediaTracker.kitsu,
        remoteId: libraryId,
        animeId: animeId,
        libraryId: libraryId,
        title: jsonString(animeAttributes['canonicalTitle']) ?? '',
        progress: jsonInt(attributes['progress']) ?? 0,
        totalEpisodes: jsonInt(animeAttributes['episodeCount']) ?? 0,
        status: AnimeStatus.fromKitsu(
          jsonString(attributes['status']) ?? '',
          reconsuming: jsonBool(attributes['reconsuming']) ?? false,
        ),
        score: (double.tryParse(jsonString(attributes['ratingTwenty']) ?? '') ?? 0) / 2,
        startDate: millisFromIso(jsonString(attributes['startedAt'])),
        finishDate: millisFromIso(jsonString(attributes['finishedAt'])),
        updatedAt: millisFromIso(jsonString(attributes['updatedAt'])),
        isPrivate: jsonBool(attributes['private']) ?? false,
        url: animeId > 0 ? animeUrl(animeId) : '',
        airing: jsonString(animeAttributes['status']) == null ? null : jsonString(animeAttributes['status']) != 'finished',
      ));
    }
    return out;
  }
}
