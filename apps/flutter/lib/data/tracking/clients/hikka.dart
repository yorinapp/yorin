/// Hikka (hikka.io, Ukrainian anime and manga lists), ported from Android `HikkaApi.kt`. Login goes through
/// Hikka's own page and returns a `reference`, exchanged with the client secret for a token (`auth` header).
/// `remote_id` is a stable number made from the title's slug (as Android), the slug is in the entry's url.
library;

import 'dart:convert';

import 'package:crypto/crypto.dart';

import '../../db/records.dart';
import '../tracker_client.dart';
import '../tracker_http.dart';
import '../tracker_id.dart';
import '../tracker_models.dart';
import '../../../l10n/l10n.dart';

class HikkaClient extends TrackerClient {
  HikkaClient(super.deps);

  static const apiUrl = 'https://api.hikka.io';
  static const baseUrl = 'https://hikka.io';
  static const scope = 'readlist,read:user-details';

  /// Stored statuses: 0 reading, 1 completed, 2 on hold, 3 dropped, 4 planned, 5 rereading (reading on the API).
  static const _apiNames = {0: 'reading', 1: 'completed', 2: 'on_hold', 3: 'dropped', 4: 'planned', 5: 'reading'};

  static String statusToApi(int status) => _apiNames[status] ?? 'reading';

  static int statusFromApi(String? name) {
    for (final e in _apiNames.entries) {
      if (e.value == name && e.key != 5) return e.key;
    }
    return 0;
  }

  /// Android's `stringToNumber`: the high 63 bits of the name-based (v3) UUID of the slug.
  static int numberFromSlug(String slug) {
    final bytes = md5.convert(utf8.encode(slug)).bytes.toList();
    bytes[6] = (bytes[6] & 0x0f) | 0x30;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    var msb = 0;
    for (var i = 0; i < 8; i++) {
      msb = (msb << 8) | bytes[i];
    }
    return msb & 0x7fffffffffffffff;
  }

  /// The slug in a Hikka url (`https://hikka.io/manga/<slug>`).
  static String? slugFromUrl(String url) {
    final parts = url.split('/');
    return parts.length > 4 && parts[4].isNotEmpty ? parts[4] : null;
  }

  @override
  TrackerId get id => TrackerId.hikka;

  String? _token;
  int _expiration = 0;
  String? _userName;

  @override
  Future<void> load() async {
    _token = await readValue('token');
    _expiration = int.tryParse(await readValue('expiration') ?? '') ?? 0;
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
    _expiration = 0;
    await writeValue('token', null);
    await writeValue('expiration', null);
    await writeValue('user_name', null);
  }

  @override
  String? get loginProblem =>
      config.hikkaClientId.isEmpty || config.hikkaClientSecret.isEmpty ? currentL10n().coreTrackerNoAppRegistration('Hikka') : null;

  @override
  Uri authorizeUri() => Uri.parse('$baseUrl/oauth').replace(queryParameters: {'reference': config.hikkaClientId, 'scope': scope});

  @override
  Future<void> completeOAuth(Uri callback) async {
    final reference = callback.queryParameters['reference'];
    if (reference == null || reference.isEmpty) throw TrackerException.api(currentL10n().coreTrackerHikkaNoReference);
    final response = await http.send('POST', '$apiUrl/auth/token',
        step: currentL10n().coreTrackStepExchangingLogin('Hikka'), json: {'request_reference': reference, 'client_secret': config.hikkaClientSecret});
    checkResponse(response, id);
    final secret = response.map['secret'];
    if (secret is! String) throw TrackerException.api(currentL10n().coreTrackerNoToken('Hikka'));
    final me = await http.send('GET', '$apiUrl/user/me', step: currentL10n().coreTrackStepLoadingProfile('Hikka'), headers: {'auth': secret, 'accept': 'application/json'});
    checkResponse(me, id);
    _token = secret;
    _expiration = toInt(response.map['expiration']) ?? 0;
    _userName = '${me.map['username'] ?? ''}';
    await writeValue('token', secret);
    await writeValue('expiration', '$_expiration');
    await writeValue('user_name', _userName);
  }

  Future<TrackerResponse> _send(String method, String path, {required String step, Object? json, Set<int> allowing = const {}}) async {
    final token = _token;
    if (token == null) throw TrackerException.notLoggedIn(id);
    if (_expiration > 0 && DateTime.now().millisecondsSinceEpoch ~/ 1000 + 300 >= _expiration) {
      // Hikka renews a token by using it (any request with auth); its new expiry is in the token info.
      final probe = await http.send('GET', '$apiUrl/user/me', step: step, headers: {'auth': token});
      if (!probe.ok) expire();
      final info = await http.send('GET', '$apiUrl/auth/token/info', step: step, headers: {'auth': token});
      if (info.ok) {
        _expiration = toInt(info.map['expiration']) ?? _expiration;
        await writeValue('expiration', '$_expiration');
      }
    }
    final response = await http.send(method, '$apiUrl/$path',
        step: step, json: json, headers: {'auth': token, 'accept': 'application/json'}, retries: method == 'GET' ? 1 : 0);
    if (response.status == 401) expire();
    checkResponse(response, id, allowing: allowing);
    return response;
  }

  // MARK: Entries

  static TrackerMedia parseManga(Map<String, dynamic> m) {
    final slug = '${m['slug']}';
    final chapters = toInt(m['chapters']);
    final type = m['media_type'] as String?;
    final status = m['status'] as String?;
    return TrackerMedia(
      tracker: TrackerId.hikka,
      id: numberFromSlug(slug),
      title: '${m['title_ua'] ?? m['title_en'] ?? m['title_original'] ?? slug}',
      cover: m['image'] as String?,
      format: type == null ? null : capitalizedWords(type),
      status: status == null ? null : capitalizedWords(status),
      chapters: chapters != null && chapters > 0 ? chapters : null,
      url: '$baseUrl/manga/$slug',
      year: toInt(m['year']),
      altTitles: [
        for (final t in [m['title_en'], m['title_original']]) if (t != null && '$t'.isNotEmpty) '$t',
      ],
    );
  }

  @override
  Future<List<TrackerMedia>> search(String query, {bool novel = false}) async {
    if (novel) return const [];
    if (query.startsWith('id:')) {
      final slug = query.substring(3).trim();
      final response = await _send('GET', 'manga/$slug', step: currentL10n().coreTrackStepSearching('Hikka'), allowing: const {404});
      return response.status == 404 ? const [] : [parseManga(response.map)];
    }
    final response = await _send('POST', 'manga?page=1&size=50',
        step: currentL10n().coreTrackStepSearching('Hikka'),
        json: {
          'media_type': [],
          'status': [],
          'only_translated': false,
          'magazines': [],
          'genres': [],
          'score': [0, 10],
          'query': query,
          'sort': ['score:desc', 'scored_by:desc'],
        });
    return [for (final m in (response.map['list'] as List? ?? const [])) parseManga(Map<String, dynamic>.from(m as Map))];
  }

  Future<Map<String, dynamic>?> _read(String slug) async {
    final response = await _send('GET', 'read/manga/$slug', step: currentL10n().coreTrackStepLoadingList('Hikka'), allowing: const {404});
    return response.status == 404 ? null : response.map;
  }

  static TrackRecord applyRead(Map<String, dynamic> read, TrackRecord track) => track.copyWith(
        status: statusFromApi(read['status'] as String?),
        lastChapterRead: (toInt(read['chapters']) ?? 0).toDouble(),
        score: (toInt(read['score']) ?? 0).toDouble(),
        startDate: (toInt(read['start_date']) ?? 0) * 1000,
        finishDate: (toInt(read['end_date']) ?? 0) * 1000,
      );

  Future<TrackRecord> _put(TrackRecord t) async {
    final slug = slugFromUrl(t.trackingUrl);
    if (slug == null) throw TrackerException.api(currentL10n().coreTrackerHikkaNoTitle);
    var rereads = toInt((await _read(slug))?['rereads']) ?? 0;
    if (t.status == 5 && rereads == 0) rereads = 1;
    await _send('PUT', 'read/manga/$slug',
        step: currentL10n().coreTrackStepUpdating('Hikka'),
        json: {
          'note': '',
          'chapters': t.lastChapterRead.toInt(),
          'volumes': 0,
          'rereads': rereads,
          'score': t.score.toInt(),
          'status': statusToApi(t.status),
          'start_date': t.startDate > 0 ? t.startDate ~/ 1000 : null,
          'end_date': t.finishDate > 0 ? t.finishDate ~/ 1000 : null,
        });
    return t;
  }

  @override
  Future<TrackRecord> bind(TrackerMedia media, int ownerId) async {
    final slug = slugFromUrl(media.url);
    if (slug == null) throw TrackerException.api(currentL10n().coreTrackerHikkaNoLink);
    final base = TrackRecord(
      mangaId: ownerId,
      syncId: id.id,
      mediaId: media.id,
      title: media.title,
      totalChapters: media.chapters ?? 0,
      status: 0,
      trackingUrl: media.url,
    );
    final read = await _read(slug);
    if (read != null) return applyRead(read, base);
    return _put(base);
  }

  @override
  Future<TrackRecord?> remoteEntry(TrackRecord track) async {
    final slug = slugFromUrl(track.trackingUrl);
    if (slug == null) return null;
    final manga = await _send('GET', 'manga/$slug', step: currentL10n().coreTrackStepLoadingList('Hikka'), allowing: const {404});
    var base = track;
    if (manga.ok) base = base.copyWith(totalChapters: toInt(manga.map['chapters']) ?? track.totalChapters);
    final read = await _read(slug);
    return read == null ? null : applyRead(read, base);
  }

  @override
  Future<TrackRecord> update(TrackRecord track) => _put(track);

  @override
  Future<void> remove(TrackRecord track) async {
    final slug = slugFromUrl(track.trackingUrl);
    if (slug == null) return;
    await _send('DELETE', 'read/manga/$slug', step: currentL10n().coreTrackStepUpdating('Hikka'), allowing: const {404});
  }
}
