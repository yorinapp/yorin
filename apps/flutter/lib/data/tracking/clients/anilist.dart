/// AniList's GraphQL API with J2K's queries, ported from iOS `AniList.swift`. The login is the implicit OAuth flow:
/// the redirect carries `#access_token=`.
library;

import 'package:flutter/foundation.dart';

import '../../db/records.dart';
import '../tracker_client.dart';
import '../tracker_id.dart';
import '../tracker_models.dart';
import '../../../l10n/l10n.dart';

class AniListClient extends TrackerClient {
  AniListClient(super.deps);

  static const endpoint = 'https://graphql.anilist.co/';

  /// The statuses by API name, in the stored order (1 reading ... 6 rereading).
  static const _apiNames = {1: 'CURRENT', 2: 'COMPLETED', 3: 'PAUSED', 4: 'DROPPED', 5: 'PLANNING', 6: 'REPEATING'};

  static int statusFromApi(String? name) {
    for (final e in _apiNames.entries) {
      if (e.value == name) return e.key;
    }
    return 1;
  }

  static String statusToApi(int status) => _apiNames[status] ?? 'CURRENT';

  @override
  TrackerId get id => TrackerId.aniList;

  String? _token;
  int? _userId;
  AniListScoreFormat _format = AniListScoreFormat.point10;

  @override
  Future<void> load() async {
    _token = await readValue('token');
    _userId = int.tryParse(await readValue('user_id') ?? '');
    _format = AniListScoreFormat.fromApi(await readValue('score_type'));
  }

  @override
  bool get isLoggedIn => _token != null && _userId != null;

  @override
  String? get accountName => _userId == null ? null : 'user $_userId';

  @override
  String? get userId => _userId?.toString();

  /// AniList hands out year-long implicit-grant tokens without a refresh token.
  @override
  Future<String> accessToken({bool forceRefresh = false}) async {
    final token = _token;
    if (token == null) throw TrackerException.notLoggedIn(id);
    if (forceRefresh) expire();
    return token;
  }

  /// The user's score format (Settings > Tracking shows it; the show tracking scores in it).
  AniListScoreFormat get scoreFormat => _format;

  @override
  Future<void> logOut() async {
    _token = null;
    _userId = null;
    await writeValue('token', null);
    await writeValue('user_id', null);
  }

  // MARK: Login

  @override
  String? get loginProblem => config.aniListClientId.isEmpty ? currentL10n().coreTrackerNoClientId('AniList') : null;

  @override
  Uri authorizeUri() => Uri.https('anilist.co', '/api/v2/oauth/authorize', {
        'client_id': config.aniListClientId,
        'response_type': 'token',
      });

  /// The access token in AniList's redirect (`...#access_token=...&token_type=Bearer&expires_in=...`).
  static String? tokenFromRedirect(Uri uri) => redirectParameter(uri, 'access_token');

  @override
  Future<void> completeOAuth(Uri callback) async {
    final token = tokenFromRedirect(callback);
    if (token == null) throw TrackerException.api(currentL10n().coreTrackerNoToken('AniList'));
    final viewer = await _viewer(token);
    _token = token;
    _userId = viewer.$1;
    _format = viewer.$2;
    await writeValue('token', token);
    await writeValue('user_id', '${viewer.$1}');
    await writeValue('score_type', viewer.$2.api);
  }

  // MARK: Scores

  @override
  List<String> get scoreChoices => _format.choices;
  @override
  int scoreIndex(double score) => _format.indexForScore(score);
  @override
  double scoreForIndex(int index) => _format.scoreForIndex(index);
  @override
  String? get scoreFormatLabel => _format.title;

  // MARK: Requests

  /// Whether a response means the token is no longer accepted: 401, or 400 and an "Invalid token" error.
  @visibleForTesting
  static bool isUnauthorized(int status, List<String> messages) =>
      status == 401 ||
      messages.any((m) {
        final lowered = m.toLowerCase();
        return lowered.contains('invalid token') || lowered == 'unauthorized';
      });

  Future<Map<String, dynamic>> _run(String query, Map<String, Object?> variables, {String? token}) async {
    final response = await http.send(
      'POST',
      endpoint,
      step: currentL10n().coreTrackStepTalkingTo('AniList'),
      json: {'query': query, 'variables': variables},
      headers: {
        'Accept': 'application/json',
        if ((token ?? _token ?? '').isNotEmpty) 'Authorization': 'Bearer ${token ?? _token}',
      },
    );
    if (response.status == 429) throw TrackerException.rateLimited(id, retryAfter: response.retryAfter);
    final body = response.map;
    final errors = [
      for (final e in (body['errors'] as List? ?? const [])) if (e is Map) '${e['message']}',
    ];
    if (isUnauthorized(response.status, errors)) throw const TrackerUnauthorized();
    if (errors.isNotEmpty) throw TrackerException.api(errors.join('\n'), tracker: id);
    final data = body['data'];
    if (data is! Map) {
      throw TrackerException.api(
        response.ok ? currentL10n().coreTrackerUnexpectedResponse('AniList') : 'AniList returned HTTP ${response.status}',
        tracker: id,
      );
    }
    return Map<String, dynamic>.from(data);
  }

  /// Runs a call with the saved token; a rejected token logs out and marks the login expired.
  Future<Map<String, dynamic>> _call(String query, Map<String, Object?> variables) async {
    if (_token == null) throw TrackerException.notLoggedIn(id);
    try {
      return await _run(query, variables);
    } on TrackerUnauthorized {
      expire();
    }
  }

  Future<(int, AniListScoreFormat)> _viewer(String token) async {
    final data = await _run(_Queries.currentUser, {}, token: token);
    final viewer = data['Viewer'] as Map? ?? const {};
    final viewerId = toInt(viewer['id']);
    if (viewerId == null) throw TrackerException.api(currentL10n().coreTrackerNoProfile('AniList'));
    final format = (viewer['mediaListOptions'] as Map?)?['scoreFormat'] as String?;
    return (viewerId, AniListScoreFormat.fromApi(format));
  }

  // MARK: Entries

  @override
  Future<List<TrackerMedia>> search(String query, {bool novel = false}) async {
    final data = await _call(novel ? _Queries.searchNovels : _Queries.search, {'query': query});
    final media = (data['Page'] as Map?)?['media'] as List? ?? const [];
    return [for (final m in media) if (m is Map) parseMedia(Map<String, dynamic>.from(m))];
  }

  /// A `media` object as a search result.
  static TrackerMedia parseMedia(Map<String, dynamic> m) {
    final titles = (m['title'] as Map?) ?? const {};
    final title = '${titles['userPreferred'] ?? titles['romaji'] ?? ''}';
    final synonyms = [for (final s in (m['synonyms'] as List? ?? const [])) '$s'];
    final alt = [
      for (final t in [titles['romaji'], titles['english'], titles['native'], ...synonyms])
        if (t != null && '$t'.isNotEmpty && '$t' != title) '$t',
    ];
    final id = toInt(m['id']) ?? 0;
    final status = m['status'] as String?;
    return TrackerMedia(
      tracker: TrackerId.aniList,
      id: id,
      title: title,
      cover: (m['coverImage'] as Map?)?['large'] as String?,
      format: (m['format'] as String?)?.replaceAll('_', '-'),
      status: status == null ? null : capitalizedWords(status),
      chapters: toInt(m['chapters']),
      summary: m['description'] as String?,
      url: 'https://anilist.co/manga/$id',
      year: toInt((m['startDate'] as Map?)?['year']),
      altTitles: alt,
    );
  }

  static Millis _fuzzyMillis(Object? date) {
    if (date is! Map) return 0;
    final y = toInt(date['year']);
    final m = toInt(date['month']);
    final d = toInt(date['day']);
    if (y == null || m == null || d == null) return 0;
    return DateTime(y, m, d).millisecondsSinceEpoch;
  }

  /// J2K's `createDate`: null leaves the date alone, -1 clears it.
  static Map<String, Object?>? _fuzzyFrom(Millis millis) {
    if (millis == -1) return {'year': null, 'month': null, 'day': null};
    if (millis <= 0) return null;
    final d = DateTime.fromMillisecondsSinceEpoch(millis);
    return {'year': d.year, 'month': d.month, 'day': d.day};
  }

  /// A `mediaList` entry as a track (without the owner id).
  static TrackRecord parseEntry(Map<String, dynamic> entry, int ownerId) {
    final media = parseMedia(Map<String, dynamic>.from(entry['media'] as Map));
    return TrackRecord(
      mangaId: ownerId,
      syncId: TrackerId.aniList.id,
      mediaId: media.id,
      libraryId: toInt(entry['id']),
      title: media.title,
      lastChapterRead: (toInt(entry['progress']) ?? 0).toDouble(),
      totalChapters: media.chapters ?? 0,
      status: statusFromApi(entry['status'] as String?),
      score: (toInt(entry['scoreRaw']) ?? 0).toDouble(),
      trackingUrl: media.url,
      startDate: _fuzzyMillis(entry['startedAt']),
      finishDate: _fuzzyMillis(entry['completedAt']),
      isPrivate: entry['private'] == true,
    );
  }

  Future<TrackRecord?> _libraryEntry(int mediaId, int ownerId) async {
    final userId = _userId;
    if (userId == null) throw TrackerException.notLoggedIn(id);
    final data = await _call(_Queries.findLibraryManga, {'id': userId, 'manga_id': mediaId});
    final list = (data['Page'] as Map?)?['mediaList'] as List? ?? const [];
    if (list.isEmpty) return null;
    return parseEntry(Map<String, dynamic>.from(list.first as Map), ownerId);
  }

  Map<String, Object?> _variables(TrackRecord t) {
    final started = _fuzzyFrom(t.startDate);
    final completed = _fuzzyFrom(t.finishDate);
    return {
      'progress': t.lastChapterRead.toInt(),
      'status': statusToApi(t.status),
      'private': t.isPrivate,
      'startedAt': ?started,
      'completedAt': ?completed,
    };
  }

  Future<int> _add(TrackRecord t) async {
    final data = await _call(_Queries.addToLibrary, {'mangaId': t.mediaId, ..._variables(t)});
    final saved = data['SaveMediaListEntry'] as Map?;
    final listId = toInt(saved?['id']);
    if (listId == null) throw TrackerException.api(currentL10n().coreTrackerAniListNotAdded);
    return listId;
  }

  @override
  Future<TrackRecord> bind(TrackerMedia media, int ownerId) async {
    final existing = await _libraryEntry(media.id, ownerId);
    if (existing != null) return existing;
    var track = TrackRecord(
      mangaId: ownerId,
      syncId: id.id,
      mediaId: media.id,
      title: media.title,
      totalChapters: media.chapters ?? 0,
      status: 1,
      trackingUrl: media.url,
    );
    track = track.copyWith(libraryId: await _add(track));
    return track;
  }

  @override
  Future<TrackRecord?> remoteEntry(TrackRecord track) => _libraryEntry(track.mediaId, track.mangaId);

  @override
  Future<TrackRecord> update(TrackRecord track) async {
    var t = track;
    if (t.libraryId == null) t = t.copyWith(libraryId: await _add(t));
    await _call(_Queries.updateInLibrary, {'listId': t.libraryId, ..._variables(t), 'score': t.score.toInt()});
    return t;
  }

  @override
  Future<void> remove(TrackRecord track) async {
    final listId = track.libraryId;
    if (listId == null) return;
    await _call(_Queries.deleteFromLibrary, {'listId': listId});
  }

  /// Every manga on the user's lists, for "Import from trackers" (iOS `AniListAPI.mangaList`): each entry's list row
  /// (`TrackRecord` with no manga yet), its list status (`CURRENT`, `REPEATING`, …) and its media. Novels are left out:
  /// manga sources don't carry them.
  Future<List<({TrackRecord track, String status, TrackerMedia media})>> mangaList() async {
    final userId = _userId;
    if (userId == null) throw TrackerException.notLoggedIn(id);
    final data = await _call(_Queries.mangaList, {'id': userId});
    final lists = (data['MediaListCollection'] as Map?)?['lists'] as List? ?? const [];
    return [
      for (final list in lists)
        for (final e in ((list as Map)['entries'] as List? ?? const []))
          if (((e as Map)['media'] as Map?)?['format'] != 'NOVEL')
            (
              track: parseEntry(Map<String, dynamic>.from(e), 0),
              status: '${e['status'] ?? ''}',
              media: parseMedia(Map<String, dynamic>.from(e['media'] as Map)),
            ),
    ];
  }

  /// The user's novel list with each entry's list status and media (iOS `AniListAPI.novelList`), for the Books
  /// library's "Import from trackers". Each novel once.
  Future<List<({TrackRecord track, String status, TrackerMedia media})>> novelListEntries() async {
    final userId = _userId;
    if (userId == null) throw TrackerException.notLoggedIn(id);
    final data = await _call(_Queries.novelList, {'id': userId});
    final lists = (data['MediaListCollection'] as Map?)?['lists'] as List? ?? const [];
    final seen = <int>{};
    return [
      for (final list in lists)
        for (final e in ((list as Map)['entries'] as List? ?? const []))
          if (((e as Map)['media'] as Map?)?['format'] == 'NOVEL')
            if (parseMedia(Map<String, dynamic>.from(e['media'] as Map)) case final media when seen.add(media.id))
              (
                track: parseEntry(Map<String, dynamic>.from(e), 0),
                status: '${e['status'] ?? ''}',
                media: media,
              ),
    ];
  }

  /// The user's novel list, for the importer.
  Future<List<TrackRecord>> novelList() async {
    final userId = _userId;
    if (userId == null) throw TrackerException.notLoggedIn(id);
    final data = await _call(_Queries.novelList, {'id': userId});
    final lists = (data['MediaListCollection'] as Map?)?['lists'] as List? ?? const [];
    return [
      for (final list in lists)
        for (final e in ((list as Map)['entries'] as List? ?? const []))
          if (((e as Map)['media'] as Map?)?['format'] == 'NOVEL') parseEntry(Map<String, dynamic>.from(e), 0),
    ];
  }
}

abstract final class _Queries {
  static const media = r'''
id title { userPreferred romaji english native } synonyms coverImage { large } format status chapters description startDate { year month day }
''';

  static const addToLibrary = r'''
mutation AddManga($mangaId: Int, $progress: Int, $status: MediaListStatus, $private: Boolean, $startedAt: FuzzyDateInput, $completedAt: FuzzyDateInput) {
  SaveMediaListEntry (mediaId: $mangaId, progress: $progress, status: $status, private: $private, startedAt: $startedAt, completedAt: $completedAt) { id status }
}''';

  static const deleteFromLibrary = r'''
mutation DeleteManga($listId: Int) { DeleteMediaListEntry (id: $listId) { deleted } }''';

  static const updateInLibrary = r'''
mutation UpdateManga($listId: Int, $progress: Int, $status: MediaListStatus, $score: Int, $private: Boolean, $startedAt: FuzzyDateInput, $completedAt: FuzzyDateInput) {
  SaveMediaListEntry (id: $listId, progress: $progress, status: $status, scoreRaw: $score, private: $private, startedAt: $startedAt, completedAt: $completedAt) {
    id status progress startedAt { year month day } completedAt { year month day }
  }
}''';

  static const search = '''
query Search(\$query: String) {
  Page (perPage: 50) { media(search: \$query, type: MANGA, format_not_in: [NOVEL]) { $media } }
}''';

  static const searchNovels = '''
query Search(\$query: String) {
  Page (perPage: 50) { media(search: \$query, type: MANGA, format_in: [NOVEL]) { $media } }
}''';

  static const findLibraryManga = '''
query (\$id: Int!, \$manga_id: Int!) {
  Page { mediaList(userId: \$id, type: MANGA, mediaId: \$manga_id) {
    id status scoreRaw: score(format: POINT_100) progress private
    startedAt { year month day } completedAt { year month day }
    media { $media }
  } }
}''';

  static const novelList = '''
query (\$id: Int!) {
  MediaListCollection(userId: \$id, type: MANGA, forceSingleCompletedList: true) {
    lists { entries {
      id status scoreRaw: score(format: POINT_100) progress private
      startedAt { year month day } completedAt { year month day }
      media { $media }
    } }
  }
}''';

  static const mangaList = '''
query (\$id: Int!) {
  MediaListCollection(userId: \$id, type: MANGA) {
    lists { entries {
      id status scoreRaw: score(format: POINT_100) progress private
      startedAt { year month day } completedAt { year month day }
      media { $media }
    } }
  }
}''';

  static const currentUser = 'query User { Viewer { id mediaListOptions { scoreFormat } } }';
}
