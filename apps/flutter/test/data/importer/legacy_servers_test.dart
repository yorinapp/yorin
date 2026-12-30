import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:yorin/data/importer/android_importer.dart';
import 'package:yorin/data/importer/legacy_secrets.dart';
import 'package:yorin/data/importer/legacy_servers.dart';
import 'package:yorin/data/importer/legacy_tracker_accounts.dart';
import 'package:yorin/data/importer/migration_issue.dart';
import 'package:yorin/data/tracking/tracker_credentials.dart';
import 'package:yorin/data/tracking/tracker_id.dart';
import 'package:yorin/features/novels/books/book_servers.dart';
import 'package:yorin/features/servers/jellyfin_models.dart' show JellyfinServerKind;
import 'package:yorin/features/servers/server_records.dart';
import 'package:yorin/features/servers/server_store.dart';

/// "Decrypts" `enc:<plain>`; anything else is a value whose Keystore key is gone.
class _PrefixDecryptor implements LegacySecretDecryptor {
  @override
  Future<String?> decrypt({required String alias, required String base64}) async =>
      alias == LegacySecretsImporter.keystoreAlias && base64.startsWith('enc:') ? base64.substring(4) : null;
}

String _xml(String text) => text
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;');

/// `<string name="...">` as Android's `SharedPreferences` writes it (values XML-escaped).
String _s(String name, String value) => '<string name="${_xml(name)}">${_xml(value)}</string>';

void _prefs(String dir, String name, String body) {
  File(p.join(dir, '$name.xml'))
    ..parent.createSync(recursive: true)
    ..writeAsStringSync("<?xml version='1.0' encoding='utf-8' standalone='yes' ?>\n<map>\n$body\n</map>\n");
}

// Kotlin `Json.encodeToString(list)` of the stores' `@Serializable` records (defaults not encoded).
const _jellyfin =
    '[{"sourceId":8123456789012345678,"kind":"emby","serverId":"srv-1","name":"Home Emby","url":"http://192.168.1.5:8096",'
    '"userId":"u-1","userName":"mako","addedAt":1700000000000}]';
const _shares =
    '[{"sourceId":42,"kind":"smb","name":"NAS","url":"smb://nas/anime","userName":"mako","addedAt":1700000000001},'
    '{"sourceId":43,"kind":"webdav","name":"Cloud","url":"https://dav.example/files","userName":"","addedAt":1700000000002}]';
const _suwayomi =
    '[{"serverId":77,"name":"Suwayomi","url":"http://10.0.0.2:4567","userName":"admin","addedAt":1700000000003,'
    '"sources":[{"id":"1234","name":"MangaDex","lang":"en","displayName":"MangaDex (EN)","iconUrl":"/api/v1/extension/icon/x","isNsfw":false,"supportsLatest":true}]},'
    '{"serverId":78,"name":"Yorin engine","url":"http://10.0.0.3:4610/s","userName":"","addedAt":1700000000004,"yorinServerId":99}]';
const _yorin =
    '[{"serverId":99,"remoteId":"uuid-1","name":"Basement","baseUrl":"http://10.0.0.3:4610","addedAt":1700000000005,'
    '"engines":["cloudstream","suwayomi"],"addons":["a","b"],"mihonRepos":["https://r"]}]';
const _opds =
    '[{"name":"Calibre","url":"https://books.example:8083/opds","user":"mako","addedAt":1700000000006},'
    '{"name":"Kavita","url":"https://kavita.example/api/opds/KEY123","user":"","addedAt":1700000000007},'
    '{"name":"Komga","url":"https://komga.example/opds/v1.2/catalog","user":"k","addedAt":1700000000008},'
    '{"name":"Standard Ebooks","url":"https://standardebooks.org/feeds/opds","user":"me@x.org","addedAt":1700000000009},'
    '{"name":"Odd","url":"https://odd.example/library/feed.xml","user":"","addedAt":1700000000010}]';

void main() {
  late Directory root;
  late AndroidImportPaths paths;
  late MemoryServerPrefs prefs;
  late MemoryServerSecretStore secrets;

  setUp(() {
    root = Directory.systemTemp.createTempSync('legacy_servers');
    paths = AndroidImportPaths.fromSupportDirectory(p.join(root.path, 'app.yorin', 'files'));
    Directory(paths.supportDir).createSync(recursive: true);
    prefs = MemoryServerPrefs();
    secrets = MemoryServerSecretStore();
  });

  tearDown(() => root.deleteSync(recursive: true));

  LegacyServersImport importer() => LegacyServersImport(decryptor: _PrefixDecryptor(), prefs: prefs, secrets: secrets);

  void writeNative() {
    _prefs(
      paths.sharedPrefsDir,
      'app.yorin_preferences',
      [
        _s('__APP_STATE_pref_media_servers', _jellyfin),
        _s('__APP_STATE_jellyfin_device_id', 'device-abc'),
        _s('__APP_STATE_pref_media_shares', _shares),
        _s('__APP_STATE_pref_suwayomi_servers', _suwayomi),
        _s('__APP_STATE_pref_yorin_servers', _yorin),
        _s('__APP_STATE_pref_opds_servers', _opds),
      ].join('\n'),
    );
    _prefs(paths.sharedPrefsDir, 'jellyfin_tokens', _s('8123456789012345678', 'enc:jf-token'));
    _prefs(paths.sharedPrefsDir, 'share_passwords', [_s('42', 'enc:smb-pass'), _s('43', 'gone')].join('\n'));
    _prefs(paths.sharedPrefsDir, 'suwayomi_passwords', _s('suwayomi.password.77', 'enc:sw-pass'));
    _prefs(paths.sharedPrefsDir, 'yorin_server_tokens', _s('yorinServer.token.99', 'enc:ys-token'));
  }

  test('imports every server list into the keys the hubs read, with the iOS spellings', () async {
    writeNative();
    final warnings = await importer().apply(paths);

    final jelly = JellyfinServerRecord.fromJson(jsonDecode(prefs.read(ServerKeys.jellyfin)!)[0])!;
    expect(jelly.sourceId, 8123456789012345678);
    expect(jelly.kind, JellyfinServerKind.emby);
    expect((jelly.serverId, jelly.name, jelly.url, jelly.userId, jelly.userName), ('srv-1', 'Home Emby', 'http://192.168.1.5:8096', 'u-1', 'mako'));
    expect(prefs.read(ServerKeys.deviceId), 'device-abc');
    expect(jsonDecode(prefs.read(ServerKeys.jellyfin)!)[0], containsPair('sourceID', 8123456789012345678));

    final shares = loadRecords(prefs, ServerKeys.shares, ShareRecord.fromJson);
    expect(shares.map((s) => (s.sourceId, s.kind.name, s.name, s.url, s.userName)), [
      (42, 'smb', 'NAS', 'smb://nas/anime', 'mako'),
      (43, 'webdav', 'Cloud', 'https://dav.example/files', ''),
    ]);

    final suwayomi = loadRecords(prefs, ServerKeys.suwayomi, SuwayomiServerRecord.fromJson);
    expect(suwayomi.map((s) => (s.serverId, s.userName, s.managedBy)), [(77, 'admin', null), (78, '', 99)]);
    expect(suwayomi.first.sources.single.displayName, 'MangaDex (EN)');
    expect(suwayomi.first.sources.single.supportsLatest, isTrue);

    final yorin = loadRecords(prefs, ServerKeys.yorin, YorinServerRecord.fromJson).single;
    expect((yorin.serverId, yorin.remoteId, yorin.url), (99, 'uuid-1', 'http://10.0.0.3:4610'));
    expect(yorin.engines, ['cloudstream', 'suwayomi']);
    expect(yorin.state, 'unreachable');

    // Secrets sit where `ServerSecrets` reads them, under the keys of `ServerKeys`.
    expect(secrets.values[ServerKeys.jellyfinToken(8123456789012345678)], 'jf-token');
    expect(secrets.values[ServerKeys.sharePassword(42)], 'smb-pass');
    expect(secrets.values.containsKey(ServerKeys.sharePassword(43)), isFalse);
    expect(secrets.values[ServerKeys.suwayomiPassword(77)], 'sw-pass');
    expect(secrets.values[ServerKeys.yorinToken(99)], 'ys-token');

    // One share password's Keystore key is gone: one warning, the rest moved.
    expect(warnings, hasLength(1));
  });

  test('a server that cannot be read and an unreadable list are named', () async {
    writeNative();
    final file = File(p.join(paths.sharedPrefsDir, 'app.yorin_preferences.xml'));
    file.writeAsStringSync(
      file
          .readAsStringSync()
          .replaceFirst(
            RegExp(r'<string name="__APP_STATE_pref_media_shares">[^<]*</string>'),
            '<string name="__APP_STATE_pref_media_shares">[{&quot;name&quot;:&quot;Old NAS&quot;}]</string>',
          )
          .replaceFirst(
            RegExp(r'<string name="__APP_STATE_pref_suwayomi_servers">[^<]*</string>'),
            '<string name="__APP_STATE_pref_suwayomi_servers">broken</string>',
          ),
    );
    final issues = await importer().apply(paths);
    expect(issues.first.area, MigrationArea.servers);
    expect(issues.first.items, ['Old NAS', 'All Suwayomi servers']);
    expect(loadRecords(prefs, ServerKeys.jellyfin, JellyfinServerRecord.fromJson), hasLength(1));
  });

  test('OPDS records become book servers with the preset recognised and the same source id', () async {
    writeNative();
    // `opds.password.<sourceId>` for the Calibre server.
    final calibre = opdsRecordFromAndroid(jsonDecode(_opds)[0])!;
    _prefs(paths.sharedPrefsDir, 'opds_passwords', _s('opds.password.${calibre.server.sourceId}', 'enc:calibre-pass'));
    await importer().apply(paths);

    final servers = loadRecords(prefs, bookServersKey, BookServer.fromJson);
    expect(servers.map((s) => (s.preset, s.address, s.userName, s.name)), [
      (BookServerPreset.calibreWeb, 'https://books.example:8083', 'mako', 'Calibre'),
      (BookServerPreset.kavita, 'https://kavita.example', '', 'Kavita'),
      (BookServerPreset.komga, 'https://komga.example', 'k', 'Komga'),
      (BookServerPreset.standardEbooks, BookServer.standardEbooksStart, 'me@x.org', 'Standard Ebooks'),
      (BookServerPreset.other, 'https://odd.example/library/feed.xml', '', 'Odd'),
    ]);
    // Library entries carry the id Android computed from the start page; Flutter's own formula gives the same one.
    for (final s in servers) {
      final key = s.preset == BookServerPreset.kavita ? 'KEY123' : '';
      expect(BookServer.makeSourceId(s.preset, s.address, s.userName, key), s.sourceId);
    }
    expect(secrets.values[bookServerSecretKey(servers[0].sourceId)], 'calibre-pass');
    expect(secrets.values[bookServerSecretKey(servers[1].sourceId)], 'KEY123');
  });

  test('a second run changes nothing and never overwrites what Flutter holds', () async {
    writeNative();
    prefs.values[ServerKeys.shares] = jsonEncode([
      {'sourceID': 42, 'kind': 'smb', 'name': 'Renamed', 'url': 'smb://nas/anime', 'userName': 'mako', 'addedAt': 1},
    ]);
    secrets.values[ServerKeys.yorinToken(99)] = 'typed-since';
    final first = importer();
    await first.apply(paths);
    final shares = loadRecords(prefs, ServerKeys.shares, ShareRecord.fromJson);
    expect(shares.map((s) => s.name), ['Renamed', 'Cloud']);
    expect(secrets.values[ServerKeys.yorinToken(99)], 'typed-since');
    final snapshot = {...prefs.values};
    final secretSnapshot = {...secrets.values};
    await importer().apply(paths);
    expect(prefs.values, snapshot);
    expect(secrets.values, secretSnapshot);
  });

  test('nothing native: nothing written', () async {
    expect(await importer().apply(paths), isEmpty);
    expect(prefs.values, isEmpty);
    expect(secrets.values, isEmpty);
  });

  group('tracker logins', () {
    test('MAL: seconds become milliseconds, user name from the username preference', () {
      final w = androidTrackerLogin(
        TrackerId.myAnimeList,
        username: 'mako',
        password: 'acc',
        display: 'mako',
        token: '{"refresh_token":"ref","access_token":"acc","expires_in":2678400,"created_at":1700000000}',
      )!;
      expect(jsonDecode(w['tracker.myAnimeList.oauth']!), {
        'refresh_token': 'ref',
        'access_token': 'acc',
        'token_type': 'Bearer',
        'created_at': 1700000000000,
        'expires_in': 2678400,
      });
      expect(w['tracker.myAnimeList.user_name'], 'mako');
    });

    test('Kitsu keeps its OAuth JSON, the user id is the saved password', () {
      final w = androidTrackerLogin(
        TrackerId.kitsu,
        username: 'a@b.c',
        password: '55555',
        display: 'Mako',
        token: '{"access_token":"a","created_at":1700000000,"expires_in":2592000,"refresh_token":"r"}',
      )!;
      expect(jsonDecode(w['tracker.kitsu.oauth']!), containsPair('access_token', 'a'));
      expect(w['tracker.kitsu.user_id'], '55555');
      expect(w['tracker.kitsu.user_name'], 'Mako');
    });

    test('Shikimori and Bangumi: created_at + expires_in become expires_at', () {
      const token = '{"access_token":"a","created_at":1700000000,"expires_in":86400,"refresh_token":"r"}';
      final shiki = androidTrackerLogin(TrackerId.shikimori, username: '123', password: 'a', display: 'nick', token: token)!;
      expect(jsonDecode(shiki['tracker.shikimori.oauth']!), {'access_token': 'a', 'refresh_token': 'r', 'expires_at': 1700086400});
      expect(shiki['tracker.shikimori.user_id'], '123');
      expect(shiki['tracker.shikimori.user_name'], 'nick');
      final bgm = androidTrackerLogin(TrackerId.bangumi, username: 'mako', password: 'a', display: '', token: token)!;
      expect(bgm['tracker.bangumi.user_name'], 'mako');
      expect(bgm.containsKey('tracker.bangumi.user_id'), isFalse);
    });

    test('Hikka, MangaUpdates, MangaBaka, Comick', () {
      final hikka = androidTrackerLogin(TrackerId.hikka, username: 'ref', password: 'sec', display: 'hk', token: '{"secret":"sec","expiration":1800000000,"created":1700000000}')!;
      expect(hikka, {'tracker.hikka.token': 'sec', 'tracker.hikka.expiration': '1800000000', 'tracker.hikka.user_name': 'hk'});
      final mu = androidTrackerLogin(TrackerId.mangaUpdates, username: '9', password: 'session', display: 'mu', token: '')!;
      expect(mu, {'tracker.mangaUpdates.session': 'session', 'tracker.mangaUpdates.user_name': 'mu'});
      const oauth = '{"access_token":"a","refresh_token":"r","expires_at":1800000000,"scope":"x"}';
      for (final t in [TrackerId.mangaBaka, TrackerId.comick]) {
        final w = androidTrackerLogin(t, username: 'user', password: 'a', display: 'me', token: oauth)!;
        expect(jsonDecode(w['tracker.${t.name}.oauth']!), {'access_token': 'a', 'refresh_token': 'r', 'expires_at': 1800000000});
        expect(w['tracker.${t.name}.user_name'], 'me');
      }
    });

    test('server trackers and half-saved logins need a new login', () {
      expect(androidTrackerLogin(TrackerId.komga, username: 'user', password: 'pass', display: '', token: ''), isNull);
      expect(androidTrackerLogin(TrackerId.myAnimeList, username: 'x', password: 'y', display: '', token: ''), isNull);
    });

    test('Hardcover, Novel Updates, NovelList, Trakt and Simkl move from their own files', () async {
      _prefs(paths.sharedPrefsDir, 'hardcover_account',
          [_s('token', 'enc:hc-token'), '<long name="user_id" value="4321" />', _s('username', 'mako')].join('\n'));
      _prefs(paths.sharedPrefsDir, 'novelupdates_account', _s('secret', 'enc:wordpress_logged_in=abc'));
      _prefs(paths.sharedPrefsDir, 'novellist_account', _s('secret', 'gone'));
      _prefs(paths.sharedPrefsDir, 'novellist_ids', [_s('11', 'uuid-11'), _s('12', 'uuid-12')].join('\n'));
      _prefs(
        paths.sharedPrefsDir,
        'app.yorin_preferences',
        [
          _s('__PRIVATE_trakt_access_token', 'tr-acc'),
          _s('__PRIVATE_trakt_refresh_token', 'tr-ref'),
          '<long name="__PRIVATE_trakt_expires_at" value="1800000000000" />',
          _s('__PRIVATE_trakt_username', 'mako-t'),
          _s('__PRIVATE_simkl_access_token', 'sk-acc'),
          _s('__PRIVATE_simkl_username', 'mako-s'),
        ].join('\n'),
      );
      final credentials = MemoryCredentialStore();
      final ext = LegacyTrackerAccountsImport(decryptor: _PrefixDecryptor(), credentials: credentials, prefs: prefs);
      final warnings = await ext.apply(paths);

      expect(credentials.values['tracker.hardcover.token'], 'hc-token');
      expect(credentials.values['tracker.hardcover.user_id'], '4321');
      expect(credentials.values['tracker.hardcover.user_name'], 'mako');
      expect(credentials.values['tracker.novelUpdates.secret'], 'wordpress_logged_in=abc');
      expect(credentials.values.containsKey('tracker.novelList.secret'), isFalse);
      expect(jsonDecode(credentials.values['tracker.novelList.ids']!), {'11': 'uuid-11', '12': 'uuid-12'});
      expect(jsonDecode(credentials.values['tracker.trakt.oauth']!), {'accessToken': 'tr-acc', 'refreshToken': 'tr-ref', 'expiresAt': 1800000000000});
      expect(prefs.values['trakt_user_name'], 'mako-t');
      expect(credentials.values['tracker.simkl.token'], 'sk-acc');
      expect(prefs.values['simkl_user_name'], 'mako-s');
      expect('${warnings.single}', contains('NovelList'));
      expect(ext.moved, 4);

      // A second run adds nothing.
      credentials.values['tracker.trakt.oauth'] = 'kept';
      await ext.apply(paths);
      expect(credentials.values['tracker.trakt.oauth'], 'kept');
    });
  });
}
