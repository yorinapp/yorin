/// AniList's public GraphQL API for Discover and Schedule, without an account (port of `AniListCatalogClient`).
/// Answers are cached for [ttl] (6 h; the schedule for [scheduleTtl]). Requests go one at a time, [gap] apart. A 429
/// is honoured: its `Retry-After` blocks further requests until then, and meanwhile a stale cached answer is served
/// when there is one.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';

import 'anilist_queries.dart';
import 'catalog_models.dart';
import '../../../l10n/l10n.dart';

/// AniList asked us to slow down and nothing cached could stand in. [retryAt] is when it accepts requests again.
class AniListRateLimited implements Exception {
  const AniListRateLimited(this.retryAt);
  final DateTime retryAt;

  @override
  String toString() => currentL10n().mediaAniListBusy;
}

class AniListHttpError implements Exception {
  const AniListHttpError(this.status);
  final int status;

  @override
  String toString() => currentL10n().mediaAniListHttpError(status);
}

/// What the client needs from an HTTP answer.
class AniListResponse {
  const AniListResponse({required this.status, this.retryAfter, required this.body});
  final int status;
  final String? retryAfter;
  final String body;
}

typedef AniListTransport = Future<AniListResponse> Function(String body);

/// Stored AniList answers: the body and when it was fetched.
abstract interface class CatalogCache {
  ({DateTime fetchedAt, String body})? get(String key);
  void put(String key, DateTime fetchedAt, String body);
}

class MemoryCatalogCache implements CatalogCache {
  final _entries = <String, ({DateTime fetchedAt, String body})>{};

  @override
  ({DateTime fetchedAt, String body})? get(String key) => _entries[key];

  @override
  void put(String key, DateTime fetchedAt, String body) => _entries[key] = (fetchedAt: fetchedAt, body: body);
}

/// One file per request under [directory], with a memory layer in front; survives restarts.
class FileCatalogCache implements CatalogCache {
  FileCatalogCache(this.directory);

  final Directory directory;
  final _memory = MemoryCatalogCache();

  @override
  ({DateTime fetchedAt, String body})? get(String key) {
    final hit = _memory.get(key);
    if (hit != null) return hit;
    try {
      final text = File('${directory.path}/$key.json').readAsStringSync();
      final newline = text.indexOf('\n');
      if (newline < 0) return null;
      final stamp = int.tryParse(text.substring(0, newline));
      if (stamp == null) return null;
      final entry = (fetchedAt: DateTime.fromMillisecondsSinceEpoch(stamp), body: text.substring(newline + 1));
      _memory.put(key, entry.fetchedAt, entry.body);
      return entry;
    } on FileSystemException {
      return null;
    }
  }

  @override
  void put(String key, DateTime fetchedAt, String body) {
    _memory.put(key, fetchedAt, body);
    try {
      directory.createSync(recursive: true);
      File('${directory.path}/$key.json').writeAsStringSync('${fetchedAt.millisecondsSinceEpoch}\n$body');
    } on FileSystemException {
      // The memory layer still has it.
    }
  }
}

class AniListCatalogClient {
  AniListCatalogClient({
    AniListTransport? transport,
    required this.cache,
    DateTime Function()? now,
    Future<void> Function(Duration)? sleep,
    this.ttl = const Duration(hours: 6),
    this.scheduleTtl = const Duration(minutes: 30),
    this.gap = const Duration(milliseconds: 350),
  })  : _transport = transport ?? dioTransport(),
        _now = now ?? DateTime.now,
        _sleep = sleep ?? Future<void>.delayed;

  static const maxSchedulePages = 4;
  static const _defaultRetryAfter = Duration(seconds: 60);
  static const _maxInlineWait = Duration(seconds: 3);

  final AniListTransport _transport;
  final CatalogCache cache;
  final DateTime Function() _now;
  final Future<void> Function(Duration) _sleep;
  final Duration ttl;
  final Duration scheduleTtl;
  final Duration gap;

  DateTime _nextAt = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime blockedUntil = DateTime.fromMillisecondsSinceEpoch(0);
  Future<void> _queue = Future.value();

  Future<CatalogPage> browse(CatalogQuery query, {int page = 1, int perPage = 20}) async =>
      AniListParser.page(await _post(AniListQueries.browse(query, page: page, perPage: perPage), ttl));

  Future<List<CatalogMedia>> recommendations(int id) async =>
      AniListParser.recommendations(await _post(AniListQueries.recommendations(id), ttl));

  /// A raw GraphQL body through the client's queue, rate limit and cache (the anime season walk).
  Future<String> postRaw(String body) => _post(body, ttl);

  Future<CatalogMedia?> media(int id) async => AniListParser.single(await _post(AniListQueries.media(id), ttl));

  Future<List<CatalogMedia>> search(String text, {bool adult = false}) async =>
      (await browse(CatalogQuery(sort: CatalogSort.searchMatch, search: text, adult: adult), perPage: 10)).items;

  /// Every episode airing between [from] and [to], in time order (at most [maxSchedulePages] pages).
  Future<List<AiringEntry>> schedule(DateTime from, DateTime to) async {
    final all = <AiringEntry>[];
    for (var page = 1; page <= maxSchedulePages; page++) {
      final body = await _post(
        AniListQueries.schedule(
          from: from.millisecondsSinceEpoch ~/ 1000 - 1,
          to: to.millisecondsSinceEpoch ~/ 1000,
          page: page,
        ),
        scheduleTtl,
      );
      final (entries, more) = AniListParser.schedule(body);
      all.addAll(entries);
      if (!more) break;
    }
    final seen = <int>{};
    return [for (final e in all) if (seen.add(e.id)) e];
  }

  /// The next airing episode of each of [ids] (Recents › Updates' "Upcoming"), fetched 50 at a time and cached for
  /// an hour as on iOS (`MediaUpcomingStore.cacheLifetime`).
  Future<Map<int, ({int episode, DateTime airingAt})>> nextAiring(List<int> ids) async {
    final sorted = {...ids}.toList()..sort();
    final result = <int, ({int episode, DateTime airingAt})>{};
    for (var start = 0; start < sorted.length; start += 50) {
      final chunk = sorted.sublist(start, start + 50 > sorted.length ? sorted.length : start + 50);
      final body = await _post(AniListQueries.nextAiring(chunk), const Duration(hours: 1));
      for (final e in AniListParser.nextAiring(body).entries) {
        result.putIfAbsent(e.key, () => e.value);
      }
    }
    return result;
  }

  static String cacheKey(String body) => sha256.convert(utf8.encode(body)).toString().substring(0, 32);

  Future<String> _post(String body, Duration ttl) async {
    final key = cacheKey(body);
    final cached = cache.get(key);
    if (cached != null && _now().difference(cached.fetchedAt) < ttl) return cached.body;
    if (_now().isBefore(blockedUntil)) {
      if (cached != null) return cached.body;
      throw AniListRateLimited(blockedUntil);
    }
    try {
      final fresh = await _fetch(body);
      cache.put(key, _now(), fresh);
      return fresh;
    } on AniListRateLimited {
      if (cached != null) return cached.body;
      rethrow;
    } on Object {
      if (cached != null) return cached.body;
      rethrow;
    }
  }

  /// One request at a time, [gap] apart.
  Future<String> _fetch(String body) {
    final completer = Completer<String>();
    _queue = _queue.then((_) async {
      try {
        completer.complete(await _fetchOne(body));
      } on Object catch (e, s) {
        completer.completeError(e, s);
      }
    });
    return completer.future;
  }

  Future<String> _fetchOne(String body) async {
    for (var attempt = 0; attempt < 2; attempt++) {
      final latest = _nextAt.isAfter(blockedUntil) ? _nextAt : blockedUntil;
      final wait = latest.difference(_now());
      if (wait > Duration.zero) await _sleep(wait);
      _nextAt = _now().add(gap);
      final response = await _transport(body);
      switch (response.status) {
        case 200:
          return response.body;
        case 429:
          final seconds = int.tryParse((response.retryAfter ?? '').trim());
          final delay = seconds == null ? _defaultRetryAfter : Duration(seconds: seconds);
          blockedUntil = _now().add(delay);
          // A short wait is worth sitting out once; a long one fails the row so it can show Retry.
          if (attempt > 0 || delay > _maxInlineWait) throw AniListRateLimited(blockedUntil);
        case 404:
          // AniList answers a search or recommendation lookup without a match with 404.
          return '{"data":{}}';
        default:
          throw AniListHttpError(response.status);
      }
    }
    throw AniListRateLimited(blockedUntil);
  }

  /// The real network: POST the JSON body to AniList.
  static AniListTransport dioTransport([Dio? dio]) {
    final client = dio ?? Dio();
    return (body) async {
      final response = await client.post<String>(
        AniListQueries.endpoint,
        data: body,
        options: Options(
          headers: {'Content-Type': 'application/json', 'Accept': 'application/json'},
          responseType: ResponseType.plain,
          validateStatus: (_) => true,
          sendTimeout: const Duration(seconds: 20),
          receiveTimeout: const Duration(seconds: 20),
        ),
      );
      return AniListResponse(
        status: response.statusCode ?? 0,
        retryAfter: response.headers.value('retry-after'),
        body: response.data ?? '',
      );
    };
  }
}
