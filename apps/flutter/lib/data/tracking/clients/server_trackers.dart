/// Komga, Kavita and Suwayomi: your own manga server's reading progress is the tracker ("enhanced" trackers, ported
/// from Android). They have no search and no score: a title from the server's own source links itself from its url,
/// and progress is written back to the server as chapters marked read.
///
/// Android reads the server and its credentials from the source extension's preferences; this app has no such
/// bridge, so the login is a form with the server address and account (Komga: username and password; Kavita: the
/// API url and key; Suwayomi: the address and an optional username and password).
library;

import 'dart:convert';

import '../../db/records.dart';
import '../tracker_client.dart';
import '../tracker_http.dart';
import '../tracker_id.dart';
import '../tracker_models.dart';
import '../../../l10n/l10n.dart';

abstract class _ServerTracker extends TrackerClient {
  _ServerTracker(super.deps);

  String? _server;
  String? _user;
  String? _password;

  /// The server address without a trailing slash.
  String? get server => _server;

  @override
  Future<void> load() async {
    _server = await readValue('server');
    _user = await readValue('user');
    _password = await readValue('password');
  }

  @override
  bool get isLoggedIn => (_server ?? '').isNotEmpty;

  @override
  String? get accountName => _server == null ? null : Uri.tryParse(_server!)?.host;

  @override
  Future<void> logOut() async {
    _server = null;
    _user = null;
    _password = null;
    await writeValue('server', null);
    await writeValue('user', null);
    await writeValue('password', null);
  }

  @override
  List<String> get scoreChoices => const [];

  @override
  bool get supportsDates => false;

  @override
  Future<List<TrackerMedia>> search(String query, {bool novel = false}) async => const [];

  @override
  Future<TrackRecord> bind(TrackerMedia media, int ownerId) =>
      throw TrackerException.api(currentL10n().coreTrackerOwnSource(name), tracker: id);

  @override
  Future<void> remove(TrackRecord track) async {}

  /// The normalized server address from the form, or throws.
  static String normalizeServer(String? text) {
    var value = (text ?? '').trim();
    if (value.isEmpty) throw TrackerException.api(currentL10n().coreTrackerEnterServer);
    if (!value.contains('://')) value = 'https://$value';
    value = value.replaceAll(RegExp(r'/+$'), '');
    final uri = Uri.tryParse(value);
    if (uri == null || uri.host.isEmpty) throw TrackerException.api(currentL10n().coreTrackerNotServerAddress);
    return value;
  }

  Map<String, String> basicHeaders() {
    final user = _user ?? '';
    if (user.isEmpty) return const {};
    return {'Authorization': 'Basic ${base64.encode(utf8.encode('$user:${_password ?? ''}'))}'};
  }

  /// Makes a url from the source (absolute, or a path on the server) absolute.
  String absolute(String url) {
    if (url.contains('://')) return url;
    final base = _server ?? '';
    return url.startsWith('/') ? '$base$url' : '$base/$url';
  }

  /// The status a title has from how much of it is read.
  static int progressStatus({required bool unread, required bool completed}) => unread ? 1 : (completed ? 3 : 2);

  TrackRecord _link(int ownerId, int mediaId, String url, String title) => TrackRecord(
        mangaId: ownerId,
        syncId: id.id,
        mediaId: mediaId,
        title: title,
        status: 1,
        trackingUrl: url,
      );
}

class KomgaClient extends _ServerTracker {
  KomgaClient(super.deps);

  @override
  TrackerId get id => TrackerId.komga;

  @override
  List<LoginField> get loginFields => [
        LoginField('server', currentL10n().coreLoginServerAddress, keyboard: LoginKeyboard.url, hint: 'https://komga.example.com'),
        LoginField('user', currentL10n().coreLoginUsername, optional: true),
        LoginField('password', currentL10n().coreLoginPassword, secret: true, optional: true),
      ];

  @override
  Future<void> logInWithFields(Map<String, String> values) async {
    final address = _ServerTracker.normalizeServer(values['server']);
    final user = (values['user'] ?? '').trim();
    final password = values['password'] ?? '';
    final headers = user.isEmpty ? <String, String>{} : {'Authorization': 'Basic ${base64.encode(utf8.encode('$user:$password'))}'};
    final response = await http.get('$address/api/v1/users/me', step: currentL10n().coreTrackStepLoggingIn('Komga'), headers: headers);
    if (response.status == 401) throw TrackerException.api(currentL10n().coreTrackerRefusedCredentials('Komga'));
    if (!response.ok) throw TrackerException.api(currentL10n().coreTrackerHttpStatus('Komga', response.status), tracker: id);
    _server = address;
    _user = user;
    _password = password;
    await writeValue('server', address);
    await writeValue('user', user);
    await writeValue('password', password);
  }

  @override
  bool acceptsUrl(String url) => url.contains('/api/v1/series/') || url.contains('/api/v1/readlists/');

  Future<TrackerResponse> _get(String url, String step) async {
    final response = await http.get(url, step: step, headers: {...basicHeaders(), 'Accept': 'application/json'});
    if (response.status == 401) expire();
    checkResponse(response, id);
    return response;
  }

  Future<TrackRecord> _read(String url, int ownerId, {TrackRecord? base}) async {
    final full = absolute(url);
    final isSeries = full.contains('/api/v1/series/');
    final item = (await _get(full, currentL10n().coreTrackStepLoading('Komga'))).map;
    final title = isSeries ? '${(item['metadata'] as Map?)?['title'] ?? item['name'] ?? ''}' : '${item['name'] ?? ''}';
    final progressUrl = '${full.replaceFirst('/api/v1/series/', '/api/v2/series/')}/read-progress/tachiyomi';
    final progress = (await _get(progressUrl, currentL10n().coreTrackStepLoading('Komga'))).map;
    final count = toInt(progress['booksCount']) ?? 0;
    final unread = toInt(progress['booksUnreadCount']) ?? 0;
    final read = toInt(progress['booksReadCount']) ?? 0;
    final lastRead = isSeries
        ? toDouble(progress['lastReadContinuousNumberSort']) ?? 0
        : (toInt(progress['lastReadContinuousIndex']) ?? 0).toDouble();
    final total = isSeries ? (toDouble(progress['maxNumberSort']) ?? count.toDouble()) : count.toDouble();
    return (base ?? _link(ownerId, 0, full, title)).copyWith(
      title: title,
      trackingUrl: full,
      totalChapters: total.toInt(),
      status: _ServerTracker.progressStatus(unread: count == unread, completed: count == read),
      lastChapterRead: lastRead,
    );
  }

  @override
  Future<TrackRecord?> match(String url, int ownerId) async {
    try {
      return await _read(url, ownerId);
    } on TrackerException {
      return null;
    }
  }

  @override
  Future<TrackRecord> bind(TrackerMedia media, int ownerId) => _read(media.url, ownerId);

  @override
  Future<TrackRecord?> remoteEntry(TrackRecord track) => _read(track.trackingUrl, track.mangaId, base: track);

  @override
  Future<TrackRecord> update(TrackRecord track) async {
    final full = absolute(track.trackingUrl);
    final isSeries = full.contains('/api/v1/series/');
    final response = await http.send('PUT', '${full.replaceFirst('/api/v1/series/', '/api/v2/series/')}/read-progress/tachiyomi',
        step: currentL10n().coreTrackStepUpdating('Komga'),
        headers: basicHeaders(),
        json: isSeries ? {'lastBookNumberSortRead': track.lastChapterRead} : {'lastBookRead': track.lastChapterRead.toInt()});
    if (response.status == 401) expire();
    checkResponse(response, id);
    return _read(full, track.mangaId, base: track);
  }
}

class KavitaClient extends _ServerTracker {
  KavitaClient(super.deps);

  @override
  TrackerId get id => TrackerId.kavita;

  String? _jwt;

  @override
  List<LoginField> get loginFields => [
        LoginField('server', currentL10n().coreLoginApiAddress, keyboard: LoginKeyboard.url, hint: 'https://kavita.example.com/api'),
        LoginField('password', currentL10n().coreLoginApiKey, secret: true),
      ];

  /// The `.../api` part of a Kavita url.
  static String apiFromUrl(String url) => '${url.split('/api/').first.replaceAll(RegExp(r'/api/?$'), '')}/api';

  static int? seriesIdFromUrl(String url) => int.tryParse(url.split('?').first.split('/').last);

  Future<String> _authenticate(String apiUrl, String apiKey) async {
    final response = await http.send('POST', '$apiUrl/Plugin/authenticate',
        step: currentL10n().coreTrackStepLoggingIn('Kavita'), query: {'apiKey': apiKey, 'pluginName': 'Yorin'}, json: const <String, Object?>{});
    if (response.status == 401) throw TrackerException.api(currentL10n().coreTrackerKavitaKeyRefused);
    if (!response.ok) throw TrackerException.api(currentL10n().coreTrackerHttpStatus('Kavita', response.status), tracker: id);
    final token = response.map['token'];
    if (token is! String || token.isEmpty) throw TrackerException.api(currentL10n().coreTrackerKavitaNoToken);
    return token;
  }

  @override
  Future<void> logInWithFields(Map<String, String> values) async {
    final address = apiFromUrl(_ServerTracker.normalizeServer(values['server']));
    final key = (values['password'] ?? '').trim();
    if (key.isEmpty) throw TrackerException.api(currentL10n().coreTrackerKavitaEnterKey);
    _jwt = await _authenticate(address, key);
    _server = address;
    _password = key;
    _user = '';
    await writeValue('server', address);
    await writeValue('user', '');
    await writeValue('password', key);
  }

  @override
  String? get accountName => _server == null ? null : Uri.tryParse(_server!)?.host;

  @override
  bool acceptsUrl(String url) => url.contains('/api/Series/') || url.contains('/Series/');

  Future<TrackerResponse> _request(String method, String url, String step, {Object? json, Set<int> allowing = const {}}) async {
    final server = _server;
    final key = _password;
    if (server == null || key == null) throw TrackerException.notLoggedIn(id);
    for (var attempt = 0; attempt < 2; attempt++) {
      _jwt ??= await _authenticate(apiFromUrl(server), key);
      final response = await http.send(method, url, step: step, json: json, headers: {'Authorization': 'Bearer $_jwt', 'Accept': 'application/json'});
      if (response.status == 401 && attempt == 0) {
        _jwt = null;
        continue;
      }
      if (response.status == 401) expire();
      checkResponse(response, id, allowing: allowing);
      return response;
    }
    expire();
  }

  Future<TrackRecord> _read(String url, int ownerId, {TrackRecord? base}) async {
    final full = absolute(url);
    final api = apiFromUrl(full);
    final seriesId = seriesIdFromUrl(full);
    if (seriesId == null) throw TrackerException.api(currentL10n().coreTrackerKavitaNoSeries);
    final series = (await _request('GET', full, currentL10n().coreTrackStepLoading('Kavita'))).map;
    // Total chapters: ignores volumes; a volume of one file counts as a chapter (Android `getTotalChapters`).
    var volumeNumber = 0;
    var maxChapter = 0;
    final volumes = await _request('GET', '$api/Series/volumes?seriesId=$seriesId', currentL10n().coreTrackStepLoading('Kavita'));
    final volumeList = volumes.json;
    for (final volume in (volumeList is List ? volumeList : const [])) {
      if (volume is! Map) continue;
      final numbers = [
        for (final c in (volume['chapters'] as List? ?? const []))
          if (c is Map) toDouble(c['number']) ?? 0,
      ];
      final highest = numbers.isEmpty ? 0.0 : numbers.reduce((a, b) => a > b ? a : b);
      if (highest == 0) {
        volumeNumber++;
      } else if (maxChapter < highest) {
        maxChapter = highest.toInt();
      }
    }
    final latest = await _request('GET', '$api/Tachiyomi/latest-chapter?seriesId=$seriesId', currentL10n().coreTrackStepLoading('Kavita'), allowing: const {204});
    final lastRead = latest.status == 204 ? 0.0 : (double.tryParse('${latest.map['number'] ?? 0}'.replaceAll(',', '.')) ?? 0);
    final pages = toInt(series['pages']) ?? 0;
    final pagesRead = toInt(series['pagesRead']) ?? 0;
    return (base ?? _link(ownerId, 0, full, '')).copyWith(
      title: '${series['name'] ?? ''}',
      trackingUrl: full,
      totalChapters: maxChapter > volumeNumber ? maxChapter : volumeNumber,
      status: _ServerTracker.progressStatus(unread: pagesRead == 0, completed: pagesRead == pages),
      lastChapterRead: lastRead,
    );
  }

  @override
  Future<TrackRecord?> match(String url, int ownerId) async {
    try {
      return await _read(url, ownerId);
    } on TrackerException {
      return null;
    }
  }

  @override
  Future<TrackRecord> bind(TrackerMedia media, int ownerId) => _read(media.url, ownerId);

  @override
  Future<TrackRecord?> remoteEntry(TrackRecord track) => _read(track.trackingUrl, track.mangaId, base: track);

  @override
  Future<TrackRecord> update(TrackRecord track) async {
    final full = absolute(track.trackingUrl);
    final seriesId = seriesIdFromUrl(full);
    if (seriesId == null) throw TrackerException.api(currentL10n().coreTrackerKavitaNoSeries);
    await _request('POST', '${apiFromUrl(full)}/Tachiyomi/mark-chapter-until-as-read?seriesId=$seriesId&chapterNumber=${track.lastChapterRead}', currentL10n().coreTrackStepUpdating('Kavita'),
        json: const <String, Object?>{});
    return _read(full, track.mangaId, base: track);
  }
}

class SuwayomiClient extends _ServerTracker {
  SuwayomiClient(super.deps);

  @override
  TrackerId get id => TrackerId.suwayomi;

  @override
  List<LoginField> get loginFields => [
        LoginField('server', currentL10n().coreLoginServerAddress, keyboard: LoginKeyboard.url, hint: 'http://192.168.1.10:4567'),
        LoginField('user', currentL10n().coreLoginUsername, optional: true),
        LoginField('password', currentL10n().coreLoginPassword, secret: true, optional: true),
      ];

  @override
  Future<void> logInWithFields(Map<String, String> values) async {
    final address = _ServerTracker.normalizeServer(values['server']);
    final user = (values['user'] ?? '').trim();
    final password = values['password'] ?? '';
    final headers = user.isEmpty ? <String, String>{} : {'Authorization': 'Basic ${base64.encode(utf8.encode('$user:$password'))}'};
    final response = await http.send('POST', '$address/api/graphql',
        step: currentL10n().coreTrackStepLoggingIn('Suwayomi'), headers: headers, json: {'query': 'query { __typename }'});
    if (response.status == 401) throw TrackerException.api(currentL10n().coreTrackerRefusedCredentials('Suwayomi'));
    if (!response.ok) throw TrackerException.api(currentL10n().coreTrackerHttpStatus('Suwayomi', response.status), tracker: id);
    _server = address;
    _user = user;
    _password = password;
    await writeValue('server', address);
    await writeValue('user', user);
    await writeValue('password', password);
  }

  /// The manga id at the end of a Suwayomi url (`.../manga/12`, or the source's `/manga/12`).
  static int? mangaIdFromUrl(String url) => int.tryParse(url.split('?').first.split('/').last);

  @override
  bool acceptsUrl(String url) => RegExp(r'/manga/\d+/?$').hasMatch(url) || RegExp(r'^/?\d+$').hasMatch(url);

  Future<Map<String, dynamic>> _graphQl(String query, Map<String, Object?> variables) async {
    final server = _server;
    if (server == null) throw TrackerException.notLoggedIn(id);
    final response = await http.send('POST', '$server/api/graphql',
        step: currentL10n().coreTrackStepTalkingTo('Suwayomi'),
        headers: basicHeaders(),
        json: {'query': query, 'variables': variables});
    if (response.status == 401) expire();
    checkResponse(response, id);
    final errors = response.map['errors'];
    if (errors is List && errors.isNotEmpty) {
      final first = errors.first;
      throw TrackerException.api('Suwayomi: ${first is Map ? first['message'] : first}', tracker: id);
    }
    final data = response.map['data'];
    if (data is! Map) throw TrackerException.api(currentL10n().coreTrackerUnexpectedResponse('Suwayomi'));
    return Map<String, dynamic>.from(data);
  }

  Future<TrackRecord> _read(int mangaId, int ownerId, {TrackRecord? base}) async {
    final data = await _graphQl(_getManga, {'mangaId': mangaId});
    final m = data['manga'];
    if (m is! Map) throw TrackerException.api(currentL10n().coreTrackerSuwayomiNotFound);
    final total = toInt((m['chapters'] as Map?)?['totalCount']) ?? 0;
    final unread = toInt(m['unreadCount']) ?? 0;
    final server = _server ?? '';
    return (base ?? _link(ownerId, mangaId, '$server/manga/$mangaId', '')).copyWith(
      mediaId: mangaId,
      title: '${m['title'] ?? ''}',
      trackingUrl: '$server/manga/$mangaId',
      totalChapters: total,
      status: _ServerTracker.progressStatus(unread: unread == total, completed: unread == 0),
      lastChapterRead: toDouble((m['latestReadChapter'] as Map?)?['chapterNumber']) ?? 0,
    );
  }

  @override
  Future<TrackRecord?> match(String url, int ownerId) async {
    final mangaId = mangaIdFromUrl(url);
    if (mangaId == null) return null;
    try {
      return await _read(mangaId, ownerId);
    } on TrackerException {
      return null;
    }
  }

  @override
  Future<TrackRecord> bind(TrackerMedia media, int ownerId) => _read(media.id, ownerId);

  @override
  Future<TrackRecord?> remoteEntry(TrackRecord track) => _read(track.mediaId, track.mangaId, base: track);

  @override
  Future<TrackRecord> update(TrackRecord track) async {
    final data = await _graphQl(_unreadChapters, {'mangaId': track.mediaId, 'chapterNumber': track.lastChapterRead});
    final nodes = (data['chapters'] as Map?)?['nodes'] as List? ?? const [];
    final ids = [for (final n in nodes) if (n is Map) ?toInt(n['id'])];
    if (ids.isNotEmpty) {
      await _graphQl(_markRead, {'chapters': ids});
      await _graphQl(_trackProgress, {'mangaId': track.mediaId});
    }
    return _read(track.mediaId, track.mangaId, base: track);
  }

  static const _getManga = r'''
query SuwayomiGetManga($mangaId: Int!) {
  manga(id: $mangaId) { id title thumbnailUrl description status url chapters { totalCount } latestReadChapter { chapterNumber } unreadCount }
}''';

  static const _unreadChapters = r'''
query SuwayomiGetMangaUnreadChapters($mangaId: Int!, $chapterNumber: Float!) {
  chapters(condition: {mangaId: $mangaId, isRead: false}, filter: {and: [{chapterNumber: {lessThanOrEqualTo: $chapterNumber}}, {chapterNumber: {greaterThan: 0}}]}) {
    nodes { id chapterNumber }
  }
}''';

  static const _markRead = r'''
mutation SuwayomiMarkChaptersRead($chapters: [Int!]!) {
  updateChapters(input: {ids: $chapters, patch: {isRead: true}}) { __typename }
}''';

  static const _trackProgress = r'''
mutation SuwayomiUpdateMangaProgress($mangaId: Int!) {
  trackProgress(input: {mangaId: $mangaId}) { __typename }
}''';
}
