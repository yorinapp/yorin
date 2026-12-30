/// MangaUpdates' v1 API with J2K's requests, ported from iOS `MangaUpdates.swift`. Login is a username and password
/// exchanged for a session token; search needs no login. The status is the list id.
library;

import '../../db/records.dart';
import '../tracker_client.dart';
import '../tracker_http.dart';
import '../tracker_id.dart';
import '../tracker_models.dart';
import '../../../l10n/l10n.dart';

class MangaUpdatesClient extends TrackerClient {
  MangaUpdatesClient(super.deps);

  static const baseUrl = 'https://api.mangaupdates.com/v1';

  @override
  TrackerId get id => TrackerId.mangaUpdates;

  String? _token;
  String? _userName;

  @override
  Future<void> load() async {
    _token = await readValue('session');
    _userName = await readValue('user_name');
  }

  @override
  bool get isLoggedIn => _token != null;

  @override
  String? get accountName => _userName;

  @override
  Future<void> logOut() async {
    _token = null;
    _userName = null;
    await writeValue('session', null);
    await writeValue('user_name', null);
  }

  @override
  List<LoginField> get loginFields => [
        LoginField('username', currentL10n().coreLoginUsername),
        LoginField('password', currentL10n().coreLoginPassword, secret: true),
      ];

  @override
  Future<void> logInWithFields(Map<String, String> values) async {
    final username = (values['username'] ?? '').trim();
    final response = await http.send('PUT', '$baseUrl/account/login',
        step: currentL10n().coreTrackStepLoggingIn('MangaUpdates'), json: {'username': username, 'password': values['password'] ?? ''});
    if (!response.ok) {
      throw TrackerException.api(
        currentL10n().coreTrackerLoginFailed('MangaUpdates', failureMessage(response.status, response)),
        tracker: id,
      );
    }
    final context = response.map['context'];
    final token = context is Map ? context['session_token'] : null;
    if (token is! String) throw TrackerException.api(currentL10n().coreTrackerMangaUpdatesNoSession);
    _token = token;
    _userName = username;
    await writeValue('session', token);
    await writeValue('user_name', username);
  }

  // MARK: Scores

  @override
  List<String> get scoreChoices => MangaUpdatesScores.choices;
  @override
  int scoreIndex(double score) => MangaUpdatesScores.indexForScore(score);
  @override
  double scoreForIndex(int index) => MangaUpdatesScores.scoreForIndex(index);

  @override
  bool get supportsDates => false;

  // MARK: Calls

  static String failureMessage(int code, TrackerResponse response) {
    final reason = response.map['reason'];
    return reason is String && reason.isNotEmpty ? reason : currentL10n().coreTrackerHttpStatus('MangaUpdates', code);
  }

  Map<String, String> get _auth => {'Authorization': 'Bearer $_token', 'Accept': 'application/json'};

  Future<TrackerResponse> _send(String method, String path, {required String step, Object? json, Set<int> allowing = const {}, int retries = 0}) async {
    final token = _token;
    if (token == null) throw TrackerException.notLoggedIn(id);
    final response = await http.send(method, '$baseUrl/$path', step: step, json: json, headers: _auth, retries: retries);
    if (response.status == 401) expire();
    checkResponse(response, id, allowing: allowing, detail: (r) => failureMessage(r.status, r));
    return response;
  }

  // MARK: Entries

  @override
  Future<List<TrackerMedia>> search(String query, {bool novel = false}) async {
    if (novel) return const [];
    final response = await http.send('POST', '$baseUrl/series/search',
        step: currentL10n().coreTrackStepSearching('MangaUpdates'),
        json: {'search': query, 'filter_types': ['drama cd', 'novel']},
        retries: 1);
    if (response.status == 429) throw TrackerException.rateLimited(id, retryAfter: response.retryAfter);
    if (!response.ok) throw TrackerException.api(failureMessage(response.status, response), tracker: id);
    return parseSearch(response.map);
  }

  /// J2K's `Record.toTrackSearch`.
  static List<TrackerMedia> parseSearch(Map<String, dynamic> body) {
    final out = <TrackerMedia>[];
    for (final result in (body['results'] as List? ?? const [])) {
      final record = (result as Map?)?['record'];
      if (record is! Map) continue;
      final seriesId = toInt(record['series_id']);
      if (seriesId == null) continue;
      final year = record['year'] as String?;
      final description = record['description'] as String?;
      out.add(TrackerMedia(
        tracker: TrackerId.mangaUpdates,
        id: seriesId,
        title: htmlDecoded('${record['title'] ?? ''}'),
        cover: (((record['image'] as Map?)?['url']) as Map?)?['original'] as String?,
        format: record['type'] as String?,
        status: year,
        summary: description == null ? null : htmlDecoded(description),
        url: (record['url'] as String?) ?? 'https://www.mangaupdates.com/series.html?id=$seriesId',
        year: year == null || year.length < 4 ? null : int.tryParse(year.substring(0, 4)),
      ));
    }
    return out;
  }

  /// J2K's `ListItem.copyTo`: the list is the status, the chapter is the progress. Null when the response has no list
  /// (MangaUpdates answers `{}` for a series that is not on one).
  static TrackRecord? applyListItem(Map<String, dynamic> body, TrackRecord track) {
    final listId = toInt(body['list_id']);
    if (listId == null) return null;
    final chapter = toInt((body['status'] as Map?)?['chapter']) ?? 0;
    final title = (body['series'] as Map?)?['title'] as String?;
    return track.copyWith(
      status: const {0, 1, 2, 3, 4}.contains(listId) ? listId : 0,
      lastChapterRead: chapter.toDouble(),
      title: title != null && title.isNotEmpty ? htmlDecoded(title) : null,
    );
  }

  Future<TrackRecord?> _entry(TrackRecord track) async {
    final response = await _send('GET', 'lists/series/${track.mediaId}', step: currentL10n().coreTrackStepLoadingList('MangaUpdates'), allowing: const {404}, retries: 1);
    if (response.status == 404) return null;
    final item = applyListItem(response.map, track);
    if (item == null) return null;
    // J2K ignores a failed rating lookup.
    try {
      final rating = await _send('GET', 'series/${track.mediaId}/rating', step: currentL10n().coreTrackStepLoadingRating('MangaUpdates'), allowing: const {404});
      return item.copyWith(score: rating.ok ? toDouble(rating.map['rating']) ?? 0 : 0);
    } on TrackerException {
      return item.copyWith(score: 0);
    }
  }

  Object _listItem(TrackRecord t) => [
        {
          'series': {'id': t.mediaId},
          'list_id': t.status,
          'status': {'chapter': t.lastChapterRead.toInt()},
        },
      ];

  @override
  Future<TrackRecord> bind(TrackerMedia media, int ownerId) async {
    final track = TrackRecord(
      mangaId: ownerId,
      syncId: id.id,
      mediaId: media.id,
      title: media.title,
      status: 0,
      trackingUrl: media.url,
    );
    final found = await _entry(track);
    if (found != null) return found;
    await _send('POST', 'lists/series', step: currentL10n().coreTrackStepUpdating('MangaUpdates'), json: _listItem(track));
    return track;
  }

  @override
  Future<TrackRecord?> remoteEntry(TrackRecord track) => _entry(track);

  @override
  Future<TrackRecord> update(TrackRecord track) async {
    await _send('POST', 'lists/series/update', step: currentL10n().coreTrackStepUpdating('MangaUpdates'), json: _listItem(track));
    // A score sets the rating, no score deletes it.
    if (track.score > 0) {
      await _send('PUT', 'series/${track.mediaId}/rating', step: currentL10n().coreTrackStepUpdating('MangaUpdates'), json: {'rating': track.score}, allowing: const {404});
    } else {
      await _send('DELETE', 'series/${track.mediaId}/rating', step: currentL10n().coreTrackStepUpdating('MangaUpdates'), allowing: const {404});
    }
    return track;
  }

  @override
  Future<void> remove(TrackRecord track) async {
    await _send('POST', 'lists/series/delete', step: currentL10n().coreTrackStepUpdating('MangaUpdates'), json: [track.mediaId]);
  }
}
