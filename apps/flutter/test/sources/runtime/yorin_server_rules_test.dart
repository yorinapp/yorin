import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/sources/runtime/http_models.dart';
import 'package:yorin/sources/runtime/yorin_server/yorin_server_client.dart';

import 'fixtures.dart';

void main() {
  group('pairing.json', () {
    final fixture = readFixtureObject('yorin-server/pairing.json');
    for (final c in (fixture['cases']! as List).cast<Map<String, Object?>>()) {
      test('${c['name']}', () {
        final expect_ = c['expect']! as Map<String, Object?>;
        final result = YorinServerRules.parsePairing(c['input']! as String);
        if (expect_.containsKey('error')) {
          expect(result, isA<PairingInvalid>());
          expect((result as PairingInvalid).error.name, expect_['error']);
          return;
        }
        expect(result, isA<PairingAddress>());
        final address = result as PairingAddress;
        expect(address.baseUrl, expect_['baseUrl']);
        expect(address.token, expect_['token']);
        expect(address.remoteId, expect_['remoteId']);
        if (expect_['serverIdKey'] != null) {
          expect(YorinServerRules.serverIdKey(address.baseUrl), expect_['serverIdKey']);
        }
        if (expect_['serverId'] != null) {
          expect('${YorinServerRules.serverId(address.baseUrl)}', expect_['serverId']);
        }
      });
    }
    for (final c in (fixture['tokens']! as List).cast<Map<String, Object?>>()) {
      test('token: ${c['name']}', () => expect(YorinServerRules.token(c['input']! as String), c['expect']));
    }
  });

  group('urls.json', () {
    for (final c in (readFixtureObject('yorin-server/urls.json')['cases']! as List).cast<Map<String, Object?>>()) {
      test('${c['name']}', () {
        final e = c['expect']! as Map<String, Object?>;
        final urls = ServerUrls(baseUrl: c['baseUrl']! as String, token: c['token']! as String);
        expect(urls.baseUrl, e['baseUrl']);
        expect(urls.serverIdKey, e['serverIdKey']);
        expect('${urls.serverId}', e['serverId']);
        expect(urls.info, e['info']);
        expect(urls.bridgeStatus, e['bridgeStatus']);
        expect(urls.bridgeRepos, e['bridgeRepos']);
        expect(urls.bridgeAddons, e['bridgeAddons']);
        expect(urls.suwayomiBase, e['suwayomiBase']);
        expect(urls.suwayomiGraphql, e['suwayomiGraphql']);
        expect(urls.suwayomiServerIdKey, e['suwayomiServerIdKey']);
        expect('${urls.suwayomiServerId}', e['suwayomiServerId']);
        expect(urls.mihonCall, e['mihonCall']);
        for (final addon in ((e['addons'] as List?) ?? const []).cast<Map<String, Object?>>()) {
          final name = addon['internalName']! as String;
          expect(urls.manifestUrl(name), addon['manifestUrl']);
          expect(urls.addonKey(name), addon['addonKey']);
        }
      });
    }
  });

  group('server-info.json', () {
    for (final c in (readFixtureObject('yorin-server/server-info.json')['cases']! as List).cast<Map<String, Object?>>()) {
      test('${c['name']}', () {
        final e = c['expect']! as Map<String, Object?>;
        final info = YorinServerRules.parseInfo(c['body']! as String);
        if (e['state'] == 'invalid') {
          expect(info, isNull);
          return;
        }
        expect(info, isNotNull);
        expect(info!.needsUpdate, e['state'] == 'updateYorin');
        expect(info.remoteId, e['remoteId']);
        expect(info.name, e['name']);
        expect(info.version, e['version']);
        expect(info.apiVersion, e['apiVersion']);
        final engines = (e['engines']! as List).cast<Map<String, Object?>>();
        expect(info.engines.map((x) => x.id).toList(), engines.map((x) => x['id']).toList());
        for (final (i, engine) in engines.indexed) {
          final got = info.engines[i];
          expect(got.status, engine['status']);
          expect(got.usable, engine['usable']);
          expect(got.extensions, engine['extensions']);
          expect(got.version, engine['version']);
          expect(got.downloadBytes, engine['downloadBytes']);
          expect(got.error, engine['error']);
          expect(got.messageKey, engine['messageKey']);
        }
        if (e['engineLabels'] != null) expect(info.engineLabels, e['engineLabels']);
      });
    }
  });

  group('connection.json', () {
    Answer? answer(Object? json) {
      if (json == null) return null;
      final o = json as Map<String, Object?>;
      if (o['unreachable'] == true || o['status'] == null) return Answer.unreachable;
      return Answer(o['status']! as int, (o['body'] as String?) ?? '');
    }

    final connection = readFixtureObject('yorin-server/connection.json');
    final probes = (connection['probes']! as Map).cast<String, Map<String, Object?>>();
    for (final c in (connection['cases']! as List).cast<Map<String, Object?>>()) {
      test('${c['name']}', () async {
        final e = c['expect']! as Map<String, Object?>;
        final saved = c['saved']! as Map<String, Object?>;
        final info = answer(c['info'])!;
        final state = YorinServerRules.state(
          savedRemoteId: saved['remoteId'] as String?,
          hasToken: saved['hasToken'] == true,
          info: info,
          probe: answer(c['probe']),
        );
        expect(state.name, e['state']);
        expect(state.messageKey, e['messageKey']);
        expect(state.paused, e['paused']);
        // probeEngine and readyEngines describe the whole check (null when no probe was sent, empty unless
        // connected), so they are read through the client with a fake HTTP, as iOS YorinServerClientTests does.
        const base = 'http://10.0.0.5:4610';
        const token = 'WW9yaW5FeGFtcGxlVG9rZW4tbm90LWEtc2VjcmV0ISE';
        final http = _FakeHttp(info: info, fallback: answer(c['probe']) ?? Answer.unreachable);
        final check = await YorinServerClient(http: http).check(
          baseUrl: base,
          token: saved['hasToken'] == true ? token : null,
          savedRemoteId: saved['remoteId'] as String?,
        );
        expect(check.state.name, e['state']);
        expect(check.probeEngine, e['probeEngine']);
        expect(check.readyEngines, e['readyEngines']);
        final engine = e['probeEngine'] as String?;
        if (engine == null) {
          expect(http.sent, hasLength(1));
        } else {
          expect(http.sent, hasLength(2));
          final spec = probes[engine]!;
          final last = http.sent.last;
          expect(last.method, spec['method']);
          expect(last.url.toString(), '$base/$token/${spec['path']}');
          if (spec['body'] != null) expect(utf8.decode(last.body ?? const []), spec['body']);
        }
      });
    }
  });

  group('repo-links.json', () {
    final fixture = readFixtureObject('yorin-server/repo-links.json');
    for (final c in (fixture['links']! as List).cast<Map<String, Object?>>()) {
      test('link: ${c['name']}', () {
        final e = c['expect']! as Map<String, Object?>;
        final link = YorinServerRules.classifyLink(c['input']! as String);
        expect(link.kind.name, e['kind']);
        expect(link.repoUrl, e['repoUrl']);
      });
    }
    for (final c in (fixture['bodies']! as List).cast<Map<String, Object?>>()) {
      test('body: ${c['name']}', () {
        final e = c['expect']! as Map<String, Object?>;
        final link = YorinServerRules.classifyBody(
          url: c['url']! as String,
          body: c['body']! as String,
          pluginList: c['pluginList'] as String?,
        );
        expect(link.kind.name, e['kind']);
        if (e.containsKey('repoUrl')) expect(link.repoUrl, e['repoUrl']);
      });
    }
  });

  // What the server really sends: numeric versions, CloudStream's types, and each add-on's own manifest link (Aniyomi
  // add-ons live under `aniyomi/<pkg>/`, not `x/<name>/`).
  group('bridge lists as the server sends them', () {
    final urls = ServerUrls(baseUrl: 'http://10.0.0.5:4610', token: 'WW9yaW5FeGFtcGxlVG9rZW4tbm90LWEtc2VjcmV0ISE');

    test('repos read numeric versions and types', () async {
      const body = '[{"url":"https://cs.example.org/repo.json","name":"Example","extensions":['
          '{"internalName":"A","name":"A","version":4,"installedVersion":4,"tvTypes":["Anime","OVA"]},'
          '{"internalName":"B","version":2,"installedVersion":null,"tvTypes":["Movie"]}]}]';
      final http = _FakeHttp(info: Answer.unreachable, fallback: const Answer(200, body));
      final repos = await YorinServerClient(http: http).repos(urls);
      final a = repos.single.extensions.first;
      final b = repos.single.extensions.last;
      expect(a.version, '4');
      expect(a.isInstalled, isTrue);
      expect(b.isInstalled, isFalse);
      expect(YorinServerRules.animeKind(a.tvTypes), 'only');
      expect(YorinServerRules.animeKind(b.tvTypes), isNull);
      expect(YorinServerRules.animeKind(const ['Anime', 'Movie']), 'also');
    });

    test('addons keep the server\'s manifest link', () async {
      const body = '[{"internalName":"aniyomi:eu.example","name":"Ex",'
          '"manifestUrl":"http://10.0.0.5:4610/t/aniyomi/eu.example/manifest.json"},{"internalName":"A","name":"A"}]';
      final http = _FakeHttp(info: Answer.unreachable, fallback: const Answer(200, body));
      final list = await YorinServerClient(http: http).addons(urls);
      expect(list.first.manifestUrl, 'http://10.0.0.5:4610/t/aniyomi/eu.example/manifest.json');
      expect(list.last.manifestUrl, isNull);
    });
  });
}

/// Answers `yorin.json` with [info] and every other request (the probe) with [fallback].
class _FakeHttp implements YorinServerHttp {
  _FakeHttp({required this.info, required this.fallback});
  final Answer info;
  final Answer fallback;
  final sent = <SourceHttpRequest>[];

  @override
  Future<Answer> send(SourceHttpRequest request) async {
    sent.add(request);
    return request.url.path == '/yorin.json' ? info : fallback;
  }
}
