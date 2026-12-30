/// TorBox's v1 API as Yorin uses it (port of `MediaCore/TorBox/TorBoxAPI.swift`, `TorBoxClient.swift` and
/// `TorBoxStreams.swift`; `docs/TORBOX.md`): request URLs and bodies, parsing of every answer, the error kinds, the
/// plan names, the client and the file picker.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import '../../../domain/media/media.dart';
import 'torrent_models.dart';
import '../../../l10n/l10n.dart';

/// Why a TorBox call failed. [kind] is the name `expected.json › errors` uses.
sealed class TorBoxError implements Exception {
  const TorBoxError();

  String get kind;
  String get description;

  @override
  String toString() => description;
}

class TorBoxUnauthorized extends TorBoxError {
  const TorBoxUnauthorized();
  @override
  String get kind => 'unauthorized';
  @override
  String get description => currentL10n().mediaTorBoxBadKey;
}

class TorBoxPlan extends TorBoxError {
  const TorBoxPlan();
  @override
  String get kind => 'plan';
  @override
  String get description => currentL10n().mediaTorBoxPlan;
}

class TorBoxNotCached extends TorBoxError {
  const TorBoxNotCached();
  @override
  String get kind => 'notCached';
  @override
  String get description => currentL10n().mediaTorBoxNotCached;
}

class TorBoxRateLimited extends TorBoxError {
  const TorBoxRateLimited();
  @override
  String get kind => 'rateLimited';
  @override
  String get description => currentL10n().mediaTorBoxBusy;
}

class TorBoxNoVideo extends TorBoxError {
  const TorBoxNoVideo();
  @override
  String get kind => 'noVideo';
  @override
  String get description => currentL10n().mediaTorBoxNoVideo;
}

class TorBoxHttp extends TorBoxError {
  const TorBoxHttp(this.status);
  final int status;
  @override
  String get kind => 'http';
  @override
  String get description => currentL10n().mediaTorBoxHttp(status);
}

/// `success: false` with another code; TorBox's own text.
class TorBoxApiError extends TorBoxError {
  const TorBoxApiError(this.detail);
  final String detail;
  @override
  String get kind => 'api';
  @override
  String get description => 'TorBox: $detail';
}

/// Couldn't reach TorBox (the transport error is not kept: it could carry the URL).
class TorBoxNetwork extends TorBoxError {
  const TorBoxNetwork();
  @override
  String get kind => 'network';
  @override
  String get description => currentL10n().mediaTorBoxUnreachable;
}

class TorBoxBadAnswer extends TorBoxError {
  const TorBoxBadAnswer();
  @override
  String get kind => 'badAnswer';
  @override
  String get description => currentL10n().mediaTorBoxBadAnswer;
}

class TorBoxInvalidHash extends TorBoxError {
  const TorBoxInvalidHash();
  @override
  String get kind => 'invalidHash';
  @override
  String get description => currentL10n().mediaTorBoxInvalidHash;
}

/// What Settings shows: the plan and until when (the e-mail address in the same answer is never kept).
class TorBoxAccount {
  const TorBoxAccount({this.plan, this.planName, this.premiumExpiresAt});

  final int? plan;
  final String? planName;

  /// ISO 8601.
  final String? premiumExpiresAt;
}

/// A file of a torrent in the account.
class TorBoxFile {
  const TorBoxFile({required this.id, required this.name, required this.size});

  final int id;

  /// The path inside the torrent (`Torrent Name/Season/File.mkv`).
  final String name;
  final int size;

  /// The file name without its folders.
  String get shortName {
    final parts = name.split(RegExp(r'[/\\]')).where((p) => p.isNotEmpty);
    return parts.isEmpty ? name : parts.last;
  }
}

/// A torrent in the account.
class TorBoxTorrent {
  const TorBoxTorrent({required this.id, required this.hash, required this.files});

  final int id;

  /// Lower-case hex.
  final String hash;
  final List<TorBoxFile> files;
}

abstract final class TorBoxApi {
  static const base = 'https://api.torbox.app/v1/api';

  /// A multipart boundary that never appears in a magnet link.
  static const boundary = '----yorin-torbox-7f3a9c';

  /// 40 hex or 32 base32 characters → lower-case hex; anything else → null.
  static String? normalizeHash(String raw) => TorrentMagnet.normalizeInfoHash(raw);

  static String get userUrl => '$base/user/me';
  static String get checkCachedUrl => '$base/torrents/checkcached?format=list&list_files=false';
  static String get myListUrl => '$base/torrents/mylist';
  static String torrentUrl(int id) => '$base/torrents/mylist?id=$id&bypass_cache=true';
  static String get createUrl => '$base/torrents/createtorrent';

  /// The one URL that carries the key (TorBox takes it nowhere else for this call). Never stored or logged.
  static String requestDownloadUrl({required String key, required int torrentId, required int fileId}) =>
      '$base/torrents/requestdl?token=${_encode(key)}&torrent_id=$torrentId&file_id=$fileId';

  /// The hashes asked about: normalised, each once, in the order given; invalid ones are left out.
  static List<String> checkCachedHashes(List<String> hashes) {
    final out = <String>[];
    for (final hash in hashes.map(normalizeHash).whereType<String>()) {
      if (!out.contains(hash)) out.add(hash);
    }
    return out;
  }

  /// `{"hashes": [...]}`.
  static Uint8List checkCachedBody(List<String> hashes) => Uint8List.fromList(utf8.encode(jsonEncode({'hashes': hashes})));

  /// The `createtorrent` form: the bare magnet, added only when it is cached.
  static List<(String, String)> createForm(String hash) => [
    ('magnet', 'magnet:?xt=urn:btih:$hash'),
    ('add_only_if_cached', 'true'),
  ];

  /// A `multipart/form-data` body for [createForm]'s fields (boundary [boundary]).
  static Uint8List multipart(List<(String, String)> fields) {
    final out = StringBuffer();
    for (final (name, value) in fields) {
      out.write('--$boundary\r\nContent-Disposition: form-data; name="$name"\r\n\r\n$value\r\n');
    }
    out.write('--$boundary--\r\n');
    return Uint8List.fromList(utf8.encode(out.toString()));
  }

  static String _encode(String text) => Uri.encodeQueryComponent(text).replaceAll('+', '%20');

  /// The error an answer is, if any: a non-2xx status or `success: false`, by TorBox's `error` code first.
  static TorBoxError? error(int status, Uint8List body) {
    final object = _object(body);
    final failed = object?['success'] == false;
    if (status >= 200 && status < 300 && !failed) return null;
    final code = object?['error'] is String ? object!['error'] as String : '';
    switch (code) {
      case 'BAD_TOKEN' || 'NO_AUTH' || 'AUTH_ERROR':
        return const TorBoxUnauthorized();
      case 'PLAN_RESTRICTED_FEATURE':
        return const TorBoxPlan();
      case 'DOWNLOAD_NOT_CACHED':
        return const TorBoxNotCached();
      case 'RATE_LIMIT_EXCEEDED':
        return const TorBoxRateLimited();
    }
    if (status == 401 || status == 403) return const TorBoxUnauthorized();
    if (status == 429) return const TorBoxRateLimited();
    if (status >= 200 && status < 300) {
      final detail = object?['detail'];
      return TorBoxApiError(detail is String ? detail : code);
    }
    return TorBoxHttp(status);
  }

  static Map<String, Object?>? _object(Uint8List body) {
    try {
      final decoded = jsonDecode(utf8.decode(body, allowMalformed: true));
      return decoded is Map<String, Object?> ? decoded : null;
    } on FormatException {
      return null;
    }
  }

  static Object? _data(Uint8List body) {
    final object = _object(body);
    if (object == null) throw const TorBoxBadAnswer();
    return object['data'];
  }

  /// `0` Free, `1` Essential, `2` Pro, `3` Standard.
  static String? planName(int plan) => switch (plan) {
    0 => 'Free',
    1 => 'Essential',
    2 => 'Pro',
    3 => 'Standard',
    _ => null,
  };

  static TorBoxAccount account(Uint8List body) {
    final data = _data(body);
    if (data is! Map) throw const TorBoxBadAnswer();
    final planValue = data['plan'];
    final plan = planValue is num ? planValue.toInt() : null;
    final expires = data['premium_expires_at'];
    return TorBoxAccount(
      plan: plan,
      planName: plan == null ? null : planName(plan),
      premiumExpiresAt: expires is String && expires.isNotEmpty ? expires : null,
    );
  }

  /// The cached hashes in a `checkcached` answer (`format=list` or `object`), normalised.
  static Set<String> cachedHashes(Uint8List body) {
    final data = _data(body);
    String? hash(Object? entry, String? key) {
      final fromEntry = entry is Map && entry['hash'] is String ? entry['hash'] as String : key;
      return fromEntry == null ? null : normalizeHash(fromEntry);
    }

    if (data is List) return {for (final e in data) ?hash(e, null)};
    if (data is Map) return {for (final e in data.entries) ?hash(e.value, '${e.key}')};
    return {};
  }

  static TorBoxTorrent? _torrent(Object? value) {
    if (value is! Map) return null;
    final idValue = value['id'];
    final hashValue = value['hash'];
    if (idValue is! num || hashValue is! String) return null;
    final hash = normalizeHash(hashValue);
    if (hash == null) return null;
    final files = <TorBoxFile>[];
    final raw = value['files'];
    if (raw is List) {
      for (final file in raw) {
        if (file is! Map || file['id'] is! num) continue;
        final name = file['name'] is String ? file['name'] as String : (file['short_name'] is String ? file['short_name'] as String : null);
        if (name == null) continue;
        files.add(TorBoxFile(id: (file['id'] as num).toInt(), name: name, size: file['size'] is num ? (file['size'] as num).toInt() : 0));
      }
    }
    return TorBoxTorrent(id: idValue.toInt(), hash: hash, files: files);
  }

  /// `mylist`: the torrents in the account (one object with `?id=`, else a list).
  static List<TorBoxTorrent> torrents(Uint8List body) {
    final data = _data(body);
    if (data is List) return [for (final t in data) ?_torrent(t)];
    if (data is Map) {
      final one = _torrent(data);
      return one == null ? const [] : [one];
    }
    return const [];
  }

  /// The account's torrent with this hash (any case, hex or base32).
  static TorBoxTorrent? find(List<TorBoxTorrent> list, String hash) {
    final normalized = normalizeHash(hash);
    if (normalized == null) return null;
    for (final t in list) {
      if (t.hash == normalized) return t;
    }
    return null;
  }

  /// `createtorrent`: the new (or existing cached) torrent's id.
  static int createdId(Uint8List body) {
    final data = _data(body);
    final id = data is Map ? data['torrent_id'] : null;
    if (id is! num) throw const TorBoxBadAnswer();
    return id.toInt();
  }

  /// `requestdl`: the CDN link.
  static String downloadUrl(Uint8List body) {
    final data = _data(body);
    if (data is String && (data.startsWith('https://') || data.startsWith('http://'))) return data;
    throw const TorBoxBadAnswer();
  }
}

/// Which file of a cached torrent plays: the add-on's file name, else its `fileIdx` (TorBox numbers files in the
/// torrent's order), else the episode in a season pack, else the largest video.
abstract final class TorBoxFilePicker {
  /// Extensions the players open.
  static const videoExtensions = {'mkv', 'mp4', 'm4v', 'webm', 'avi', 'mov', 'ts', 'm2ts', 'wmv', 'flv', 'mpg', 'mpeg'};

  static String _lastPart(String path) {
    final parts = path.split(RegExp(r'[/\\]')).where((p) => p.isNotEmpty);
    return parts.isEmpty ? path : parts.last;
  }

  static bool isVideo(String path) {
    final lower = path.toLowerCase();
    final dot = lower.lastIndexOf('.');
    if (dot < 0) return false;
    final ext = lower.substring(dot + 1);
    final name = _lastPart(lower.substring(0, dot));
    return videoExtensions.contains(ext) && !name.contains('sample') && !name.startsWith('_____padding');
  }

  static bool _digit(int c) => c >= 48 && c <= 57;
  static bool _alnum(int c) => _digit(c) || (c >= 97 && c <= 122) || (c >= 65 && c <= 90);

  /// `S01E05`, `s1e5`, `S01.E05`, `1x05` in a file name → (1, 5).
  static (int, int)? episodeOf(String path) {
    final b = _lastPart(path).toLowerCase().codeUnits;
    (int?, int) digits(int from) {
      var end = from;
      while (end < b.length && _digit(b[end])) {
        end++;
      }
      if (end == from || end - from > 4) return (null, end);
      return (int.parse(String.fromCharCodes(b.sublist(from, end))), end);
    }

    const s = 115, e = 101, x = 120;
    for (var i = 0; i < b.length; i++) {
      if (!(i == 0 || !_alnum(b[i - 1]))) continue;
      // sNNeNN / sNN.eNN / sNN eNN
      if (b[i] == s) {
        final (season, end) = digits(i + 1);
        if (season != null) {
          var j = end;
          if (j < b.length && const [46, 32, 95, 45].contains(b[j])) j++;
          if (j < b.length && b[j] == e) {
            final episode = digits(j + 1).$1;
            if (episode != null) return (season, episode);
          }
        }
      }
      // NNxNN
      if (_digit(b[i])) {
        final (season, end) = digits(i);
        if (season != null && end - i <= 2 && end < b.length && b[end] == x) {
          final (episode, after) = digits(end + 1);
          if (episode != null && after - (end + 1) <= 3 && (after == b.length || !_alnum(b[after]))) {
            return (season, episode);
          }
        }
      }
    }
    return null;
  }

  /// The absolute episode in an anime-style name ("Show - 02 [1080p].mkv", "Show S2 - 03v2.mkv"): " - ", 1–4 digits,
  /// an optional `v<digit>`, then the end or a character that is not a letter or digit.
  static int? animeEpisodeOf(String path) {
    final b = _lastPart(path).toLowerCase().codeUnits;
    bool digit(int i) => i < b.length && _digit(b[i]);
    bool alnum(int i) => i < b.length && _alnum(b[i]);
    for (var i = 0; i + 3 <= b.length; i++) {
      if (b[i] != 32 || b[i + 1] != 45 || b[i + 2] != 32) continue;
      final start = i + 3;
      var end = start;
      while (digit(end)) {
        end++;
      }
      if (end - start < 1 || end - start > 4) continue;
      var after = end;
      if (after < b.length && b[after] == 118 && digit(after + 1)) after += 2;
      if (after == b.length || !alnum(after)) return int.parse(String.fromCharCodes(b.sublist(start, end)));
    }
    return null;
  }

  /// The season a path names outside an episode tag: a token `s2` / `s02`, or `season 2`, anywhere in the path.
  static int? seasonMarkerOf(String path) {
    final tokens = path.toLowerCase().split(RegExp('[^a-z0-9]+')).where((t) => t.isNotEmpty).toList();
    final twoDigits = RegExp(r'^\d{1,2}$');
    for (var i = 0; i < tokens.length; i++) {
      final token = tokens[i];
      if (token.startsWith('s') && twoDigits.hasMatch(token.substring(1))) return int.parse(token.substring(1));
      if (token == 'season' && i + 1 < tokens.length && twoDigits.hasMatch(tokens[i + 1])) {
        return int.parse(tokens[i + 1]);
      }
    }
    return null;
  }

  /// Whether a file is that episode: its `S01E02` / `1x02` tag, else an anime-style number whose season marker (when
  /// the path has one) agrees.
  static bool isEpisode(String path, int season, int number) {
    final tagged = episodeOf(path);
    if (tagged != null) return tagged == (season, number);
    if (animeEpisodeOf(path) != number) return false;
    final marker = seasonMarkerOf(path);
    return marker == null || marker == season;
  }

  static String _stem(String path) {
    final name = _lastPart(path);
    final dot = name.lastIndexOf('.');
    return dot < 0 ? name : name.substring(0, dot);
  }

  /// The TorBox file id to play (`docs/streaming-reliability.md`, "TorBox file pick"): by the add-on's file name
  /// (exact path, path ignoring case, name, name with `&` as `and`, name without extension), else the episode
  /// (largest match). A file name or episode that matches nothing gives null, so the caller fails over. Else
  /// [fileIdx] when it names a video (TorBox numbers files in the torrent's order), else the largest video; null when
  /// there is none.
  static int? pick(List<TorBoxFile> files, {int? fileIdx, String? filename, (int, int)? episode}) {
    final videos = files.where((f) => isVideo(f.name)).toList();
    final hint = filename?.trim() ?? '';
    if (hint.isNotEmpty) {
      final hintName = _lastPart(hint).toLowerCase();
      final hintStem = _stem(hint).toLowerCase();
      final rules = <bool Function(TorBoxFile)>[
        (f) => f.name == hint,
        (f) => f.name.toLowerCase() == hint.toLowerCase(),
        (f) => _lastPart(f.name).toLowerCase() == hintName,
        (f) => _lastPart(f.name).toLowerCase().replaceAll('&', 'and') == hintName.replaceAll('&', 'and'),
        (f) {
          final stem = _stem(f.name).toLowerCase();
          return stem == hintName || stem == hintStem;
        },
      ];
      for (final rule in rules) {
        for (final file in videos) {
          if (rule(file)) return file.id;
        }
      }
    }
    int? largest(Iterable<TorBoxFile> list) {
      TorBoxFile? best;
      for (final file in list) {
        if (best == null || best.size < file.size) best = file;
      }
      return best?.id;
    }

    if (episode != null) {
      final id = largest(videos.where((f) => isEpisode(f.name, episode.$1, episode.$2)));
      if (id != null) return id;
    }
    if (hint.isNotEmpty || episode != null) return null;
    if (fileIdx != null && fileIdx >= 0) {
      for (final file in videos) {
        if (file.id == fileIdx) return file.id;
      }
    }
    return largest(videos);
  }
}

/// A TorBox client for one API key over [MediaHttp], remembering the torrents it found or added this session (hash →
/// torrent), so the next episode of a season pack needs only `requestdl`.
///
/// The key travels in the `Authorization` header, except for `requestdl`, which TorBox only accepts as `token=` in
/// the query; that URL is built, sent and dropped. Transport errors become [TorBoxNetwork] (their text could hold the
/// URL), and [toString] never prints the key.
class TorBoxClient {
  TorBoxClient({
    required this._http,
    required String key,
    this.filesRetries = 3,
    this.filesWait = const Duration(milliseconds: 1500),
    DateTime Function()? now,
  }) : _key = key.trim(),
       _now = now ?? DateTime.now;

  final MediaHttp _http;
  final String _key;
  final DateTime Function() _now;
  final _known = <String, TorBoxTorrent>{};

  /// The account's torrent id per hash, kept after it was found or added, so a torrent whose files were not listed
  /// yet is read by id instead of by the whole list.
  final _ids = <String, int>{};

  /// Resolved links by hash and picked file, with when they were made.
  final _links = <String, (String, DateTime)>{};

  /// Links being fetched right now by hash and request, so the same ask made twice at once is fetched once.
  final _pending = <String, Future<String>>{};

  /// How long a resolved link is reused.
  static const linkTtl = Duration(minutes: 15);

  /// A torrent just added may need a moment before TorBox lists its files.
  final int filesRetries;
  final Duration filesWait;

  @override
  String toString() => 'TorBoxClient';

  Map<String, String> get _auth => {'Authorization': 'Bearer $_key', 'Accept': 'application/json'};

  Future<Uint8List> _send(MediaHttpMethod method, String url, {required Map<String, String> headers, Uint8List? body}) async {
    final MediaHttpResponse response;
    try {
      response = await _http.send(method, url, headers: headers, body: body);
    } catch (_) {
      throw const TorBoxNetwork();
    }
    final error = TorBoxApi.error(response.status, response.body);
    if (error != null) throw error;
    return response.body;
  }

  /// `GET /user/me`: validates the key; the plan for Settings.
  Future<TorBoxAccount> account() async => TorBoxApi.account(await _send(MediaHttpMethod.get, TorBoxApi.userUrl, headers: _auth));

  /// The hashes among [hashes] TorBox has cached (normalised), in one call; none asked when none is valid.
  Future<Set<String>> cached(List<String> hashes) async {
    final asked = TorBoxApi.checkCachedHashes(hashes);
    if (asked.isEmpty) return {};
    final body = await _send(
      MediaHttpMethod.post,
      TorBoxApi.checkCachedUrl,
      headers: {..._auth, 'Content-Type': 'application/json'},
      body: TorBoxApi.checkCachedBody(asked),
    );
    return TorBoxApi.cachedHashes(body);
  }

  Future<List<TorBoxTorrent>> myList() async => TorBoxApi.torrents(await _send(MediaHttpMethod.get, TorBoxApi.myListUrl, headers: _auth));

  Future<TorBoxTorrent?> torrent(int id) async {
    final list = TorBoxApi.torrents(await _send(MediaHttpMethod.get, TorBoxApi.torrentUrl(id), headers: _auth));
    return list.isEmpty ? null : list.first;
  }

  /// Adds a cached torrent to the account (`add_only_if_cached`); its id.
  Future<int> create(String hash) async {
    final body = await _send(
      MediaHttpMethod.post,
      TorBoxApi.createUrl,
      headers: {..._auth, 'Content-Type': 'multipart/form-data; boundary=${TorBoxApi.boundary}'},
      body: TorBoxApi.multipart(TorBoxApi.createForm(hash)),
    );
    return TorBoxApi.createdId(body);
  }

  /// The CDN link of one file.
  Future<String> requestDownload({required int torrentId, required int fileId}) async {
    final url = TorBoxApi.requestDownloadUrl(key: _key, torrentId: torrentId, fileId: fileId);
    return TorBoxApi.downloadUrl(await _send(MediaHttpMethod.get, url, headers: {'Accept': 'application/json'}));
  }

  /// The torrent with [raw] hash in the account: remembered, else found in `mylist`, else added (only when cached),
  /// with its files.
  Future<TorBoxTorrent> ensure(String raw) async {
    final hash = TorBoxApi.normalizeHash(raw);
    if (hash == null) throw const TorBoxInvalidHash();
    final known = _known[hash];
    if (known != null) return known;
    TorBoxTorrent? found;
    final knownId = _ids[hash];
    if (knownId != null) {
      final byId = await torrent(knownId);
      if (byId != null && byId.files.isNotEmpty) {
        _known[hash] = byId;
        return byId;
      }
      if (byId != null) found = byId;
    }
    found ??= TorBoxApi.find(await myList(), hash);
    TorBoxTorrent torrentWithFiles;
    if (found != null && found.files.isNotEmpty) {
      torrentWithFiles = found;
    } else {
      final id = found?.id ?? await create(hash);
      _ids[hash] = id;
      var tries = 0;
      while (true) {
        final listed = await torrent(id);
        if (listed != null && listed.files.isNotEmpty) {
          torrentWithFiles = listed;
          break;
        }
        tries++;
        if (tries >= filesRetries) throw const TorBoxNoVideo();
        await Future<void>.delayed(filesWait);
      }
    }
    _known[hash] = torrentWithFiles;
    _ids[hash] = torrentWithFiles.id;
    return torrentWithFiles;
  }

  /// The HTTPS link to play for a cached torrent stream: the torrent in the account, the right file, its link. A
  /// link is reused for [linkTtl] by torrent and file, and the same ask made while it is being fetched shares that
  /// fetch; a failed fetch is not remembered.
  Future<String> link({required String hash, int? fileIdx, String? filename, (int, int)? episode}) {
    final normalized = TorBoxApi.normalizeHash(hash) ?? hash;
    final ask = '$normalized|${fileIdx ?? ''}|${filename ?? ''}|${episode == null ? '' : '${episode.$1}x${episode.$2}'}';
    final running = _pending[ask];
    if (running != null) return running;
    final future = _fetchLink(hash: hash, normalized: normalized, fileIdx: fileIdx, filename: filename, episode: episode);
    _pending[ask] = future;
    void done() {
      if (identical(_pending[ask], future)) _pending.remove(ask);
    }

    future.then<void>((_) => done(), onError: (Object _) => done());
    return future;
  }

  Future<String> _fetchLink({
    required String hash,
    required String normalized,
    int? fileIdx,
    String? filename,
    (int, int)? episode,
  }) async {
    final torrent = await ensure(hash);
    final file = TorBoxFilePicker.pick(torrent.files, fileIdx: fileIdx, filename: filename, episode: episode);
    if (file == null) throw const TorBoxNoVideo();
    final cacheKey = '$normalized#$file';
    final cached = _links[cacheKey];
    if (cached != null && _now().difference(cached.$2) < linkTtl) return cached.$1;
    final url = await _requestLink(hash, torrent, file, fileIdx, filename, episode);
    _links[cacheKey] = (url, _now());
    return url;
  }

  Future<String> _requestLink(String hash, TorBoxTorrent torrent, int file, int? fileIdx, String? filename, (int, int)? episode) async {
    try {
      return await requestDownload(torrentId: torrent.id, fileId: file);
    } on TorBoxHttp catch (e) {
      if (e.status != 404) rethrow;
      // Removed from the account since: forget it and its id, and add it again once.
      _known.remove(torrent.hash);
      _ids.remove(torrent.hash);
      final again = await ensure(hash);
      final fileAgain = TorBoxFilePicker.pick(again.files, fileIdx: fileIdx, filename: filename, episode: episode);
      if (fileAgain == null) throw const TorBoxNoVideo();
      return requestDownload(torrentId: again.id, fileId: fileAgain);
    }
  }
}

/// The add-ons' torrents TorBox has cached, as the player lists them: a placeholder stream
/// (`yorin-torbox://<torrent key>`) labelled `TorBox · <add-on>` that the player's offer path resolves to TorBox's
/// HTTPS link when it plays. Not P2P: no torrent gate, ranked with web and debrid streams.
abstract final class TorBoxStreams {
  static const scheme = 'yorin-torbox';

  /// The debrid code the rows show ("TB ⚡").
  static const debridCode = 'TB';

  static String label(String addonName) => 'TorBox · $addonName';

  static String placeholderUrl(StremioTorrent torrent) => '$scheme://${torrent.key}';

  static bool isPlaceholder(String? url) => url?.startsWith('$scheme://') ?? false;

  /// The placeholder the player lists; nothing is asked of TorBox until it plays.
  static MediaStream stream(StremioTorrent torrent) => MediaStream(
    url: placeholderUrl(torrent),
    quality: torrent.quality,
    label: label(torrent.addonName),
    container: torrent.container,
  );

  /// The rows' subtitle: "TB ⚡ · Release · 1.4 GB · MKV".
  static String detailLine(StremioTorrent torrent) => '$debridCode ⚡ · ${torrent.detailLine}';
}
