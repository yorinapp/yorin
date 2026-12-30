import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/features/servers/jellyfin_models.dart';
import 'package:yorin/features/servers/share_models.dart';
import 'package:yorin/features/servers/webdav_client.dart';

import '../../sources/runtime/fixtures.dart';

void main() {
  final share = readFixtureObject('webdav/expected.json');
  final jelly = readFixtureObject('jellyfin/expected.json');

  group('share contract', () {
    test('source ids', () {
      for (final c in (share['sourceId']! as List).cast<Map<String, Object?>>()) {
        final kind = c['kind'] == 'smb' ? ShareKind.smb : ShareKind.webdav;
        expect(ShareUrl.sourceId(kind, c['url']! as String, c['user']! as String), c['value']);
      }
    });

    test('normalizeWebDav', () {
      for (final c in (share['normalizeShareUrl']! as List).cast<Map<String, Object?>>()) {
        expect(ShareUrl.normalizeWebDav(c['input']! as String), c['output'], reason: '${c['input']}');
      }
    });

    test('normalizeSmb', () {
      for (final c in (share['normalizeSmbUrl']! as List).cast<Map<String, Object?>>()) {
        final got = ShareUrl.normalizeSmb(c['input']! as String);
        expect(got?.url, c['output'], reason: '${c['input']}');
        if (got != null) {
          expect(got.host, c['host']);
          expect(got.share, c['share']);
          expect(got.path, c['path']);
        }
      }
    });

    test('basic auth and file urls', () {
      for (final c in (share['basicAuth']! as List).cast<Map<String, Object?>>()) {
        expect(ShareUrl.basicAuth(c['user']! as String, c['password']! as String), c['header']);
      }
      for (final c in (share['fileUrl']! as List).cast<Map<String, Object?>>()) {
        expect(ShareUrl.fileUrl(c['base']! as String, c['path']! as String, folder: c['folder']! as bool), c['url']);
      }
    });

    test('titles', () {
      for (final c in (share['titles']! as List).cast<Map<String, Object?>>()) {
        expect(ShareListing.fileTitle(c['name']! as String), c['title'], reason: '${c['name']}');
      }
    });

    test('PROPFIND listings', () {
      for (final c in (share['listings']! as List).cast<Map<String, Object?>>()) {
        final data = File('$contractsDir/webdav/${c['file']}').readAsBytesSync();
        final entries = WebDavPropfind.entries(data, base: c['base']! as String, folder: c['folder']! as String);
        final want = (c['entries']! as List).cast<Map<String, Object?>>();
        expect(entries.map((e) => e.name).toList(), want.map((e) => e['name']).toList());
        for (var i = 0; i < want.length; i++) {
          expect(entries[i].path, want[i]['path']);
          expect(entries[i].folder, want[i]['folder']);
          expect(entries[i].size, want[i]['size']);
          expect(entries[i].subtitles.map((s) => s.path).toList(),
              (want[i]['subtitles']! as List).map((s) => (s as Map)['path']).toList());
        }
      }
    });

    test('natural sort and search', () {
      expect(ShareListing.naturalCompare('Episode 2', 'Episode 10') < 0, isTrue);
      final c = (share['search']! as List).cast<Map<String, Object?>>().first;
      final data = File('$contractsDir/webdav/${c['file']}').readAsBytesSync();
      final all = WebDavPropfind.entries(data, base: 'https://nas.example.invalid/remote.php/dav/files/sample-user', folder: '/Movies');
      expect(ShareListing.search(all, c['query']! as String).map((e) => e.name).toList(), c['names']);
    });
  });

  group('jellyfin contract', () {
    test('source id and url normalizer', () {
      final sid = jelly['sourceId']! as Map<String, Object?>;
      expect(JellyfinServer.sourceId(jelly['serverId']! as String, jelly['userId']! as String), sid['value']);
      for (final c in (jelly['normalizeServerUrl']! as List).cast<Map<String, Object?>>()) {
        expect(JellyfinServer.normalizeUrl(c['input']! as String), c['output'], reason: '${c['input']}');
      }
    });

    test('auth headers', () {
      final h = jelly['authHeaders']! as Map<String, Object?>;
      final c = h['client']! as Map<String, Object?>;
      final info = JellyfinClientInfo(
        client: c['client']! as String,
        device: c['device']! as String,
        deviceId: c['deviceId']! as String,
        version: c['version']! as String,
      );
      final token = h['token']! as String;
      expect(info.headers(JellyfinServerKind.jellyfin, token), (h['jellyfin']! as Map).cast<String, String>());
      expect(info.headers(JellyfinServerKind.jellyfin, null), (h['jellyfinNoToken']! as Map).cast<String, String>());
      expect(info.headers(JellyfinServerKind.emby, token), (h['emby']! as Map).cast<String, String>());
      expect(info.headers(JellyfinServerKind.emby, null), (h['embyNoToken']! as Map).cast<String, String>());
    });

    test('ticks', () {
      for (final c in (jelly['ticks']! as List).cast<Map<String, Object?>>()) {
        expect(JellyfinMapping.ticksToMs(c['ticks']! as int), c['ms']);
      }
    });

    test('item paths', () {
      final paths = jelly['paths']! as Map<String, Object?>;
      final user = jelly['userId']! as String;
      expect(JellyfinPaths.views(user), paths['views']);
      expect(JellyfinPaths.resume(user), paths['resume']);
      expect(JellyfinPaths.nextUp(user), paths['nextUp']);
      expect(JellyfinPaths.item(user, '5c2f0e4d7a1b4c3e9f8a6b5d4c3e2f1a'), paths['item']);
    });

    test('cards from the library listing', () {
      final base = jelly['base']! as String;
      final want = ((jelly['cards']! as Map)['items_library_movies.json']! as List).cast<Map<String, Object?>>();
      final json = jsonDecode(File('$contractsDir/jellyfin/items_library_movies.json').readAsStringSync());
      final cards = [
        for (final item in JellyfinJson.items(json)) ?JellyfinMapping.card(base, item),
      ];
      expect(cards.map((c) => c.url).toList(), want.map((c) => c['url']).toList());
      expect(cards.map((c) => c.title).toList(), want.map((c) => c['title']).toList());
      expect(cards.map((c) => c.posterUrl).toList(), want.map((c) => c['posterUrl']).toList());
    });
  });
}
