import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/features/stremio/core/local_aniyomi_addons.dart';
import 'package:yorin/sources/mihon/mihon_models.dart';
import 'package:yorin_extensions/yorin_extensions.dart';

/// The shared contract contracts/fixtures/extension-host/aniyomi-stremio.json, as the native `LocalAniyomiAddons`
/// passes it (the manifest's description says where it runs, so it is not compared).
void main() {
  final fixture = jsonDecode(File('../../contracts/fixtures/extension-host/aniyomi-stremio.json').readAsStringSync())
      as Map<String, Object?>;
  final pkg = fixture['pkg']! as String;

  group('ids', () {
    for (final c in ((fixture['ids']! as Map)['encode'] as List).cast<Map<String, Object?>>()) {
      test('encode: ${c['name']}', () {
        expect(
          LocalAniyomiAddons.encode(pkg: c['pkg']! as String, sourceId: c['sourceId']! as String, url: c['url']! as String),
          c['id'],
        );
      });
    }
    for (final c in ((fixture['ids']! as Map)['decode'] as List).cast<Map<String, Object?>>()) {
      test('decode: ${c['name']}', () {
        final decoded = LocalAniyomiAddons.decode(pkg: c['pkg']! as String, id: c['id']! as String);
        final expected = c['expect'] as Map?;
        expect(decoded == null ? null : {'sourceId': decoded.sourceId, 'url': decoded.url}, expected);
      });
    }
  });

  for (final c in (fixture['languages']! as List).cast<Map<String, Object?>>()) {
    test('language "${c['label']}"', () => expect(LocalAniyomiAddons.languageCode(c['label']! as String), c['code']));
  }

  for (final c in (fixture['replies']! as List).cast<Map<String, Object?>>()) {
    test('reply: ${c['name']}', () async {
      final host = _ScriptedHost((c['calls']! as List).cast<Map<String, Object?>>());
      final installed = [
        for (final e in (c['installed'] as List? ?? const []).cast<Map<String, Object?>>()) MihonInstalledExtension.fromJson(e),
      ];
      final addons = LocalAniyomiAddons(host: host, extensions: () => installed);
      final query = (c['query'] as Map?)?.entries.map((e) => '${e.key}=${e.value}').join('&');
      final reply = await addons.handle('yorin-local://aniyomi/${_asClientSends(c['path']! as String)}${query == null ? '' : '?$query'}');
      final expected = c['expect']! as Map<String, Object?>;
      final body = jsonDecode(utf8.decode(reply.bytes)) as Map<String, Object?>;
      final expectedBody = Map<String, Object?>.from(expected['body']! as Map);
      if (body.containsKey('catalogs')) {
        expect(body.remove('description'), startsWith('Aniyomi extension '));
        expectedBody.remove('description');
      }
      expect(reply.status, expected['status']);
      expect(body, expectedBody);
      expect(host.remaining, isEmpty, reason: 'every scripted call is made');
    });
  }

  test('the manifest says it runs on this device', () {
    final ext = MihonInstalledExtension(
      pkgName: pkg,
      name: 'Aniyomi: Example Anime',
      versionName: '14.3',
      versionCode: 3,
      libVersion: 14,
      lang: 'en',
      sources: const [],
      family: 'anime',
    );
    expect(LocalAniyomiAddons.manifest(ext)['description'], 'Aniyomi extension Example Anime, running on this iPhone.');
  });
}

/// The fixture's paths are decoded; the add-on client percent-encodes an extra segment's value (StremioRoutes.url),
/// so a query holding '&' stays one value.
String _asClientSends(String path) {
  final parts = path.split('/');
  if (parts.length != 5 || !parts.last.endsWith('.json')) return path;
  final extra = parts.last.substring(0, parts.last.length - 5);
  final eq = extra.indexOf('=');
  if (eq < 0) return path;
  parts[4] = '${extra.substring(0, eq)}=${Uri.encodeComponent(extra.substring(eq + 1))}.json';
  return parts.join('/');
}

class _ScriptedHost implements ExtensionHost {
  _ScriptedHost(List<Map<String, Object?>> calls) : remaining = [...calls];

  final List<Map<String, Object?>> remaining;

  @override
  Future<Map<String, Object?>> call(String method, Map<String, Object?> args) async {
    expect(remaining, isNotEmpty, reason: 'unexpected call $method $args');
    final next = remaining.removeAt(0);
    expect(method, next['method']);
    expect(args, next['args']);
    if (next['error'] case final Map error) {
      throw ExtensionHostException(error['code']! as String, error['message']! as String);
    }
    return {'result': next['result']};
  }

  @override
  Stream<HostEvent> events() => const Stream.empty();
}
