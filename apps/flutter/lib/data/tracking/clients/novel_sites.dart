/// Novel Updates (tracker 7710) and NovelList (tracker 7711): reading lists without a public api, logged in through the
/// site's own page in a web view. Ported from iOS `NovelCore/Sites` (`NovelSites`, `NovelUpdates`, `NovelList`), which
/// ports Android's `NovelUpdatesApi`, `NovelListApi` and `NovelTrackers`. The list statuses are the shared ones
/// (1 reading, 2 completed, 3 on hold, 4 dropped, 5 plan to read, 6 rereading).
///
/// Pages and answers are read defensively: a part that is missing gives null or an empty list, never a crash, and the
/// caller turns that into a message. The page selectors and the notes convention ("total chapters read: N") follow the
/// open-source Tsundoku app (Apache-2.0, https://github.com/tsundoku-otaku/tsundoku).
library;

import 'dart:async';
import 'dart:collection';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:html/parser.dart' as html_parser;

abstract final class NovelSites {
  static const novelUpdatesId = 7710;
  static const novelListId = 7711;

  static String name(int trackerId) => switch (trackerId) {
        novelUpdatesId => 'Novel Updates',
        novelListId => 'NovelList',
        _ => 'Tracker $trackerId',
      };

  /// The lettered badge: initials and brand colour (0xRRGGBB).
  static String initials(int trackerId) => trackerId == novelUpdatesId ? 'NU' : 'NL';

  static int brandColor(int trackerId) => trackerId == novelUpdatesId ? 0x1B6EA8 : 0x6D4AFF;

  /// The status a missing or unknown stored value stands for.
  static int status(int stored) => stored >= 1 && stored <= 6 ? stored : 1;
}

class NovelSiteHit {
  const NovelSiteHit({required this.remoteId, required this.title, this.altTitles = const [], this.cover, required this.url});

  final int remoteId;
  final String title;
  final List<String> altTitles;
  final String? cover;
  final String url;
}

/// The user's entry as the site holds it: progress is chapters read.
class NovelSiteEntry {
  const NovelSiteEntry({required this.remoteId, required this.status, required this.progress, required this.score, required this.remoteUrl});

  final int remoteId;
  final int status;
  final int progress;
  final double score;
  final String remoteUrl;

  @override
  bool operator ==(Object other) =>
      other is NovelSiteEntry &&
      other.remoteId == remoteId &&
      other.status == status &&
      other.progress == progress &&
      other.score == score &&
      other.remoteUrl == remoteUrl;

  @override
  int get hashCode => Object.hash(remoteId, status, progress, score, remoteUrl);
}

/// The part of a novel track the sites need.
class NovelSiteTrack {
  const NovelSiteTrack({
    required this.remoteId,
    required this.status,
    required this.lastChapterRead,
    required this.score,
    required this.remoteUrl,
  });

  final int remoteId;
  final int status;
  final double lastChapterRead;
  final double score;
  final String remoteUrl;
}

enum NovelSiteErrorKind { needsLogin, http, message }

class NovelSiteError implements Exception {
  const NovelSiteError._(this.kind, this.text, this.code);

  /// The session is missing, refused or a challenge page came back: log in again.
  const NovelSiteError.needsLogin(String site) : this._(NovelSiteErrorKind.needsLogin, site, 0);
  const NovelSiteError.http(int code) : this._(NovelSiteErrorKind.http, '', code);
  const NovelSiteError.message(String text) : this._(NovelSiteErrorKind.message, text, 0);

  final NovelSiteErrorKind kind;

  /// The site's name (needsLogin) or the message.
  final String text;
  final int code;

  bool get isNeedsLogin => kind == NovelSiteErrorKind.needsLogin;

  @override
  bool operator ==(Object other) => other is NovelSiteError && other.kind == kind && other.text == text && other.code == code;

  @override
  int get hashCode => Object.hash(kind, text, code);

  @override
  String toString() => switch (kind) {
        NovelSiteErrorKind.needsLogin => 'Not authenticated: Log in to $text again',
        NovelSiteErrorKind.http => 'The site answered HTTP $code.',
        NovelSiteErrorKind.message => text,
      };
}

/// What a tracker needs of its login: the session secret (Novel Updates: the site's cookies; NovelList: the JWT of its
/// session cookie).
abstract interface class NovelWebSession {
  bool get isLoggedIn;
  String? secret();
  void save(String secret);
}

class NovelWebRequest {
  const NovelWebRequest(this.method, this.url, {this.headers = const {}, this.body});

  final String method;
  final String url;
  final Map<String, String> headers;
  final String? body;

  String? header(String name) {
    final lower = name.toLowerCase();
    for (final e in headers.entries) {
      if (e.key.toLowerCase() == lower) return e.value;
    }
    return null;
  }
}

class NovelWebReply {
  const NovelWebReply(this.code, this.body);

  final int code;
  final String body;
}

/// Sends one request; tests answer from a script instead of the network.
typedef NovelWebTransport = Future<NovelWebReply> Function(NovelWebRequest request);

/// One request with no cookie storage (the login's own cookie or token is sent by hand), short timeouts and an answer
/// capped at 4 MB so a wrong page can't fill memory (iOS `NovelSiteTrackers.live`).
Future<NovelWebReply> liveNovelTransport(NovelWebRequest request, {Dio? dio}) async {
  final client = dio ??
      Dio(BaseOptions(
        connectTimeout: const Duration(seconds: 20),
        receiveTimeout: const Duration(seconds: 20),
        sendTimeout: const Duration(seconds: 20),
        responseType: ResponseType.bytes,
        validateStatus: (_) => true,
      ));
  final response = await client.request<List<int>>(
    request.url,
    data: request.body,
    options: Options(method: request.method, headers: request.headers, responseType: ResponseType.bytes, validateStatus: (_) => true),
  );
  final bytes = response.data ?? const <int>[];
  final capped = bytes.length > 4 * 1024 * 1024 ? bytes.sublist(0, 4 * 1024 * 1024) : bytes;
  return NovelWebReply(response.statusCode ?? 0, utf8.decode(capped, allowMalformed: true));
}

/// One request at a time, a short pause between two: how these sites without an api are asked.
class NovelRequestGate {
  NovelRequestGate({this.pause = const Duration(milliseconds: 600)});

  final Duration pause;
  DateTime _last = DateTime.fromMillisecondsSinceEpoch(0);
  bool _busy = false;
  final Queue<Completer<void>> _waiters = Queue();

  Future<void> _acquire() async {
    if (_busy) {
      final waiter = Completer<void>();
      _waiters.add(waiter);
      await waiter.future;
    } else {
      _busy = true;
    }
  }

  void _release() {
    _last = DateTime.now();
    if (_waiters.isEmpty) {
      _busy = false;
    } else {
      _waiters.removeFirst().complete();
    }
  }

  Future<T> run<T>(Future<T> Function() block) async {
    await _acquire();
    try {
      final wait = _last.add(pause).difference(DateTime.now());
      if (wait > Duration.zero) await Future<void>.delayed(wait);
      return await block();
    } finally {
      _release();
    }
  }
}

abstract final class SiteText {
  /// A form body; everything but letters, digits and `-._~` is percent-encoded (a space is `%20`).
  static String formEncode(List<(String, String)> pairs) {
    String encode(String text) {
      final out = StringBuffer();
      for (final byte in utf8.encode(text)) {
        final c = byte;
        final plain = (c >= 0x30 && c <= 0x39) ||
            (c >= 0x41 && c <= 0x5A) ||
            (c >= 0x61 && c <= 0x7A) ||
            c == 0x2D ||
            c == 0x2E ||
            c == 0x5F ||
            c == 0x7E;
        if (plain) {
          out.writeCharCode(c);
        } else {
          out.write('%${c.toRadixString(16).toUpperCase().padLeft(2, '0')}');
        }
      }
      return out.toString();
    }

    return pairs.map((p) => '${encode(p.$1)}=${encode(p.$2)}').join('&');
  }

  /// Capture groups of the first match (index 0 is the whole match).
  static List<String>? first(String pattern, String text, {bool caseInsensitive = false}) {
    final match = RegExp(pattern, caseSensitive: !caseInsensitive).firstMatch(text);
    if (match == null) return null;
    return [for (var i = 0; i <= match.groupCount; i++) match.group(i) ?? ''];
  }

  static List<List<String>> all(String pattern, String text) => [
        for (final match in RegExp(pattern).allMatches(text)) [for (var i = 0; i <= match.groupCount; i++) match.group(i) ?? ''],
      ];

  /// Decodes base64 or base64url, tolerating a cut-off end: the access token is at the start of the session, so a first
  /// chunk alone decodes far enough to hold it.
  static String? decodeBase64(String blob) {
    var clean = blob.replaceAll('-', '+').replaceAll('_', '/');
    while (clean.endsWith('=')) {
      clean = clean.substring(0, clean.length - 1);
    }
    // One character over a whole group can't be decoded; two or three are the end of the data
    if (clean.length % 4 == 1) clean = clean.substring(0, clean.length - 1);
    clean += '=' * ((4 - clean.length % 4) % 4);
    try {
      return utf8.decode(base64.decode(clean), allowMalformed: true);
    } on FormatException {
      return null;
    }
  }
}

// MARK: Novel Updates

/// What novelupdates.com's pages and ajax answers say.
abstract final class NovelUpdatesPages {
  static const base = 'https://www.novelupdates.com';
  static const loginUrl = '$base/login';

  /// Cloudflare ties its clearance to the browser's identity: the web view and the requests use the same one.
  static const userAgent = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64; rv:141.0) Gecko/20100101 Firefox/141.0';

  /// The cookie WordPress sets once the user is logged in.
  static bool isLoggedInCookie(String? cookies) => cookies?.contains('wordpress_logged_in') ?? false;

  /// The reading lists every account has: 0 Reading, 1 Completed, 2 Plan to Read, 3 On Hold, 4 Dropped.
  static int statusOfList(int id) => switch (id) {
        1 => 2,
        2 => 5,
        3 => 3,
        4 => 4,
        _ => 1, // reading, and a list the user made
      };

  static int listOfStatus(int status) => switch (NovelSites.status(status)) {
        1 || 6 => 0,
        2 => 1,
        5 => 2,
        3 => 3,
        _ => 4,
      };

  static String _absolute(String href) {
    if (href.isEmpty) return '';
    return Uri.parse('$base/').resolve(href).toString();
  }

  static String _clean(String text) => text.replaceAll(RegExp(r'\s+'), ' ').trim();

  /// The series-finder results; a result without a numeric id is left out (nothing can be sent for it).
  static List<NovelUpdatesHit> parseSearch(String html) {
    final doc = html_parser.parse(html);
    final out = <NovelUpdatesHit>[];
    for (final box in doc.querySelectorAll('div.search_main_box_nu')) {
      final link = box.querySelector('div.search_title a');
      final sidBox = box.querySelector('span[id^=sid]');
      if (link == null || sidBox == null) continue;
      final digits = SiteText.first(r'sid(\d+)', sidBox.id)?[1];
      final id = digits == null ? null : int.tryParse(digits);
      final title = _clean(link.text);
      if (id == null || title.isEmpty) continue;
      final href = link.attributes['href'] ?? '';
      final src = box.querySelector('div.search_img_nu img')?.attributes['src'] ?? '';
      final cover = _absolute(src);
      out.add(NovelUpdatesHit(id: id, title: title, url: _absolute(href), cover: cover.isEmpty ? null : cover));
    }
    return out;
  }

  /// Whether the page is a search result page at all, as opposed to a challenge or a changed layout.
  static bool looksLikeSearch(String html) =>
      html.contains('search_main_box_nu') || html.contains('series-finder') || html.contains('search_results');

  /// The numeric post id of a series page: the shortlink, the activity-stats link or the hidden input.
  static int? parseSeriesId(String html) {
    final doc = html_parser.parse(html);
    final shortlink = doc.querySelector('link[rel=shortlink]')?.attributes['href'];
    if (shortlink != null) {
      final digits = SiteText.first(r'[?&]p=(\d+)', shortlink)?[1];
      final id = digits == null ? null : int.tryParse(digits);
      if (id != null) return id;
    }
    final stats = doc.querySelector('a[href*=activity-stats]')?.attributes['href'];
    if (stats != null) {
      final digits = SiteText.first(r'seriesid=(\d+)', stats)?[1];
      final id = digits == null ? null : int.tryParse(digits);
      if (id != null) return id;
    }
    return int.tryParse(doc.querySelector('input#mypostid')?.attributes['value'] ?? '');
  }

  /// What a series page says about the user's list.
  static NovelUpdatesListing parseListing(String html) {
    final doc = html_parser.parse(html);
    final box = doc.querySelector('div.sticon');
    if (box == null) return const NovelUpdatesListing.unknown();
    if (box.querySelector('img[src*="addme.png"]') != null) return const NovelUpdatesListing.notListed();
    final href = box.querySelector('span.sttitle a')?.attributes['href'] ?? '';
    final digits = SiteText.first(r'list=(\d+)', href)?[1];
    final id = digits == null ? null : int.tryParse(digits);
    return id == null ? const NovelUpdatesListing.unknown() : NovelUpdatesListing.on(id);
  }

  /// Reads the `wi_notestagsfic` answer: a JSON object that WordPress follows with a stray `0`. Null when the answer
  /// isn't that (the caller must not write then, or it would replace the user's notes).
  static NovelUpdatesNotes? parseNotes(String body) {
    final start = body.indexOf('{');
    final end = body.lastIndexOf('}');
    if (start < 0 || end < 0 || start >= end) return null;
    Object? object;
    try {
      object = jsonDecode(body.substring(start, end + 1));
    } on FormatException {
      return null;
    }
    if (object is! Map) return null;
    if (object['notes'] == null && object['tags'] == null) return null;
    return NovelUpdatesNotes(
      notes: object['notes'] is String ? object['notes'] as String : '',
      tags: object['tags'] is String ? object['tags'] as String : '',
    );
  }

  static final _progress = RegExp(r'total\s+chapters\s+read:\s*(\d+)', caseSensitive: false);

  /// The chapters read the notes record, 0 when they don't.
  static int progressOfNotes(String notes) {
    final match = _progress.firstMatch(notes);
    return match == null ? 0 : int.tryParse(match.group(1)!) ?? 0;
  }

  /// The notes with the chapter count set to [chapters]; every other word, line and tag stays as it is.
  static String withProgress(String notes, {required int chapters}) {
    final line = 'total chapters read: $chapters';
    if (_progress.hasMatch(notes)) return notes.replaceAllMapped(_progress, (_) => line);
    if (notes.trim().isEmpty) return line;
    final separator = notes.toLowerCase().contains('<br') ? '<br/>' : '\n';
    return '$notes$separator$line';
  }

  /// A Cloudflare challenge or block, which no login of ours can answer.
  static bool isChallenge({required int code, required String body}) =>
      code == 403 || code == 503 || body.contains('<title>Just a moment...</title>');
}

class NovelUpdatesHit {
  const NovelUpdatesHit({required this.id, required this.title, required this.url, this.cover});
  final int id;
  final String title;
  final String url;
  final String? cover;
}

class NovelUpdatesListing {
  /// The page has no list control: logged out, or a layout this app doesn't know.
  const NovelUpdatesListing.unknown() : this._(isUnknown: true, isNotListed: false, list: 0);
  const NovelUpdatesListing.notListed() : this._(isUnknown: false, isNotListed: true, list: 0);
  const NovelUpdatesListing.on(int list) : this._(isUnknown: false, isNotListed: false, list: list);
  const NovelUpdatesListing._({required this.isUnknown, required this.isNotListed, required this.list});

  final bool isUnknown;
  final bool isNotListed;

  /// The list the series is on (meaningful only when listed).
  final int list;

  @override
  bool operator ==(Object other) =>
      other is NovelUpdatesListing && other.isUnknown == isUnknown && other.isNotListed == isNotListed && other.list == list;

  @override
  int get hashCode => Object.hash(isUnknown, isNotListed, list);
}

class NovelUpdatesNotes {
  const NovelUpdatesNotes({required this.notes, required this.tags});
  final String notes;
  final String tags;

  @override
  bool operator ==(Object other) => other is NovelUpdatesNotes && other.notes == notes && other.tags == tags;

  @override
  int get hashCode => Object.hash(notes, tags);
}

/// Novel Updates as a tracker: only reads and writes what the user asks for (search, bind, a chapter read); never lists
/// or refreshes the whole library. The reading list is the status; chapters read live in the entry's notes as
/// `total chapters read: N`; there is no score and no date on the site.
class NovelUpdatesApi {
  NovelUpdatesApi({required this.session, required this.transport, NovelRequestGate? gate}) : gate = gate ?? NovelRequestGate();

  static const name = 'Novel Updates';
  static const _ajax = '${NovelUpdatesPages.base}/wp-admin/admin-ajax.php';

  final NovelWebSession session;
  final NovelWebTransport transport;
  final NovelRequestGate gate;

  /// The list each series was last moved to in this run, so a chapter read doesn't move it again.
  final Map<int, int> _movedTo = {};

  NovelSiteError _needsLogin() => const NovelSiteError.needsLogin(name);

  Future<NovelWebReply> _send(String url, {List<(String, String)>? form}) async {
    final cookies = session.secret();
    if (cookies == null) throw _needsLogin();
    final headers = {
      'Cookie': cookies,
      'User-Agent': NovelUpdatesPages.userAgent,
      'Referer': '${NovelUpdatesPages.base}/',
      'Accept-Language': 'en-US,en;q=0.7',
      if (form != null) 'Content-Type': 'application/x-www-form-urlencoded; charset=UTF-8',
    };
    final request = NovelWebRequest(form == null ? 'GET' : 'POST', url, headers: headers, body: form == null ? null : SiteText.formEncode(form));
    final reply = await gate.run(() => transport(request));
    if (NovelUpdatesPages.isChallenge(code: reply.code, body: reply.body)) throw _needsLogin();
    if (reply.code < 200 || reply.code > 299) throw NovelSiteError.http(reply.code);
    return reply;
  }

  Future<List<NovelSiteHit>> search(String query) async {
    final text = query.trim();
    if (text.isEmpty) return const [];
    final url = Uri.parse('${NovelUpdatesPages.base}/series-finder/').replace(
      query: 'sf=1&sh=${Uri.encodeComponent(text)}&sort=sdate&order=desc',
    );
    final body = (await _send(url.toString())).body;
    final hits = NovelUpdatesPages.parseSearch(body);
    if (hits.isEmpty && !NovelUpdatesPages.looksLikeSearch(body)) {
      throw const NovelSiteError.message("Novel Updates answered with a page this app can't read. Try again later.");
    }
    return [for (final h in hits) NovelSiteHit(remoteId: h.id, title: h.title, cover: h.cover, url: h.url)];
  }

  Future<NovelUpdatesNotes> _notes(int id) async {
    final body = (await _send(_ajax, form: [('action', 'wi_notestagsfic'), ('strSID', '$id')])).body;
    final notes = NovelUpdatesPages.parseNotes(body);
    if (notes == null) throw const NovelSiteError.message("Novel Updates didn't return your notes in a form this app can read.");
    return notes;
  }

  Future<NovelSiteEntry?> entry({required int remoteId}) async {
    final html = (await _send('${NovelUpdatesPages.base}/series/?p=$remoteId')).body;
    final listing = NovelUpdatesPages.parseListing(html);
    if (listing.isNotListed) return null;
    if (listing.isUnknown) throw _needsLogin();
    _movedTo[remoteId] = listing.list;
    final current = await _notes(remoteId);
    final progress = NovelUpdatesPages.progressOfNotes(current.notes);
    return NovelSiteEntry(
      remoteId: remoteId,
      status: NovelUpdatesPages.statusOfList(listing.list),
      progress: progress,
      score: 0,
      remoteUrl: '${NovelUpdatesPages.base}/?p=$remoteId',
    );
  }

  Future<void> save(NovelSiteTrack track) async {
    final id = track.remoteId;
    final list = NovelUpdatesPages.listOfStatus(track.status);
    if (_movedTo[id] != list) {
      await _send('${NovelUpdatesPages.base}/updatelist.php?sid=$id&lid=$list&act=move');
      _movedTo[id] = list;
    }
    final chapters = track.lastChapterRead.toInt();
    if (chapters >= 1) {
      final current = await _notes(id);
      if (NovelUpdatesPages.progressOfNotes(current.notes) != chapters) {
        await _send(_ajax, form: [
          ('action', 'wi_rlnotes'),
          ('strSID', '$id'),
          ('strNotes', NovelUpdatesPages.withProgress(current.notes, chapters: chapters)),
          ('strTags', current.tags),
        ]);
      }
    }
  }
}

// MARK: NovelList

/// NovelList keeps its session in a cookie named `novellist` (or `novellist.0`, `novellist.1`, ... when it is too long
/// for one cookie): `base64-` and the base64 of a JSON session whose `access_token` is the JWT the api wants.
abstract final class NovelListAuth {
  /// The JWT in a cookie header (`a=b; novellist.0=...`), or null when there is no NovelList session in it.
  static String? tokenFromCookies(String? header) {
    if (header == null || header.trim().isEmpty) return null;
    final whole = SiteText.first(r'(?:^|;\s*)novellist=([^;]*)', header)?[1];
    var joined = whole == null || whole.isEmpty ? null : whole;
    if (joined == null) {
      final chunks = <(int, String)>[
        for (final m in SiteText.all(r'(?:^|;\s*)novellist\.(\d+)=([^;]*)', header))
          if (int.tryParse(m[1]) case final index?) (index, m[2]),
      ]..sort((a, b) => a.$1.compareTo(b.$1));
      final text = chunks.map((c) => c.$2).join();
      joined = text.isEmpty ? null : text;
    }
    return joined == null ? null : tokenFromSession(joined);
  }

  /// The JWT in one cookie value: the session JSON or a bare token (with or without `Bearer `).
  static String? tokenFromSession(String value) {
    var trimmed = value.trim();
    trimmed = trimmed.replaceAll(RegExp('^"+|"+\$'), '').trim();
    var raw = trimmed;
    if (trimmed.contains('%')) {
      try {
        raw = Uri.decodeFull(trimmed);
      } on Object {
        raw = trimmed;
      }
    }
    if (raw.isEmpty) return null;
    final blob = SiteText.first(r'base64-([A-Za-z0-9+/=_-]+)', raw)?[1];
    if (blob != null) {
      final json = SiteText.decodeBase64(blob);
      final token = json == null ? null : SiteText.first(r'"access_token"\s*:\s*"([^"]+)"', json)?[1];
      if (token != null) return token;
    }
    final direct = SiteText.first(r'"access_token"\s*:\s*"([^"]+)"', raw)?[1];
    if (direct != null) return direct;
    return SiteText.first(r'eyJ[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+', raw)?[0];
  }

  /// The token's `exp` in epoch seconds, or null when it can't be read.
  static int? expiresAt(String token) {
    final parts = token.split('.');
    if (parts.length <= 1) return null;
    final json = SiteText.decodeBase64(parts[1]);
    if (json == null) return null;
    final exp = SiteText.first(r'"exp"\s*:\s*(\d+)', json)?[1];
    return exp == null ? null : int.tryParse(exp);
  }

  /// Expired, or about to be (a minute's margin). A token whose end can't be read counts as valid.
  static bool isExpired(String token, {int? now}) {
    final at = now ?? DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final exp = expiresAt(token);
    return exp != null && exp <= at + 60;
  }
}

class NovelListHit {
  const NovelListHit({required this.remoteId, required this.uuid, required this.title, this.altTitles = const [], this.cover, required this.url});
  final int remoteId;
  final String uuid;
  final String title;
  final List<String> altTitles;
  final String? cover;
  final String url;
}

class NovelListEntry {
  const NovelListEntry({required this.status, required this.chapters, required this.rating});
  final int status;
  final int chapters;
  final int rating;

  @override
  bool operator ==(Object other) => other is NovelListEntry && other.status == status && other.chapters == chapters && other.rating == rating;

  @override
  int get hashCode => Object.hash(status, chapters, rating);
}

/// NovelList's answers and bodies.
abstract final class NovelListPages {
  static const site = 'https://www.novellist.co';
  static const loginUrl = '$site/login';
  static const api = 'https://novellist-be-960019704910.asia-east1.run.app';

  /// A stable positive number from a uuid: its first 60 bits (a non-hex id falls back to Java's string hash, as Android
  /// does).
  static int remoteIdOfUuid(String uuid) {
    final alnum = uuid.runes.where((r) => RegExp(r'[\p{L}\p{N}]', unicode: true).hasMatch(String.fromCharCode(r)));
    final hex = String.fromCharCodes(alnum.take(15));
    final value = int.tryParse(hex, radix: 16);
    if (value != null) return value;
    var hash = 0;
    for (final unit in uuid.codeUnits) {
      hash = (hash * 31 + unit) & 0xFFFFFFFF;
    }
    if (hash >= 0x80000000) hash -= 0x100000000;
    return hash & 0x7FFFFFFF;
  }

  /// The uuid after `#` in a track's url.
  static String? uuidOfUrl(String url) {
    final hash = url.indexOf('#');
    if (hash < 0) return null;
    final text = url.substring(hash + 1);
    return text.trim().isEmpty ? null : text;
  }

  static String? _text(Map object, String key) {
    final value = object[key];
    return value is String && value.trim().isNotEmpty ? value : null;
  }

  /// The results of `/api/novels/filter`: an array, or an object holding one; a result without an id is dropped.
  static List<NovelListHit> parseSearch(String body) {
    Object? root;
    try {
      root = jsonDecode(body);
    } on FormatException {
      return const [];
    }
    List? array;
    if (root is List) {
      array = root;
    } else if (root is Map) {
      for (final key in const ['novels', 'results', 'data', 'items']) {
        if (root[key] is List) {
          array = root[key] as List;
          break;
        }
      }
    }
    if (array == null) return const [];
    final out = <NovelListHit>[];
    for (final element in array) {
      if (element is! Map) continue;
      final uuid = _text(element, 'id');
      if (uuid == null) continue;
      final titles = [for (final key in const ['english_title', 'raw_title', 'title']) ?_text(element, key)];
      if (titles.isEmpty) continue;
      final slug = _text(element, 'slug') ?? uuid;
      out.add(NovelListHit(
        remoteId: remoteIdOfUuid(uuid),
        uuid: uuid,
        title: titles.first,
        altTitles: titles.skip(1).toList(),
        cover: _text(element, 'cover_image_link') ?? _text(element, 'image_url'),
        url: '$site/novels/$slug#$uuid',
      ));
    }
    return out;
  }

  static int statusOfApi(String? status) => switch (status?.toUpperCase()) {
        'COMPLETED' => 2,
        'PLANNED' || 'PLAN_TO_READ' => 5,
        'DROPPED' => 4,
        'ON_HOLD' || 'PAUSED' => 3,
        _ => 1, // IN_PROGRESS, READING and anything else
      };

  /// NovelList has no On hold that is known to be accepted: it is kept as Planned.
  static String apiStatus(int status) => switch (NovelSites.status(status)) {
        2 => 'COMPLETED',
        5 || 3 => 'PLANNED',
        4 => 'DROPPED',
        _ => 'IN_PROGRESS',
      };

  /// The user's entry: null when the answer has no status (the novel isn't on their list) or isn't an object.
  static NovelListEntry? parseEntry(String body) {
    Object? object;
    try {
      object = jsonDecode(body);
    } on FormatException {
      return null;
    }
    if (object is! Map) return null;
    final map = object;
    final status = _text(map, 'status');
    if (status == null) return null;
    int number(String key) {
      final value = map[key];
      if (value is num) return value.toInt();
      if (value is String) return double.tryParse(value)?.toInt() ?? 0;
      return 0;
    }

    return NovelListEntry(
      status: statusOfApi(status),
      chapters: number('chapter_count') < 0 ? 0 : number('chapter_count'),
      rating: number('rating').clamp(0, 10),
    );
  }

  /// The PUT body; the rating is left out below 1, which the api answers with a 422.
  static Map<String, Object> updateBody({required int status, required int chapters, required int rating}) => {
        'status': apiStatus(status),
        'chapter_count': chapters < 0 ? 0 : chapters,
        if (rating >= 1) 'rating': rating > 10 ? 10 : rating,
      };
}

/// Remembers the uuid behind a track's numeric remote id (the track row's url carries it too).
abstract interface class NovelListIds {
  String? uuid(int remoteId);
  void remember(String uuid, int remoteId);
}

class MemoryNovelListIds implements NovelListIds {
  final Map<int, String> map = {};

  @override
  String? uuid(int remoteId) => map[remoteId];

  @override
  void remember(String uuid, int remoteId) => map[remoteId] = uuid;
}

/// NovelList as a tracker: its web app's own api with the JWT the login page leaves in the `novellist` cookie. Reads and
/// writes the user's reading-list entry of one novel (status, chapters, rating 1-10) only when the user binds or reads a
/// chapter; never lists or refreshes the library.
class NovelListApi {
  NovelListApi({
    required this.session,
    required this.transport,
    required this.ids,
    Future<String?> Function()? cookies,
    NovelRequestGate? gate,
  })  : cookies = cookies ?? (() async => null),
        gate = gate ?? NovelRequestGate();

  static const name = 'NovelList';

  final NovelWebSession session;
  final NovelWebTransport transport;
  final NovelListIds ids;

  /// The web view's cookies for novellist.co, to pick up a renewed session without a new login.
  final Future<String?> Function() cookies;
  final NovelRequestGate gate;

  NovelSiteError _needsLogin() => const NovelSiteError.needsLogin(name);

  /// The token to send: the stored one, or a newer one from the web view's cookies when it has run out.
  Future<String> _token() async {
    final stored = session.secret();
    if (stored == null) throw _needsLogin();
    if (!NovelListAuth.isExpired(stored)) return stored;
    final fresh = await _renewed(stored);
    if (fresh == null) throw _needsLogin();
    return fresh;
  }

  Future<String?> _renewed(String old) async {
    final fresh = NovelListAuth.tokenFromCookies(await cookies());
    if (fresh == null || fresh == old || NovelListAuth.isExpired(fresh)) return null;
    session.save(fresh);
    return fresh;
  }

  NovelWebRequest _request(String path, {String? token, required String method, Map<String, Object?>? body}) {
    String? encoded;
    if (body != null) {
      final sorted = SplayTreeMap<String, Object?>.of(body);
      encoded = jsonEncode(sorted);
    }
    return NovelWebRequest(method, '${NovelListPages.api}$path', headers: {
      'Accept': 'application/json',
      'Origin': NovelListPages.site,
      'Referer': '${NovelListPages.site}/',
      if (token != null) 'Authorization': 'Bearer $token',
      if (body != null) 'Content-Type': 'application/json',
    }, body: encoded);
  }

  Future<NovelWebReply> _send(NovelWebRequest request) => gate.run(() => transport(request));

  /// One call with the login; a refused token is renewed from the cookies once, else the user logs in again.
  Future<NovelWebReply> _authed(String path, {required String method, Map<String, Object?>? body}) async {
    var token = await _token();
    var reply = await _send(_request(path, token: token, method: method, body: body));
    if (reply.code == 401 || reply.code == 403) {
      final fresh = await _renewed(token);
      if (fresh == null) throw _needsLogin();
      token = fresh;
      reply = await _send(_request(path, token: token, method: method, body: body));
      if (reply.code == 401 || reply.code == 403) throw _needsLogin();
    }
    return reply;
  }

  Future<List<NovelSiteHit>> search(String query) async {
    final text = query.trim();
    if (text.isEmpty) return const [];
    final reply = await _send(_request('/api/novels/filter', method: 'POST', body: {
      'page': 1,
      'sort_order': 'MOST_TRENDING',
      'title_search_query': text,
      'language': 'UNKNOWN',
      'label_ids': <String>[],
      'excluded_label_ids': <String>[],
    }));
    if (reply.code < 200 || reply.code > 299) throw NovelSiteError.http(reply.code);
    return [
      for (final hit in NovelListPages.parseSearch(reply.body))
        () {
          ids.remember(hit.uuid, hit.remoteId);
          return NovelSiteHit(remoteId: hit.remoteId, title: hit.title, altTitles: hit.altTitles, cover: hit.cover, url: hit.url);
        }(),
    ];
  }

  Future<NovelSiteEntry?> entry({required int remoteId}) async {
    final uuid = ids.uuid(remoteId);
    if (uuid == null) return null;
    final reply = await _authed('/api/users/current/reading-list/$uuid', method: 'GET');
    if (reply.code == 404) return null;
    if (reply.code < 200 || reply.code > 299) throw NovelSiteError.http(reply.code);
    final entry = NovelListPages.parseEntry(reply.body);
    if (entry == null) throw const NovelSiteError.message("NovelList answered in a form this app can't read.");
    return NovelSiteEntry(remoteId: remoteId, status: entry.status, progress: entry.chapters, score: entry.rating.toDouble(), remoteUrl: '');
  }

  Future<void> save(NovelSiteTrack track) async {
    final uuid = NovelListPages.uuidOfUrl(track.remoteUrl) ?? ids.uuid(track.remoteId);
    if (uuid == null) throw const NovelSiteError.message('NovelList: pick this novel again to link it.');
    ids.remember(uuid, track.remoteId);
    final body = NovelListPages.updateBody(status: track.status, chapters: track.lastChapterRead.toInt(), rating: track.score.toInt());
    final reply = await _authed('/api/users/current/reading-list/$uuid', method: 'PUT', body: body);
    if (reply.code == 422) throw NovelSiteError.message("NovelList didn't accept this update (status ${reply.code}).");
    if (reply.code < 200 || reply.code > 299) throw NovelSiteError.http(reply.code);
  }
}
