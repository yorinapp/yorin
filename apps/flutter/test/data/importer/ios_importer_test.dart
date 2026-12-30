import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:yorin/data/importer/ios_import_keys.g.dart';
import 'package:yorin/data/importer/ios_importer.dart';
import 'package:yorin/data/importer/migration_issue.dart';
import 'package:yorin/data/settings/setting_value.dart';
import 'package:yorin/features/media_show/detail/anime_season_row.dart' show AnimeSeasonHit, AnimeSeasonSourceMap;

import '../../../tool/ios_import_keys.dart' as gen;

/// The native app as the Runner channel reports it.
class FakeSource implements IosLegacySource {
  FakeSource({
    this.standard = const {},
    this.suites = const {},
    this.keychain = const {},
    this.bookmarks = const {},
    this.jar = const [],
  });

  final Map<String, Object?> standard;
  final Map<String, Map<String, Object?>> suites;

  /// By service; '' is the service-less items.
  final Map<String, Map<String, String>> keychain;

  /// Bookmark text → resolved path.
  final Map<String, String> bookmarks;
  final List<Map<String, Object?>> jar;

  @override
  Future<Map<String, Object?>> defaults({String? suite}) async => suite == null ? standard : (suites[suite] ?? {});

  @override
  Future<List<LegacyKeychainItem>> keychainItems({String? service}) async => [
    for (final MapEntry(:key, :value) in (keychain[service ?? ''] ?? const <String, String>{}).entries)
      LegacyKeychainItem(key, value),
  ];

  @override
  Future<String?> resolveBookmark(Uint8List bookmark) async => bookmarks[utf8.decode(bookmark)];

  @override
  Future<List<Map<String, Object?>>> cookies() async => jar;
}

class MemoryPrefs implements ImportPreferences {
  MemoryPrefs([Map<String, Object>? initial]) : values = {...?initial};
  final Map<String, Object> values;

  @override
  bool has(String key) => values.containsKey(key);

  @override
  Future<void> write(String key, Object value) async => values[key] = value;
}

class MemorySecrets implements ImportSecrets {
  final values = <String, String>{};
  final thisDevice = <String>{};

  /// The one key the Keychain refuses.
  String? refuse;

  @override
  Future<bool> has(String key) async => values.containsKey(key);

  @override
  Future<void> write(String key, String value, {bool thisDeviceOnly = false}) async {
    if (key == refuse) throw StateError('refused');
    values[key] = value;
    if (thisDeviceOnly) thisDevice.add(key);
  }
}

Map<String, Object?> data(String text) => {r'$data': Uint8List.fromList(utf8.encode(text))};

void main() {
  group('generated keys', () {
    test('ios_import_keys.g.dart matches the setting keys declared in lib/', () {
      final (kinds, raw) = gen.scanLib();
      expect(
        File(gen.output).readAsStringSync(),
        gen.render(kinds, raw),
        reason: 'run: dart run tool/ios_import_keys.dart',
      );
    });

    test('every native AppPreferences key has a Flutter setting', () {
      final swift = File('../ios/App/Preferences/AppPreferences.swift');
      if (!swift.existsSync()) return markTestSkipped('apps/ios not checked out');
      final text = swift.readAsStringSync();
      final keys = text.substring(text.indexOf('enum Keys'));
      final names = RegExp(r'static let \w+ = "([^"]+)"').allMatches(keys).map((m) => m.group(1)!).toList();
      expect(names, isNotEmpty);
      expect([
        for (final n in names)
          // Moved under another name by the importer (`novels.hiddenSources`), or never needed.
          if (!declaredSettingKinds.containsKey(n) && !isIgnoredNativeKey(n) && !isHandledNativeKey(n)) n,
      ], isEmpty);
    });
  });

  group('convertForSetting', () {
    test('keeps native types for undeclared keys', () {
      expect(convertForSetting(true, null), true);
      expect(convertForSetting(3, null), 3);
      expect(convertForSetting(1.5, null), 1.5);
      expect(convertForSetting(['a', 'b'], null), ['a', 'b']);
      expect(convertForSetting(data('{}'), null), isNull);
      expect(convertForSetting({'a': 1}, null), isNull);
    });

    test('casts to the declared kind', () {
      expect(convertForSetting(1, SettingKind.bool), true);
      expect(convertForSetting(2.0, SettingKind.int), 2);
      expect(convertForSetting(2.5, SettingKind.int), isNull);
      expect(convertForSetting(1, SettingKind.double), 1.0);
      expect(convertForSetting(['x'], SettingKind.strings), ['x']);
      expect(convertForSetting([1, 2], SettingKind.strings), ['1', '2']);
      expect(convertForSetting('yes', SettingKind.int), isNull);
    });

    test('Data becomes its JSON text; dictionaries become JSON', () {
      expect(convertForSetting(data('{"cursor":5}'), SettingKind.string), '{"cursor":5}');
      expect(convertForSetting({'a': 'b'}, SettingKind.string), '{"a":"b"}');
      expect(convertForSetting(data('["a","b"]'), SettingKind.strings), ['a', 'b']);
    });

    test('dates: milliseconds for ints, seconds for doubles', () {
      final date = {r'$date': 1700000000.5};
      expect(convertForSetting(date, SettingKind.int), 1700000000500);
      expect(convertForSetting(date, SettingKind.double), 1700000000.5);
      expect(convertForRaw(date), 1700000000500);
    });

    test('raw keys: Data as text, lists of strings kept', () {
      expect(convertForRaw(data('[{"id":1}]')), '[{"id":1}]');
      expect(convertForRaw(['a']), ['a']);
      expect(convertForRaw({'k': data('x')}), '{"k":"x"}');
    });
  });

  group('secrets', () {
    test('Swift dates in Discord tokens and the Friends session become ms since 1970', () {
      final discord = convertLegacySecret(
        'discord.presence.tokens',
        jsonEncode({'accessToken': 'a', 'refreshToken': 'r', 'expiresAt': 0}),
      )!;
      expect(jsonDecode(discord)['expiresAt'], swiftReferenceDateOffset * 1000);
      final friends = convertFriendsSession(
        jsonEncode({'accessToken': 'a', 'refreshToken': 'r', 'expiresAt': 10.5, 'userID': 'u'}),
      )!;
      expect(jsonDecode(friends), {
        'accessToken': 'a',
        'refreshToken': 'r',
        'expiresAt': (swiftReferenceDateOffset + 10.5) * 1000,
        'userID': 'u',
      });
      expect(convertFriendsSession('{"userID":"u"}'), isNull);
      expect(convertLegacySecret('tracker.anilist.token', 'tok'), 'tok');
      expect(convertLegacySecret('tracker.anilist.token', ''), isNull);
    });
  });

  group('run', () {
    late Directory support;
    setUp(() => support = Directory.systemTemp.createTempSync('ios_import'));
    tearDown(() => support.deleteSync(recursive: true));

    IosLegacyImporter importer(FakeSource source, MemoryPrefs prefs, MemorySecrets secrets) => IosLegacyImporter(
      source: source,
      prefs: prefs,
      secrets: secrets,
      supportDir: support.path,
      clock: () => DateTime.fromMillisecondsSinceEpoch(1000),
    );

    test('moves a native install and never overwrites', () async {
      File(p.join(support.path, 'Extensions', 'pkg.a', 'extension.js')).createSync(recursive: true);
      File(p.join(support.path, 'novels', 'downloads', '7', '9.html')).createSync(recursive: true);
      File(p.join(support.path, 'covers', 'custom', '42')).createSync(recursive: true);
      File(p.join(support.path, 'NovelFonts', 'custom.ttf'))
        ..createSync(recursive: true)
        ..writeAsBytesSync([1, 2, 3]);
      final source = FakeSource(
        standard: {
          'night_mode': 2,
          'grid_size_float': 3,
          'pref_display_library_layout': 0,
          'source_languages': ['en', 'ja'],
          'yorin_account_sync_state': data('{"cursor":12,"offset":0}'),
          'media.servers': data('[{"sourceID":1,"name":"Attic"}]'),
          'media_stream_memory': {'42': 'Server A 1080p'},
          'some_feature_flag': true,
          'tv_only': true,
          'source_123_lang': 'en',
          'source_123_types': ['a'],
          'source_en.aidoku_x': 'kept',
          'media.settings.5': '{"q":"hd"}',
          'webview_user_agents': {'example.com': 'UA'},
          'browser_routed_hosts': ['b.com', 'a.com'],
          'manga.localExtensions.repositories': data('[{"url":"https://r","name":"R","extensions":[]}]'),
          'novel_custom_font_name': 'My Font',
          'backup_folder_bookmark': data('bm-backup'),
          'sync_folder_bookmark': data('bm-gone'),
        },
        suites: {
          'novel.plugin-storage': {
            'plugin.x': {'k': '"v"'},
          },
        },
        keychain: {
          '': {
            'tracker.anilist.token': 'al',
            'jellyfin.token.3': 'jf',
            'share.password.9': 'sh',
            'suwayomi.password.4': 'sw',
            'yorinserver.token.5': 'ys',
            'novel.book.secret.6': 'bk',
            'torbox.apiKey': 'tb',
            'plugins.tmdb-key': 'tm',
            'habits_lock_pin': '1234',
          },
          'media.settings': {'5.key': 'secret'},
          'friends-league': {
            'session': jsonEncode({'accessToken': 'a', 'refreshToken': 'r', 'expiresAt': 0, 'userID': 'u'}),
          },
        },
        bookmarks: {'bm-backup': '/private/var/iCloud/Backups'},
        jar: [
          {'name': 'cf_clearance', 'value': 'x', 'domain': 'site.com', 'path': '/'},
          {'name': 'old', 'value': 'x', 'domain': 'site.com', 'path': '/', 'expires': 1},
        ],
      );
      // The user already chose a dark theme mode and signed in to AniList in this build.
      final prefs = MemoryPrefs({'yorin.night_mode': 1});
      final secrets = MemorySecrets()..values['tracker.aniList.token'] = 'new';

      final outcome = (await importer(source, prefs, secrets).run())!;

      // The server without an address and the sync folder that no longer resolves, each by name.
      expect(outcome.warnings.map((w) => w.area), [MigrationArea.servers, MigrationArea.settings]);
      expect(outcome.warnings.first.items, ['Attic']);
      expect(jsonDecode(prefs.values['yorin.player_stream_memory']! as String), {'42': 'Server A 1080p'});
      expect(prefs.values['yorin.night_mode'], 1);
      expect(prefs.values['yorin.grid_size_float'], 3.0);
      expect(prefs.values['yorin.pref_display_library_layout'], 0);
      expect(prefs.values['yorin.source_languages'], ['en', 'ja']);
      expect(prefs.values['yorin.yorin_account_sync_state'], '{"cursor":12,"offset":0}');
      expect(prefs.values['media.servers'], '[{"sourceID":1,"name":"Attic"}]');
      expect(prefs.values['yorin.some_feature_flag'], true);
      expect(prefs.values.containsKey('yorin.tv_only'), isFalse);
      expect(prefs.values.containsKey('yorin.source_123_lang'), isFalse);
      expect(prefs.values['yorin.manga.localExtensions.repositories'], ['https://r']);
      expect(prefs.values['yorin.backup_folder_path'], '/private/var/iCloud/Backups');
      expect(prefs.values.containsKey('yorin.sync_folder_path'), isFalse);
      expect(prefs.values['yorin.ios_import_completed_at'], 1000);
      expect(prefs.values['yorin.ios_import_completed_as'], 'imported');

      expect(secrets.values['tracker.aniList.token'], 'new');
      expect(secrets.values.containsKey('tracker.anilist.token'), isFalse);
      // Server secrets: `SecureServerSecretStore` keeps them under `servers.<account>`; TorBox and Nuvio's TMDB key under
      // `media.settings.<account>`.
      expect(secrets.values['servers.jellyfin.token.3'], 'jf');
      expect(secrets.values['servers.share.password.9'], 'sh');
      expect(secrets.values['servers.suwayomi.password.4'], 'sw');
      expect(secrets.values['servers.yorinserver.token.5'], 'ys');
      expect(secrets.values['servers.novel.book.secret.6'], 'bk');
      expect(secrets.values['media.settings.torbox.apiKey'], 'tb');
      expect(secrets.values['media.settings.plugins.tmdb-key'], 'tm');
      expect(secrets.values.containsKey('jellyfin.token.3'), isFalse);
      expect(secrets.thisDevice, containsAll(['servers.jellyfin.token.3', 'servers.share.password.9', 'yorin.friends.session']));
      expect(secrets.values['habits_lock_pin'], '1234');
      expect(secrets.values['media.settings.5.key'], 'secret');
      expect(jsonDecode(secrets.values['yorin.friends.session']!)['expiresAt'], swiftReferenceDateOffset * 1000);

      Map<String, Object?> json(String path) =>
          jsonDecode(File(p.join(support.path, path)).readAsStringSync()) as Map<String, Object?>;
      expect(json('js-preferences/123.json'), {
        'lang': 'en',
        'types': ['a'],
      });
      expect(File(p.join(support.path, 'js-preferences', 'en.aidoku.json')).existsSync(), isFalse);
      expect(json('source-runtime/browser.json'), {
        'webview_user_agents': {'example.com': 'UA'},
        'browser_routed_hosts': ['a.com', 'b.com'],
      });
      expect(json('media-settings.json'), {'media.settings.5': '{"q":"hd"}'});
      expect(json('novel-plugin-storage.json'), {
        'plugin.x': {'k': '"v"'},
      });
      expect((json('source-runtime/cookies.json')['cookies'] as List).map((c) => (c as Map)['name']), ['cf_clearance']);
      final font = json('novel-reader-font.json');
      expect(font['family'], 'My Font');
      expect(font['dataUrl'], 'data:font/ttf;base64,AQID');

      expect(File(p.join(support.path, 'js-extensions', 'pkg.a', 'extension.js')).existsSync(), isTrue);
      // Copied, not moved: the native folder stays.
      expect(Directory(p.join(support.path, 'Extensions')).existsSync(), isTrue);
      expect(File(p.join(support.path, 'novel-downloads', '7', '9.html')).existsSync(), isTrue);
      expect(File(p.join(support.path, 'custom_covers', '42.jpg')).existsSync(), isTrue);

      // Runs once.
      expect(await importer(source, prefs, secrets).run(), isNull);
    });

    test('a login that cannot be saved is named and the others still move', () async {
      final secrets = MemorySecrets()..refuse = 'tracker.aniList.token';
      final outcome = await IosLegacyImporter(
        source: FakeSource(
          standard: {'night_mode': 2},
          keychain: {
            '': {'tracker.anilist.token': 'al', 'discord.presence.tokens': 'not json', 'share.password.9': 'sh'},
          },
        ),
        prefs: MemoryPrefs(),
        secrets: secrets,
        supportDir: support.path,
      ).run();
      final issue = outcome!.warnings.singleWhere((w) => w.area == MigrationArea.account);
      expect(issue.items, ['AniList', 'Discord']);
      expect(secrets.values['servers.share.password.9'], 'sh');
      expect(issue.toString(), isNot(contains('not json')));
    });

    test('a fresh install records that nothing was there', () async {
      final prefs = MemoryPrefs();
      final outcome = (await importer(FakeSource(), prefs, MemorySecrets()).run())!;
      expect(outcome.imported, isFalse);
      expect(prefs.values['yorin.ios_import_completed_as'], 'nothing');
    });

    test('files already in the Flutter folders stay', () async {
      File(p.join(support.path, 'Extensions', 'pkg.a', 'extension.js'))
        ..createSync(recursive: true)
        ..writeAsStringSync('old');
      File(p.join(support.path, 'Extensions', 'pkg.b', 'extension.js')).createSync(recursive: true);
      File(p.join(support.path, 'js-extensions', 'pkg.a', 'extension.js'))
        ..createSync(recursive: true)
        ..writeAsStringSync('new');
      File(p.join(support.path, 'js-preferences', '1.json'))
        ..createSync(recursive: true)
        ..writeAsStringSync('{"lang":"fr"}');
      await importer(
        FakeSource(standard: {'source_1_lang': 'en', 'source_1_x': true}),
        MemoryPrefs(),
        MemorySecrets(),
      ).run();
      expect(File(p.join(support.path, 'js-extensions', 'pkg.a', 'extension.js')).readAsStringSync(), 'new');
      expect(File(p.join(support.path, 'js-extensions', 'pkg.b', 'extension.js')).existsSync(), isTrue);
      expect(jsonDecode(File(p.join(support.path, 'js-preferences', '1.json')).readAsStringSync()), {
        'lang': 'fr',
        'x': true,
      });
    });

    test('tracker logins, novel source state, source health and the season map', () async {
      final source = FakeSource(
        standard: {
          'anilist_user_id': 4242,
          'anilist_score_type': 'POINT_100',
          'myanimelist_user_name': 'mal-me',
          'kitsu_user_id': '77',
          'kitsu_user_name': 'kitsu-me',
          'mangaupdates_user_name': 'mu-me',
          'hardcover_user_id': 9,
          'hardcover_user_name': 'hc-me',
          'tracker_expired_logins': [3],
          'novels.hiddenSources': [12, 34],
          'novels.sourceChecks': {'12': 'https://site.test/check'},
          'source_health_checks': false,
          'source_health_last_check': 1700000000.5,
          'source_health_records': data(
            jsonEncode({
              '5': {
                'outcomes': [
                  {'date': 0, 'operation': 'browse'},
                  {
                    'date': 10,
                    'operation': 'pages',
                    'error': {
                      'http': {'_0': 503},
                    },
                    'message': 'busy',
                  },
                  {
                    'date': 20,
                    'operation': 'details',
                    'error': {'cloudflare': <String, Object?>{}},
                  },
                ],
                'lastSuccess': 0,
                'failingSince': 10,
              },
            }),
          ),
          'anime.seasons.sourceMap': data(
            '{"hits":{"7|21":{"url":"/a","title":"A S2"}},"misses":{"7|22":700000000}}',
          ),
        },
        keychain: {
          '': {
            'tracker.anilist.token': 'al',
            'tracker.myanimelist.oauth': '{"access_token":"m"}',
            'tracker.kitsu.oauth': '{"access_token":"k"}',
            'tracker.mangaupdates.session': 'mu',
            'tracker.hardcover.token': 'hc',
            'tracker.trakt.oauth': '{"access_token":"t"}',
          },
        },
      );
      final prefs = MemoryPrefs();
      final secrets = MemorySecrets();
      await importer(source, prefs, secrets).run();

      expect(secrets.values, containsPair('tracker.aniList.token', 'al'));
      expect(secrets.values, containsPair('tracker.aniList.user_id', '4242'));
      expect(secrets.values, containsPair('tracker.aniList.score_type', 'POINT_100'));
      expect(secrets.values, containsPair('tracker.myAnimeList.oauth', '{"access_token":"m"}'));
      expect(secrets.values, containsPair('tracker.myAnimeList.user_name', 'mal-me'));
      expect(secrets.values, containsPair('tracker.kitsu.oauth', '{"access_token":"k"}'));
      expect(secrets.values, containsPair('tracker.kitsu.user_id', '77'));
      expect(secrets.values, containsPair('tracker.kitsu.user_name', 'kitsu-me'));
      expect(secrets.values, containsPair('tracker.mangaUpdates.session', 'mu'));
      expect(secrets.values, containsPair('tracker.mangaUpdates.user_name', 'mu-me'));
      expect(secrets.values, containsPair('tracker.hardcover.token', 'hc'));
      expect(secrets.values, containsPair('tracker.hardcover.user_id', '9'));
      expect(secrets.values, containsPair('tracker.hardcover.user_name', 'hc-me'));
      // Trakt and Simkl already use the native names.
      expect(secrets.values, containsPair('tracker.trakt.oauth', '{"access_token":"t"}'));
      expect(prefs.values['yorin.tracker_expired_logins'], ['3']);
      expect(prefs.values.containsKey('yorin.kitsu_user_name'), isFalse);

      expect(prefs.values['yorin.novels_hidden_sources'], ['12', '34']);
      expect(prefs.values['yorin.novels_source_checks'], ['12|https://site.test/check']);
      expect(prefs.values.containsKey('yorin.novels.hiddenSources'), isFalse);

      expect(prefs.values['yorin.source_health_checks'], false);
      final health = jsonDecode(File(p.join(support.path, 'source-health.json')).readAsStringSync()) as Map;
      expect(health['lastCheck'], 1700000000500);
      final record = (health['records'] as Map)['5'] as Map;
      expect(record['lastSuccess'], swiftReferenceDateOffset * 1000);
      expect(record['failingSince'], (swiftReferenceDateOffset + 10) * 1000);
      expect(record['outcomes'], [
        {'date': swiftReferenceDateOffset * 1000, 'operation': 'browse'},
        {
          'date': (swiftReferenceDateOffset + 10) * 1000,
          'operation': 'pages',
          'error': 'http',
          'code': 503,
          'message': 'busy',
        },
        {'date': (swiftReferenceDateOffset + 20) * 1000, 'operation': 'details', 'error': 'cloudflare'},
      ]);

      final map = AnimeSeasonSourceMap(stored: prefs.values['yorin.anime.seasons.sourceMap']! as String);
      expect(map.hit(7, 21)?.title, 'A S2');
      expect(map.hit(7, 21)?.url, '/a');
      expect(map.missedRecently(7, 22, DateTime.now()), isFalse);
      String? saved;
      AnimeSeasonSourceMap(save: (json) => saved = json).remember(1, 2, const AnimeSeasonHit(url: '/b', title: 'B'));
      expect(AnimeSeasonSourceMap(stored: saved).hit(1, 2)?.url, '/b');
    });
  });
}
