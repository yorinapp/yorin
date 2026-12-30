/// The Friends League backend over plain HTTPS (iOS `FriendsClient.swift`, `FriendsTransport.swift`, `SocialClient.swift`,
/// `ReadReconcile.swift`, `SuggestionsClient.swift`, `FriendsCovers.swift`, `Cards/CardClient.swift`). Requests carry the
/// publishable key; signed-in ones also the access token, refreshed shortly before it expires and again on a 401.
/// Error texts are made with [currentL10n] when read.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import '../../l10n/l10n.dart';
import 'cards.dart';
import 'friends_json.dart';
import 'friends_models.dart';
import 'profile_data.dart';
import 'read_upload.dart';
import 'suggestions.dart';

/// One HTTP request, as the transport sends it.
class FriendsRequest {
  const FriendsRequest({
    required this.method,
    required this.url,
    this.headers = const {},
    this.body,
    this.timeout = const Duration(seconds: 30),
  });

  final String method;
  final Uri url;
  final Map<String, String> headers;
  final Uint8List? body;
  final Duration timeout;

  FriendsRequest withHeader(String name, String value) =>
      FriendsRequest(method: method, url: url, headers: {...headers, name: value}, body: body, timeout: timeout);
}

class FriendsResponse {
  const FriendsResponse(this.status, this.body);
  final int status;
  final Uint8List body;

  String get text => utf8.decode(body, allowMalformed: true);
}

/// Sends one request. The app uses dio (`plugins/dio_transport.dart`); tests use a fake.
abstract interface class FriendsTransport {
  Future<FriendsResponse> send(FriendsRequest request);
}

/// Why a League request failed.
sealed class FriendsError implements Exception {
  const FriendsError();

  /// Not on the League's allow-list; the same words as Android.
  static String get leaguePrivate => currentL10n().socialErrorLeaguePrivate;

  static bool isLeaguePrivate(int status, String message, String? code) =>
      code == 'league_private' ||
      ((status == 400 || status == 403) && message.toLowerCase().contains('row-level security')) ||
      (status == 403 && message.toLowerCase().contains('private'));

  String get message;

  @override
  String toString() => message;
}

class FriendsNotConfigured extends FriendsError {
  const FriendsNotConfigured();
  @override
  String get message => currentL10n().socialErrorNotConfigured;
}

class FriendsNotRegistered extends FriendsError {
  const FriendsNotRegistered();
  @override
  String get message => currentL10n().socialErrorNotRegistered;
}

/// The refresh token was refused: the player has to register again.
class FriendsSessionExpired extends FriendsError {
  const FriendsSessionExpired();
  @override
  String get message => currentL10n().socialErrorSessionExpired;
}

class FriendsInvalidResponse extends FriendsError {
  const FriendsInvalidResponse();
  @override
  String get message => currentL10n().socialErrorInvalidResponse;
}

class FriendsHttpError extends FriendsError {
  const FriendsHttpError(this.status, this.body, {this.code});
  final int status;
  final String body;

  /// The body's machine code when it has one (`daily_limit`, `league_private`, …).
  final String? code;

  @override
  String get message {
    if (status >= 500) return currentL10n().socialErrorServerTrouble(status);
    return body.isEmpty ? currentL10n().socialErrorServerRefused(status) : body;
  }
}

/// Where the session lives between launches.
abstract interface class FriendsSessionStorage {
  Future<FriendsSession?> load();
  Future<void> save(FriendsSession session);
  Future<void> clear();
}

class MemorySessionStorage implements FriendsSessionStorage {
  MemorySessionStorage([this._session]);
  FriendsSession? _session;

  @override
  Future<FriendsSession?> load() async => _session;

  @override
  Future<void> save(FriendsSession session) async => _session = session;

  @override
  Future<void> clear() async => _session = null;
}

/// Everything the Arena, suggestions and cards need from the backend.
abstract interface class FriendsService {
  /// The project URL, for public storage URLs.
  String get base;

  Future<String?> userId();
  Future<String> signUp();
  Future<void> signOut();
  Future<FriendsProfile?> profile(String id);
  Future<FriendsProfile> saveProfile(FriendsProfile profile);
  Future<String> uploadAvatar(Uint8List jpeg);
  Future<List<FriendsLeague>> leagues();
  Future<List<MemberRow>> members(String league);
  Future<List<Challenge>> challenges();
  Future<void> leave(String league);
  Future<List<ChallengeScore>> challengeBoard(int id);
  Future<void> uploadReads(List<ReadRow> rows);
  Future<List<BoardEntry>> board(String league, DateTime from, DateTime to);
  Future<List<DailyRow>> daily(String league, DateTime from, DateTime to);
  Future<List<HourRow>> hours(String league, DateTime from, DateTime to);
  Future<List<FeedRow>> feed(String league, int limit);

  // v6
  Future<List<FeedReaction>> reactions(List<String> clientIds);
  Future<void> react(ReadRef read, String emoji);
  Future<void> removeReaction(ReadRef read);
  Future<List<FeedComment>> comments(List<String> clientIds);
  Future<FeedComment?> comment(ReadRef read, String body);
  Future<void> deleteComment(String id);
  Future<List<FeedReaction>> newReactions(String since);
  Future<List<FeedComment>> newComments(String since);
  Future<List<RaceRow>> races();
  Future<List<Bet>> bets();
  Future<Bet?> placeBet(int challenge, int stake);

  // v5
  Future<List<ServerRead>> ownReads();
  Future<void> deleteReads(List<String> clientIds);
  Future<void> saveStats(LibraryStatsPayload stats);
  Future<List<ProfileStatsRow>> stats(List<String> users);
  Future<List<FeedRow>> playerFeed(String user, {DateTime? before, required int limit});

  // v3 suggestions
  Future<List<Suggestion>> suggestions();
  Future<List<Suggestion>> sendSuggestions(List<Json> rows);
  Future<void> answerSuggestion(String id, SuggestionStatus status);
  Future<void> markSuggestionsAdded(List<String> ids);
  Future<void> withdrawSuggestion(String id);

  // v4 covers
  Future<String> uploadCover(String key, Uint8List jpeg);

  // v7 cards
  Future<String> uploadCardArt(Uint8List jpeg);
  Future<CardPullResult> pullCard(CardSeriesContext context, {required String artPath, String? cardName, CardArtFill? artFill});
  Future<void> startCardFrame(String cardId);
  Future<YorinCard?> card(String id);
  Future<List<YorinCard>> cards({String? owner, required int limit});
  Future<List<YorinCard>> cardFeed(int limit);
  Future<void> setCardFavorite(String cardId, bool favorite);
  Future<void> deleteCard(YorinCard card);
  Future<Uint8List> cardImage(String bucket, String path);
  Future<int> pullsToday(String user, String day);
}

class FriendsClient implements FriendsService {
  FriendsClient({
    required this.config,
    required this.transport,
    required this.storage,
    DateTime Function()? now,
    math.Random? random,
  })  : _now = now ?? DateTime.now,
        _random = random ?? math.Random.secure();

  final FriendsConfig config;
  final FriendsTransport transport;
  final FriendsSessionStorage storage;
  final DateTime Function() _now;
  final math.Random _random;

  FriendsSession? _session;
  bool _loaded = false;
  Future<FriendsSession>? _refreshing;

  /// Refresh this long before the access token runs out.
  static const refreshMargin = Duration(seconds: 60);
  static const socialChunk = 100;
  static const alertLimit = 50;
  static const readsPage = 1000;
  static const deleteChunk = 100;
  static const suggestionConflict = 'from_user,to_user,source_id,manga_url';

  /// Judging (and the custom frame's start) can take a while.
  static const pullTimeout = Duration(seconds: 120);

  @override
  String get base => config.base;

  Future<FriendsSession?> _current() async {
    if (!_loaded) {
      _session = await storage.load();
      _loaded = true;
    }
    return _session;
  }

  // MARK: Session

  @override
  Future<String?> userId() async => (await _current())?.userId;

  @override
  Future<String> signUp() async {
    final response = await transport.send(_request('/auth/v1/signup', method: 'POST', body: _json(const <String, Object?>{})));
    final created = _parseSession(_check(response));
    _session = created;
    _loaded = true;
    await storage.save(created);
    return created.userId;
  }

  @override
  Future<void> signOut() async {
    _session = null;
    _loaded = true;
    await storage.clear();
  }

  /// The session, refreshed first if it is about to expire.
  Future<FriendsSession> validSession() async {
    final session = await _current();
    if (session == null) throw const FriendsNotRegistered();
    if (session.expiresAt.difference(_now()) > refreshMargin) return session;
    return refresh();
  }

  /// Exchanges the refresh token for a new session. Concurrent callers share one request.
  Future<FriendsSession> refresh() {
    final running = _refreshing;
    if (running != null) return running;
    final future = _performRefresh();
    _refreshing = future;
    return future.whenComplete(() => _refreshing = null);
  }

  Future<FriendsSession> _performRefresh() async {
    final token = (await _current())?.refreshToken;
    if (token == null) throw const FriendsNotRegistered();
    final response = await transport.send(_request(
      '/auth/v1/token',
      query: {'grant_type': 'refresh_token'},
      method: 'POST',
      body: _json({'refresh_token': token}),
    ));
    if (response.status == 400 || response.status == 401 || response.status == 403) throw const FriendsSessionExpired();
    final renewed = _parseSession(_check(response));
    _session = renewed;
    await storage.save(renewed);
    return renewed;
  }

  FriendsSession _parseSession(FriendsResponse response) {
    final json = J.object(FriendsJson.decode(response.text));
    final access = J.string(json?['access_token']);
    final refresh = J.string(json?['refresh_token']);
    final user = J.string(J.object(json?['user'])?['id']);
    if (access == null || refresh == null || user == null) throw const FriendsInvalidResponse();
    final expiresIn = J.number(json?['expires_in']) ?? 3600;
    return FriendsSession(
      accessToken: access,
      refreshToken: refresh,
      expiresAt: _now().toUtc().add(Duration(milliseconds: (expiresIn * 1000).round())),
      userId: user,
    );
  }

  // MARK: Profile

  @override
  Future<FriendsProfile?> profile(String id) async =>
      _rows(await authorized('/rest/v1/profiles', query: {'id': 'eq.$id', 'select': '*'}), FriendsProfile.fromJson).firstOrNull;

  @override
  Future<FriendsProfile> saveProfile(FriendsProfile profile) async {
    final data = await authorized(
      '/rest/v1/profiles',
      method: 'POST',
      body: _json({
        'id': profile.id,
        'display_name': profile.displayName,
        'avatar_url': profile.avatarUrl,
        'app': profile.app,
        'title': profile.title,
        'updated_at': FriendsJson.formatDate(_now()),
      }),
      headers: {'Prefer': 'resolution=merge-duplicates,return=representation'},
    );
    return _rows(data, FriendsProfile.fromJson).firstOrNull ?? profile;
  }

  @override
  Future<String> uploadAvatar(Uint8List jpeg) async {
    final id = (await validSession()).userId;
    final path = 'avatars/$id/avatar-${_now().millisecondsSinceEpoch ~/ 1000}.jpg';
    await authorized('/storage/v1/object/$path', method: 'POST', body: jpeg, headers: {'Content-Type': 'image/jpeg', 'x-upsert': 'true'});
    return '$base/storage/v1/object/public/$path';
  }

  // MARK: Leagues

  @override
  Future<List<FriendsLeague>> leagues() async =>
      _rows(await authorized('/rest/v1/leagues', query: {'select': '*', 'order': 'created_at.asc'}), FriendsLeague.fromJson);

  @override
  Future<List<MemberRow>> members(String league) async => _rows(
        await authorized('/rest/v1/league_members', query: {'league_id': 'eq.$league', 'select': 'user_id,joined_at'}),
        MemberRow.fromJson,
      );

  @override
  Future<void> leave(String league) async {
    final user = (await validSession()).userId;
    await authorized('/rest/v1/league_members', query: {'league_id': 'eq.$league', 'user_id': 'eq.$user'}, method: 'DELETE');
  }

  @override
  Future<List<Challenge>> challenges() async =>
      _rows(await authorized('/rest/v1/challenges', query: {'select': '*', 'order': 'starts_at'}), Challenge.fromJson);

  @override
  Future<List<ChallengeScore>> challengeBoard(int id) async =>
      _rows(await _rpc('challenge_board', {'p_challenge': id}), ChallengeScore.fromJson);

  // MARK: Reads and boards

  @override
  Future<void> uploadReads(List<ReadRow> rows) async {
    if (rows.isEmpty) return;
    final user = (await validSession()).userId;
    await authorized(
      '/rest/v1/reads',
      method: 'POST',
      body: _json([for (final r in rows) {...r.toJson(), 'user_id': user}]),
      headers: {'Prefer': 'resolution=merge-duplicates,return=minimal'},
    );
  }

  Map<String, Object?> _range(String league, DateTime from, DateTime to) =>
      {'p_league': league, 'p_from': FriendsJson.formatDate(from), 'p_to': FriendsJson.formatDate(to)};

  @override
  Future<List<BoardEntry>> board(String league, DateTime from, DateTime to) async =>
      _rows(await _rpc('league_board', _range(league, from, to)), BoardEntry.fromJson);

  @override
  Future<List<DailyRow>> daily(String league, DateTime from, DateTime to) async =>
      _rows(await _rpc('league_daily', _range(league, from, to)), DailyRow.fromJson);

  @override
  Future<List<HourRow>> hours(String league, DateTime from, DateTime to) async =>
      _rows(await _rpc('league_hours', _range(league, from, to)), HourRow.fromJson);

  @override
  Future<List<FeedRow>> feed(String league, int limit) async =>
      _rows(await _rpc('league_feed', {'p_league': league, 'p_limit': limit}), FeedRow.fromJson);

  Future<FriendsResponse> _rpc(String name, Map<String, Object?> arguments) =>
      authorized('/rest/v1/rpc/$name', method: 'POST', body: _json(arguments));

  // MARK: v6 social

  List<List<String>> _chunks(List<String> ids, int size) {
    final sorted = ids.toSet().toList()..sort();
    return ReadUploadBuilder.batches(sorted, size);
  }

  @override
  Future<List<FeedReaction>> reactions(List<String> clientIds) async {
    final all = <FeedReaction>[];
    for (final chunk in _chunks(clientIds, socialChunk)) {
      all.addAll(_rows(
        await authorized('/rest/v1/feed_reactions', query: {
          'select': 'owner_id,client_id,reactor_id,emoji,created_at',
          'client_id': 'in.(${chunk.join(',')})',
        }),
        FeedReaction.fromJson,
      ));
    }
    return all;
  }

  @override
  Future<void> react(ReadRef read, String emoji) async {
    final me = (await validSession()).userId;
    await authorized(
      '/rest/v1/feed_reactions',
      query: {'on_conflict': 'owner_id,client_id,reactor_id'},
      method: 'POST',
      body: _json({'owner_id': read.owner, 'client_id': read.clientId, 'reactor_id': me, 'emoji': emoji}),
      headers: {'Prefer': 'resolution=merge-duplicates,return=minimal'},
    );
  }

  @override
  Future<void> removeReaction(ReadRef read) async {
    final me = (await validSession()).userId;
    await authorized('/rest/v1/feed_reactions',
        query: {'owner_id': 'eq.${read.owner}', 'client_id': 'eq.${read.clientId}', 'reactor_id': 'eq.$me'}, method: 'DELETE');
  }

  @override
  Future<List<FeedComment>> comments(List<String> clientIds) async {
    final all = <FeedComment>[];
    for (final chunk in _chunks(clientIds, socialChunk)) {
      all.addAll(_rows(
        await authorized('/rest/v1/feed_comments', query: {
          'select': 'id,owner_id,client_id,author_id,body,created_at',
          'client_id': 'in.(${chunk.join(',')})',
          'order': 'created_at',
        }),
        FeedComment.fromJson,
      ));
    }
    return all;
  }

  @override
  Future<FeedComment?> comment(ReadRef read, String body) async {
    final text = FeedComment.validBody(body);
    if (text == null) return null;
    final me = (await validSession()).userId;
    final data = await authorized(
      '/rest/v1/feed_comments',
      method: 'POST',
      body: _json({'owner_id': read.owner, 'client_id': read.clientId, 'author_id': me, 'body': text}),
      headers: {'Prefer': 'return=representation'},
    );
    return _rows(data, FeedComment.fromJson).firstOrNull;
  }

  @override
  Future<void> deleteComment(String id) async {
    final me = (await validSession()).userId;
    await authorized('/rest/v1/feed_comments', query: {'id': 'eq.$id', 'author_id': 'eq.$me'}, method: 'DELETE');
  }

  @override
  Future<List<FeedReaction>> newReactions(String since) async {
    final me = (await validSession()).userId;
    return _rows(
      await authorized('/rest/v1/feed_reactions', query: {
        'select': 'owner_id,client_id,reactor_id,emoji,created_at,reads(series_title,chapter_number,chapter_name)',
        'owner_id': 'eq.$me',
        'reactor_id': 'neq.$me',
        'created_at': AlertStamp.filter(since),
        'order': 'created_at',
        'limit': '$alertLimit',
      }),
      FeedReaction.fromJson,
    );
  }

  @override
  Future<List<FeedComment>> newComments(String since) async {
    final me = (await validSession()).userId;
    return _rows(
      await authorized('/rest/v1/feed_comments', query: {
        'select': 'id,owner_id,client_id,author_id,body,created_at,reads(series_title,chapter_number,chapter_name)',
        'owner_id': 'eq.$me',
        'author_id': 'neq.$me',
        'created_at': AlertStamp.filter(since),
        'order': 'created_at',
        'limit': '$alertLimit',
      }),
      FeedComment.fromJson,
    );
  }

  @override
  Future<List<RaceRow>> races() async =>
      _rows(await authorized('/rest/v1/rpc/arena_races', method: 'POST', body: _json(const <String, Object?>{})), RaceRow.fromJson);

  @override
  Future<List<Bet>> bets() async => _rows(
        await authorized('/rest/v1/bets', query: {'select': 'user_id,challenge_id,stake,created_at', 'order': 'created_at'}),
        Bet.fromJson,
      );

  @override
  Future<Bet?> placeBet(int challenge, int stake) async {
    final me = (await validSession()).userId;
    final data = await authorized('/rest/v1/bets',
        method: 'POST',
        body: _json({'user_id': me, 'challenge_id': challenge, 'stake': stake}),
        headers: {'Prefer': 'return=representation'});
    return _rows(data, Bet.fromJson).firstOrNull;
  }

  // MARK: v5 extras

  @override
  Future<List<ServerRead>> ownReads() async {
    final me = (await validSession()).userId;
    final all = <ServerRead>[];
    while (true) {
      final page = _rows(
        await authorized('/rest/v1/reads', query: {
          'select': 'client_id,read_at',
          'user_id': 'eq.$me',
          'order': 'client_id',
          'limit': '$readsPage',
          'offset': '${all.length}',
        }),
        ServerRead.fromJson,
      );
      all.addAll(page);
      if (page.length < readsPage) return all;
    }
  }

  @override
  Future<void> deleteReads(List<String> clientIds) async {
    if (clientIds.isEmpty) return;
    final me = (await validSession()).userId;
    for (final chunk in ReadUploadBuilder.batches(clientIds, deleteChunk)) {
      await authorized('/rest/v1/reads', query: {'user_id': 'eq.$me', 'client_id': 'in.(${chunk.join(',')})'}, method: 'DELETE');
    }
  }

  @override
  Future<void> saveStats(LibraryStatsPayload stats) async {
    final me = (await validSession()).userId;
    await authorized('/rest/v1/profile_stats',
        method: 'POST',
        body: _json({'user_id': me, 'stats': stats.toJson(), 'updated_at': FriendsJson.formatDate(_now())}),
        headers: {'Prefer': 'resolution=merge-duplicates,return=minimal'});
  }

  @override
  Future<List<ProfileStatsRow>> stats(List<String> users) async {
    if (users.isEmpty) return const [];
    return _rows(
      await authorized('/rest/v1/profile_stats', query: {'select': 'user_id,stats,updated_at', 'user_id': 'in.(${users.join(',')})'}),
      ProfileStatsRow.fromJson,
    );
  }

  @override
  Future<List<FeedRow>> playerFeed(String user, {DateTime? before, required int limit}) async => _rows(
        await _rpc('player_feed', {'p_user': user, 'p_before': before == null ? null : FriendsJson.formatDate(before), 'p_limit': limit}),
        FeedRow.fromJson,
      );

  // MARK: Suggestions

  @override
  Future<List<Suggestion>> suggestions() async => _rows(
        await authorized('/rest/v1/suggestions', query: {'select': '*', 'order': 'created_at.desc', 'limit': '500'}),
        Suggestion.fromJson,
      );

  @override
  Future<List<Suggestion>> sendSuggestions(List<Json> rows) async {
    if (rows.isEmpty) return const [];
    final data = await authorized('/rest/v1/suggestions',
        query: {'on_conflict': suggestionConflict},
        method: 'POST',
        body: _json(rows),
        headers: {'Prefer': 'resolution=merge-duplicates,return=representation'});
    return _rows(data, Suggestion.fromJson);
  }

  @override
  Future<void> answerSuggestion(String id, SuggestionStatus status) async {
    final me = (await validSession()).userId;
    await authorized('/rest/v1/suggestions',
        query: {'id': 'eq.$id', 'to_user': 'eq.$me'},
        method: 'PATCH',
        body: _json({'status': status.name}),
        headers: {'Prefer': 'return=representation'});
  }

  @override
  Future<void> markSuggestionsAdded(List<String> ids) async {
    if (ids.isEmpty) return;
    final me = (await validSession()).userId;
    await authorized('/rest/v1/suggestions',
        query: {'id': 'in.(${ids.join(',')})', 'to_user': 'eq.$me', 'status': 'eq.pending'},
        method: 'PATCH',
        body: _json({'status': SuggestionStatus.added.name}));
  }

  @override
  Future<void> withdrawSuggestion(String id) async {
    final me = (await validSession()).userId;
    await authorized('/rest/v1/suggestions', query: {'id': 'eq.$id', 'from_user': 'eq.$me', 'status': 'eq.pending'}, method: 'DELETE');
  }

  // MARK: Covers

  @override
  Future<String> uploadCover(String key, Uint8List jpeg) async {
    if (!FriendsCoverPath.isValidKey(key)) throw const FriendsInvalidResponse();
    await authorized('/storage/v1/object/${FriendsCoverPath.objectPath(key)}',
        method: 'POST', body: jpeg, headers: {'Content-Type': 'image/jpeg', 'x-upsert': 'true'});
    return FriendsCoverPath.publicUrl(base, key, version: FriendsCoverPath.version(jpeg));
  }

  // MARK: Cards

  String _uuid() {
    final bytes = List<int>.generate(16, (_) => _random.nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
  }

  @override
  Future<String> uploadCardArt(Uint8List jpeg) async {
    final user = (await validSession()).userId.toLowerCase();
    final path = '$user/${_uuid()}.jpg';
    await authorized('/storage/v1/object/${CardBucket.art}/$path', method: 'POST', body: jpeg, headers: {'Content-Type': 'image/jpeg'});
    return path;
  }

  @override
  Future<CardPullResult> pullCard(CardSeriesContext context, {required String artPath, String? cardName, CardArtFill? artFill}) async {
    FriendsResponse data;
    try {
      data = await authorized('/functions/v1/pull-card',
          method: 'POST', body: _json(context.pullBody(artPath: artPath, cardName: cardName, artFill: artFill)), timeout: pullTimeout);
    } on FriendsHttpError catch (error) {
      throw pullError(error.status, error.body, error.code);
    }
    final json = J.object(FriendsJson.decode(data.text));
    if (json == null) throw const FriendsInvalidResponse();
    final pulls = J.integer(json['pulls_today']) ?? 0;
    final card = J.object(json['card']) == null ? null : YorinCard.fromJson(J.object(json['card'])!);
    if (J.boolean(json['valid']) != true || card == null) {
      return CardInvalid(J.string(json['reason']) ?? currentL10n().socialCardNotAPanel, pullsToday: pulls);
    }
    return CardPulled(card, pullsToday: pulls, startFrame: J.string(json['frame_job']) == 'client');
  }

  /// 429 `daily_limit` (or no code) → the daily limit; 502–504 → the judge is down; anything else as the server put it.
  static CardPullError pullError(int status, String message, [String? code]) {
    if (status == 429 && (code == null || code == 'daily_limit')) {
      return CardPullError.dailyLimit(currentL10n(), CardRules.dailyLimit, CardRules.dailyLimit);
    }
    if (status == 429) {
      return CardPullError(message.isEmpty ? currentL10n().socialCardJudgeResting : message);
    }
    if (status >= 502 && status <= 504) {
      return CardPullError(message.isEmpty ? currentL10n().socialCardJudgeBusy : message);
    }
    return CardPullError(FriendsHttpError(status, message, code: code).message);
  }

  @override
  Future<void> startCardFrame(String cardId) async {
    await authorized('/functions/v1/frame-card', method: 'POST', body: _json({'card_id': cardId}), timeout: pullTimeout);
  }

  @override
  Future<YorinCard?> card(String id) async =>
      _rows(await authorized('/rest/v1/cards', query: {'id': 'eq.$id', 'select': '*'}), YorinCard.fromJson).firstOrNull;

  @override
  Future<List<YorinCard>> cards({String? owner, required int limit}) async => _rows(
        await authorized('/rest/v1/cards', query: {
          'select': '*',
          'owner': ?(owner == null ? null : 'eq.$owner'),
          'order': 'created_at.desc',
          'limit': '$limit',
        }),
        YorinCard.fromJson,
      );

  @override
  Future<List<YorinCard>> cardFeed(int limit) async => _rows(await _rpc('card_feed', {'p_limit': limit}), YorinCard.fromJson);

  @override
  Future<void> setCardFavorite(String cardId, bool favorite) async {
    await authorized('/rest/v1/cards',
        query: {'id': 'eq.$cardId'}, method: 'PATCH', body: _json({'favorite': favorite}), headers: {'Prefer': 'return=minimal'});
  }

  @override
  Future<void> deleteCard(YorinCard card) async {
    final me = (await validSession()).userId;
    await authorized('/rest/v1/cards', query: {'id': 'eq.${card.id}', 'owner': 'eq.$me'}, method: 'DELETE');
    // The art goes too; a failure here only leaves an orphaned file.
    try {
      await authorized('/storage/v1/object/${CardBucket.art}/${card.artPath}', method: 'DELETE');
    } on Object {
      // Ignored.
    }
  }

  @override
  Future<Uint8List> cardImage(String bucket, String path) async =>
      (await authorized('/storage/v1/object/authenticated/$bucket/$path')).body;

  @override
  Future<int> pullsToday(String user, String day) async {
    final rows = J.array(FriendsJson.decode(
            (await authorized('/rest/v1/card_pulls', query: {'select': 'count', 'user_id': 'eq.$user', 'day': 'eq.$day'})).text)) ??
        const [];
    return J.integer(J.object(rows.firstOrNull)?['count']) ?? 0;
  }

  // MARK: Requests

  /// Sends a signed-in request, refreshing the session and retrying once on 401.
  Future<FriendsResponse> authorized(
    String path, {
    Map<String, String> query = const {},
    String method = 'GET',
    Uint8List? body,
    Map<String, String> headers = const {},
    Duration timeout = const Duration(seconds: 30),
  }) async {
    var current = await validSession();
    final request = _request(path, query: query, method: method, body: body, headers: headers, timeout: timeout);
    var response = await transport.send(request.withHeader('Authorization', 'Bearer ${current.accessToken}'));
    if (response.status == 401) {
      current = await refresh();
      response = await transport.send(request.withHeader('Authorization', 'Bearer ${current.accessToken}'));
    }
    return _check(response);
  }

  FriendsRequest _request(
    String path, {
    Map<String, String> query = const {},
    required String method,
    Uint8List? body,
    Map<String, String> headers = const {},
    Duration timeout = const Duration(seconds: 30),
  }) {
    var url = '$base$path';
    if (query.isNotEmpty) {
      // A literal "+" reads as a space in a query string (a "+00:00" offset): always %2B.
      url += '?${query.entries.map((e) => '${Uri.encodeQueryComponent(e.key)}=${encodeValue(e.value)}').join('&')}';
    }
    return FriendsRequest(
      method: method,
      url: Uri.parse(url),
      headers: {
        'apikey': config.key,
        if (body != null) 'Content-Type': 'application/json',
        ...headers,
      },
      body: body,
      timeout: timeout,
    );
  }

  /// A query value percent-encoded like `URLComponents` (keeps PostgREST's `.,()` readable), with `+` as `%2B`.
  static String encodeValue(String value) =>
      Uri.encodeQueryComponent(value).replaceAll('%2C', ',').replaceAll('%28', '(').replaceAll('%29', ')').replaceAll('+', '%20');

  static Uint8List _json(Object? value) => Uint8List.fromList(utf8.encode(jsonEncode(value)));

  FriendsResponse _check(FriendsResponse response) {
    if (response.status >= 200 && response.status < 300) return response;
    final text = response.text;
    final message = messageIn(text);
    final code = errorCode(text);
    throw FriendsHttpError(
      response.status,
      FriendsError.isLeaguePrivate(response.status, message, code) ? FriendsError.leaguePrivate : message,
      code: code,
    );
  }

  /// The machine code of an error body: `error` (Edge Functions) or `details` (PostgREST hooks).
  static String? errorCode(String text) {
    final json = J.object(FriendsJson.decode(text));
    if (json == null) return null;
    final error = J.string(json['error']);
    if (error != null) return error;
    return J.string(json['details']) == 'league_private' ? 'league_private' : null;
  }

  /// The `message`, `msg`, `error_description` or `error` of an error body.
  static String messageIn(String text) {
    final json = J.object(FriendsJson.decode(text));
    if (json == null) return text.length > 200 ? text.substring(0, 200) : text;
    for (final key in ['message', 'msg', 'error_description', 'error']) {
      final value = J.string(json[key]);
      if (value != null) return value;
    }
    return '';
  }

  List<T> _rows<T>(FriendsResponse response, T? Function(Json) decode) {
    final decoded = FriendsJson.decode(response.text);
    if (decoded is! List) throw const FriendsInvalidResponse();
    return J.rows(decoded, decode);
  }
}

/// The "new on my reads" cursor: the server's own `created_at` text in UTC with all six fractional digits and a `Z`.
abstract final class AlertStamp {
  static final _pattern = RegExp(
    r'^(\d{4})-(\d{2})-(\d{2})[T ](\d{2}):(\d{2}):(\d{2})(?:\.(\d+))?\s*(Z|z|[+\- ]\d{2}(?::?\d{2})?)?$',
  );

  /// The normalised stamp for a Postgres/ISO timestamp, null when it isn't one. No zone reads as UTC.
  static String? normalize(String raw) {
    final match = _pattern.firstMatch(raw.trim());
    if (match == null) return null;
    int g(int i) => int.parse(match.group(i)!);
    var wall = DateTime.utc(g(1), g(2), g(3), g(4), g(5), g(6));
    final zone = match.group(8);
    if (zone != null && zone.toUpperCase() != 'Z') {
      final sign = zone.startsWith('-') ? -1 : 1;
      final digits = zone.substring(1).replaceAll(RegExp(r'\D'), '');
      final hours = int.tryParse(digits.length >= 2 ? digits.substring(0, 2) : digits) ?? 0;
      final minutes = digits.length >= 4 ? int.parse(digits.substring(2, 4)) : 0;
      wall = wall.subtract(Duration(seconds: sign * (hours * 3600 + minutes * 60)));
    }
    final fraction = ('${match.group(7) ?? ''}000000').substring(0, 6);
    return '${_whole(wall)}.${fraction}Z';
  }

  /// A stamp for a local clock time (the first check's "now").
  static String make(DateTime date) {
    final utc = date.toUtc();
    final micros = utc.microsecondsSinceEpoch % 1000000;
    final whole = DateTime.fromMicrosecondsSinceEpoch(utc.microsecondsSinceEpoch - micros, isUtc: true);
    return '${_whole(whole)}.${micros.toString().padLeft(6, '0')}Z';
  }

  /// The newest of the cursor and the received stamps; never moves back.
  static String newest(String current, Iterable<String?> received) {
    var best = current;
    for (final raw in received) {
      final stamp = raw == null ? null : normalize(raw);
      if (stamp != null && stamp.compareTo(best) > 0) best = stamp;
    }
    return best;
  }

  /// The query value, `gt.<stamp>`.
  static String filter(String stamp) => 'gt.${normalize(stamp) ?? stamp}';

  static String _whole(DateTime d) {
    String two(int v) => v.toString().padLeft(2, '0');
    return '${d.year.toString().padLeft(4, '0')}-${two(d.month)}-${two(d.day)}T${two(d.hour)}:${two(d.minute)}:${two(d.second)}';
  }
}

/// Keeps timers and futures that only need firing once (a tiny helper for stores).
extension FutureIgnore on Future<void> {
  void ignoreErrors() => unawaited(catchError((Object _) {}));
}
