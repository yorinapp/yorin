import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/social/core/cards.dart';
import 'package:yorin/social/core/friends_client.dart';
import 'package:yorin/social/core/friends_json.dart';
import 'package:yorin/social/core/friends_models.dart';

class FakeTransport implements FriendsTransport {
  final requests = <FriendsRequest>[];
  final responses = <FriendsResponse Function(FriendsRequest)>[];

  void reply(int status, Object? body) => responses.add((_) => FriendsResponse(status, Uint8List.fromList(utf8.encode(jsonEncode(body)))));

  @override
  Future<FriendsResponse> send(FriendsRequest request) async {
    requests.add(request);
    return responses.removeAt(0)(request);
  }
}

Map<String, Object?> sessionJson(String token) => {
      'access_token': token,
      'refresh_token': 'refresh-$token',
      'expires_in': 3600,
      'user': {'id': 'user-1'},
    };

void main() {
  final config = FriendsConfig.parse('example.supabase.co/', 'publishable')!;
  final now = DateTime.utc(2026, 12, 15, 12);

  FriendsClient client(FakeTransport transport, [FriendsSession? session]) =>
      FriendsClient(config: config, transport: transport, storage: MemorySessionStorage(session), now: () => now);

  test('config adds https and drops trailing slashes', () {
    expect(config.base, 'https://example.supabase.co');
    expect(FriendsConfig.parse('', 'key'), isNull);
    expect(FriendsConfig.parse(r'$(FRIENDS_URL)', 'key'), isNull);
  });

  test('sign up stores the anonymous session', () async {
    final transport = FakeTransport()..reply(200, sessionJson('a'));
    final c = client(transport);
    expect(await c.signUp(), 'user-1');
    expect(await c.userId(), 'user-1');
    expect(transport.requests.single.url.path, '/auth/v1/signup');
    expect(transport.requests.single.headers['apikey'], 'publishable');
  });

  test('a 401 refreshes the session and retries once', () async {
    final transport = FakeTransport()
      ..reply(401, {'message': 'JWT expired'})
      ..reply(200, sessionJson('b'))
      ..reply(200, [
        {'id': 'league', 'name': 'Arena', 'invite_code': 'x', 'timezone': 'Europe/Belgrade', 'created_at': '2026-11-01T00:00:00Z'},
      ]);
    final c = client(transport,
        FriendsSession(accessToken: 'a', refreshToken: 'r', expiresAt: now.add(const Duration(hours: 1)), userId: 'user-1'));
    final leagues = await c.leagues();
    expect(leagues.single.timezone, 'Europe/Belgrade');
    expect(transport.requests[0].headers['Authorization'], 'Bearer a');
    expect(transport.requests[1].url.path, '/auth/v1/token');
    expect(transport.requests[2].headers['Authorization'], 'Bearer b');
  });

  test('a plus in a query value is sent as %2B', () {
    expect(FriendsClient.encodeValue('gt.2026-12-15T12:00:00+00:00'), 'gt.2026-12-15T12%3A00%3A00%2B00%3A00');
    expect(FriendsClient.encodeValue('in.(a,b)'), 'in.(a,b)');
  });

  test('row-level security errors read as the private League message', () async {
    final transport = FakeTransport()..reply(403, {'message': 'new row violates row-level security policy'});
    final c = client(transport,
        FriendsSession(accessToken: 'a', refreshToken: 'r', expiresAt: now.add(const Duration(hours: 1)), userId: 'user-1'));
    await expectLater(c.leagues(), throwsA(isA<FriendsHttpError>().having((e) => e.message, 'message', FriendsError.leaguePrivate)));
  });

  test('card pull errors', () {
    expect(FriendsClient.pullError(429, '', 'daily_limit').message, 'Come back tomorrow (10/10 today)');
    expect(FriendsClient.pullError(503, '').message, contains('busy'));
  });

  test('alert stamps keep six fractional digits in UTC', () {
    expect(AlertStamp.normalize('2026-12-15 13:00:00.12+01'), '2026-12-15T12:00:00.120000Z');
    expect(AlertStamp.newest('2026-12-15T12:00:00.000000Z', ['2026-12-15T11:00:00Z', '2026-12-15T12:00:01Z']),
        '2026-12-15T12:00:01.000000Z');
    expect(AlertStamp.filter('2026-12-15T12:00:00Z'), 'gt.2026-12-15T12:00:00.000000Z');
  });

  test('dates round-trip in UTC milliseconds', () {
    final date = DateTime.utc(2026, 12, 15, 12, 30, 1, 250);
    expect(FriendsJson.formatDate(date), '2026-12-15T12:30:01.250Z');
    expect(FriendsJson.parseDate('2026-12-15T13:30:01.250+01:00'), date);
  });

  test('CardRules trims names', () {
    expect(CardRules.normalizedName('   '), isNull);
    expect(CardRules.normalizedName(' Guts '), 'Guts');
  });
}
