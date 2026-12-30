/// Novel Updates and NovelList as trackers: the logins (the site's own page in a web view; only its session is kept in
/// the secure store on this device) and the apis on them. Ported from iOS `NovelSiteTrackers.swift` and the site cases
/// of `NovelTrackingManager`. The pages and requests themselves are in `novel_sites.dart`.
library;

import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../db/records.dart';
import '../tracker_client.dart';
import '../tracker_id.dart';
import '../tracker_models.dart';
import 'novel_sites.dart';

/// The cookies the login web view holds for a site (iOS reads `WKWebsiteDataStore.default().httpCookieStore`). Needs a
/// native reader: `document.cookie` cannot see HttpOnly cookies, which the sessions of both sites are.
abstract interface class NovelWebCookies {
  /// The `Cookie` header the web view holds for [url]'s site, or null when there is none.
  Future<String?> header(Uri url);

  /// Forgets the site's cookies in the web view, so the next login starts clean.
  Future<void> clear(String host);
}

class ChannelNovelWebCookies implements NovelWebCookies {
  const ChannelNovelWebCookies();

  static const _channel = MethodChannel('app.yorin/web_cookies');

  @override
  Future<String?> header(Uri url) async {
    try {
      final text = await _channel.invokeMethod<String>('header', {'url': url.toString(), 'host': url.host});
      return text == null || text.isEmpty ? null : text;
    } on Object {
      return null;
    }
  }

  @override
  Future<void> clear(String host) async {
    try {
      await _channel.invokeMethod<void>('clear', {'host': host});
    } on Object {
      // No web view cookie store (a desktop test run): nothing to clear.
    }
  }
}

/// The ports the two clients need; tests replace them.
class NovelSiteDeps {
  const NovelSiteDeps({this.cookies = const ChannelNovelWebCookies(), this.transport = liveNovelTransport, this.pause = const Duration(milliseconds: 600)});

  final NovelWebCookies cookies;
  final NovelWebTransport transport;
  final Duration pause;
}

final novelSiteDepsProvider = Provider<NovelSiteDeps>((ref) => const NovelSiteDeps());

/// One site's login and requests as a tracker.
abstract class NovelSiteClient extends TrackerClient implements NovelWebSession {
  NovelSiteClient(super.deps, this.sites);

  final NovelSiteDeps sites;

  String? _secret;

  @override
  Future<void> load() async {
    final value = await readValue('secret');
    _secret = value == null || value.isEmpty ? null : value;
    await loadExtra();
  }

  Future<void> loadExtra() async {}

  // MARK: NovelWebSession

  @override
  bool get isLoggedIn => _secret != null;

  @override
  String? secret() => _secret;

  /// Keeps the session (the store write finishes in the background).
  @override
  void save(String secret) {
    _secret = secret;
    writeValue('secret', secret);
  }

  @override
  String? get accountName => null;

  @override
  Future<void> logOut() async {
    _secret = null;
    await writeValue('secret', null);
    await sites.cookies.clear(host);
  }

  // MARK: Login page

  /// The site's login page in the web view.
  String get loginUrl;

  /// The site's host, for the cookies of its web view session.
  String get host;

  /// A page of the site, to read the web view's cookies for.
  Uri get siteUrl;

  /// The identity the login page and the requests share (Cloudflare ties its clearance to it), or null for the
  /// web view's own.
  String? get userAgent => null;

  /// Forgets the site's cookies in the web view before a login page opens, so an old session isn't taken again.
  Future<void> clearWebSession() => sites.cookies.clear(host);

  /// The Cookie header the web view holds for the site.
  Future<String?> cookieHeader() => sites.cookies.header(siteUrl);

  /// Keeps the session when the site's cookie is in the web view; true once it is.
  Future<bool> acceptSession();

  // MARK: Calls

  /// One call: a refused session logs out and marks the login expired, other site errors become messages
  /// (iOS `NovelTrackingManager.siteCall`).
  Future<T> siteCall<T>(Future<T> Function() call) async {
    try {
      return await call();
    } on NovelSiteError catch (error) {
      if (error.isNeedsLogin) expire();
      throw TrackerException.api(error.toString(), tracker: id);
    }
  }

  Future<List<NovelSiteHit>> siteSearch(String query);
  Future<NovelSiteEntry?> siteEntry(int remoteId);
  Future<void> siteSave(NovelSiteTrack track);

  void _requireLogin() {
    if (!isLoggedIn) throw TrackerException.notLoggedIn(id);
  }

  @override
  Future<List<TrackerMedia>> search(String query, {bool novel = false}) async {
    _requireLogin();
    final hits = await siteCall(() => siteSearch(query));
    return [
      for (final hit in hits)
        TrackerMedia(
          tracker: id,
          id: hit.remoteId,
          title: hit.title,
          cover: hit.cover,
          format: 'Novel',
          url: hit.url,
          altTitles: hit.altTitles,
        ),
    ];
  }

  @override
  Future<TrackRecord> bind(TrackerMedia media, int ownerId) async {
    _requireLogin();
    final existing = await siteCall(() => siteEntry(media.id));
    if (existing != null) {
      // A site's entry has no title or total of its own: the search result's stays.
      return TrackRecord(
        mangaId: ownerId,
        syncId: id.id,
        mediaId: media.id,
        title: media.title,
        lastChapterRead: existing.progress.toDouble(),
        status: existing.status,
        score: existing.score < 0 ? 0 : existing.score,
        trackingUrl: existing.remoteUrl.isEmpty ? media.url : existing.remoteUrl,
      );
    }
    // Not on the list yet: add it as Plan to read (the first chapter read makes it Reading), as iOS `NovelTrackRules.fresh`.
    final fresh = TrackRecord(
      mangaId: ownerId,
      syncId: id.id,
      mediaId: media.id,
      title: media.title,
      status: 5,
      trackingUrl: media.url,
    );
    return update(fresh);
  }

  @override
  Future<TrackRecord?> remoteEntry(TrackRecord track) async {
    _requireLogin();
    final entry = await siteCall(() => siteEntry(track.mediaId));
    if (entry == null) return null;
    return track.copyWith(
      lastChapterRead: entry.progress.toDouble(),
      status: entry.status,
      score: entry.score < 0 ? 0 : entry.score,
      trackingUrl: track.trackingUrl.isEmpty && entry.remoteUrl.isNotEmpty ? entry.remoteUrl : track.trackingUrl,
    );
  }

  @override
  Future<TrackRecord> update(TrackRecord track) async {
    _requireLogin();
    final input = NovelSiteTrack(
      remoteId: track.mediaId,
      status: track.status,
      lastChapterRead: track.lastChapterRead,
      score: track.score,
      remoteUrl: track.trackingUrl,
    );
    await siteCall(() => siteSave(input));
    return track;
  }

  /// The sites offer no removal call this app knows: only the local link is removed.
  @override
  Future<void> remove(TrackRecord track) async {}
}

/// Novel Updates: the reading list is the status, chapters read live in the entry's notes, no score.
class NovelUpdatesClient extends NovelSiteClient {
  NovelUpdatesClient(super.deps, super.sites);

  late final NovelUpdatesApi _api = NovelUpdatesApi(session: this, transport: sites.transport, gate: NovelRequestGate(pause: sites.pause));

  @override
  TrackerId get id => TrackerId.novelUpdates;

  @override
  String get loginUrl => NovelUpdatesPages.loginUrl;

  @override
  String get host => 'novelupdates.com';

  @override
  Uri get siteUrl => Uri.parse('${NovelUpdatesPages.base}/');

  @override
  String? get userAgent => NovelUpdatesPages.userAgent;

  /// No score on the site.
  @override
  List<String> get scoreChoices => const [];

  @override
  Future<bool> acceptSession() async {
    final header = await cookieHeader();
    if (header == null || !NovelUpdatesPages.isLoggedInCookie(header)) return false;
    save(header);
    return true;
  }

  @override
  Future<List<NovelSiteHit>> siteSearch(String query) => _api.search(query);

  @override
  Future<NovelSiteEntry?> siteEntry(int remoteId) => _api.entry(remoteId: remoteId);

  @override
  Future<void> siteSave(NovelSiteTrack track) => _api.save(track);
}

/// NovelList: its web app's own api with the JWT of the session cookie; scores are 0 to 10.
class NovelListClient extends NovelSiteClient implements NovelListIds {
  NovelListClient(super.deps, super.sites);

  late final NovelListApi _api = NovelListApi(
    session: this,
    transport: sites.transport,
    ids: this,
    cookies: cookieHeader,
    gate: NovelRequestGate(pause: sites.pause),
  );

  final Map<int, String> _uuids = {};

  @override
  TrackerId get id => TrackerId.novelList;

  @override
  String get loginUrl => NovelListPages.loginUrl;

  @override
  String get host => 'novellist.co';

  @override
  Uri get siteUrl => Uri.parse('${NovelListPages.site}/');

  @override
  Future<void> loadExtra() async {
    final stored = await readJson('ids');
    _uuids
      ..clear()
      ..addAll({
        for (final e in (stored ?? const {}).entries)
          if (int.tryParse(e.key) case final key? when e.value is String) key: e.value as String,
      });
  }

  // MARK: NovelListIds (the uuids behind NovelList's numeric remote ids; nothing secret)

  @override
  String? uuid(int remoteId) => _uuids[remoteId];

  @override
  void remember(String uuid, int remoteId) {
    if (_uuids[remoteId] == uuid) return;
    _uuids[remoteId] = uuid;
    writeValue('ids', jsonEncode({for (final e in _uuids.entries) '${e.key}': e.value}));
  }

  @override
  Future<bool> acceptSession() async {
    final token = NovelListAuth.tokenFromCookies(await cookieHeader());
    if (token == null) return false;
    save(token);
    return true;
  }

  @override
  Future<List<NovelSiteHit>> siteSearch(String query) => _api.search(query);

  @override
  Future<NovelSiteEntry?> siteEntry(int remoteId) => _api.entry(remoteId: remoteId);

  @override
  Future<void> siteSave(NovelSiteTrack track) => _api.save(track);
}
