import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/sources/js/js_engine.dart';
import 'package:yorin/sources/media/media_js_context.dart';
import 'package:yorin/sources/media/media_prelude.dart';
import 'package:yorin/features/media_sources/hayase_subtitles.dart';
import 'package:yorin/sources/media/hayase_offers.dart';
import 'package:yorin/sources/media/media_repo.dart';
import 'package:yorin/sources/media/media_source_manager.dart';
import 'package:yorin/sources/media/media_transport.dart';
import 'package:yorin/sources/media/source_shims.dart';

import 'media_test_support.dart';

/// The shared shim fixtures (contracts/fixtures/sources/{sora,hayase}), run in the real media context with the real
/// prelude, the way `contracts/source-shims/test/run.mjs` runs them: the same routes, `before` calls, `equals`,
/// `error.contains` and `requests`.
const _contracts = '../../contracts';

Map<String, Object?> _json(String path) => jsonDecode(File(path).readAsStringSync()) as Map<String, Object?>;

/// Answers only from the case file's routes (anything else is a 404) and records `METHOD url`.
class _RouteTransport implements MediaHttpTransport {
  _RouteTransport(this.spec, this.dir);

  final Map<String, Object?> spec;
  final String dir;
  final requests = <String>[];

  @override
  Future<MediaHttpExchange> send(MediaHttpRequest request) async {
    final url = request.url.split('#').first;
    requests.add('${request.method} $url');
    for (final route in ((spec['routes'] as List?) ?? const []).cast<Map<String, Object?>>()) {
      final target = route['url']! as String;
      final matches = route['match'] == 'prefix' ? url.startsWith(target) : url == target;
      if (!matches || (route['method'] != null && route['method'] != request.method)) continue;
      final body = route['file'] != null
          ? File('$dir/${route['file']}').readAsBytesSync()
          : utf8.encode(route['body'] is String ? route['body']! as String : jsonEncode(route['body'] ?? ''));
      return MediaHttpExchange(
        status: (route['status'] as int?) ?? 200,
        url: url,
        headers: {for (final e in ((route['headers'] as Map?) ?? const {}).entries) '${e.key}': '${e.value}'},
        body: body,
      );
    }
    return MediaHttpExchange(status: 404, url: url, body: utf8.encode('not found'));
  }
}

void main() {
  final engines = FlutterJsEngines();
  final shims = '$_contracts/source-shims';

  group('the bundled shims', () {
    test('match shims.sha256 and are the contract files', () {
      final pins = File('lib/sources/media/resources/shims.sha256').readAsStringSync();
      expect(pins, File('$shims/shims.sha256').readAsStringSync());
      for (final shim in SourceShim.values) {
        final copy = File(shim.asset);
        expect(copy.readAsBytesSync(), File('$shims/${shim.pinPath}').readAsBytesSync(), reason: shim.pinPath);
        shim.verify(copy.readAsStringSync(), pins);
      }
    });

    test('a changed shim is refused', () {
      final pins = File('lib/sources/media/resources/shims.sha256').readAsStringSync();
      expect(() => SourceShim.sora.verify('// changed', pins), throwsStateError);
      expect(() => SourceShim.hayase.verify(File(SourceShim.hayase.asset).readAsStringSync(), ''), throwsStateError);
    });
  });

  group('Sora (contracts/fixtures/sources/sora/cases.json)', () {
    final dir = '$_contracts/fixtures/sources/sora';
    final spec = _json('$dir/cases.json');
    final shim = File(SourceShim.sora.asset).readAsStringSync();
    for (final c in (spec['cases']! as List).cast<Map<String, Object?>>()) {
      test(c['name']! as String, () async {
        final module = (spec['modules']! as Map)[c['module']]! as Map;
        final transport = _RouteTransport(spec, dir);
        final context = MediaJsContext.load(
          engines: engines,
          prelude: preludeText(),
          script: File('$dir/${module['script']}').readAsStringSync(),
          name: 'sora-test',
          sourceId: module['sourceId']! as String,
          settings: ((c['settings'] as Map?) ?? const {}).cast<String, Object?>(),
          transport: transport,
          soraModule: File('$dir/${module['manifest']}').readAsStringSync(),
          shim: shim,
        );
        addTearDown(context.dispose);
        await _check(c, context, transport);
      });
    }
  });

  group('Hayase (contracts/fixtures/sources/hayase/cases.json)', () {
    final dir = '$_contracts/fixtures/sources/hayase';
    final spec = _json('$dir/cases.json');
    final shim = File(SourceShim.hayase.asset).readAsStringSync();
    final manifest = spec['manifest']! as Map<String, Object?>;
    for (final c in (spec['cases']! as List).cast<Map<String, Object?>>()) {
      test(c['name']! as String, () async {
        final transport = _RouteTransport(spec, dir);
        MediaJsContext open({String? entry, String code = ''}) => MediaJsContext.loadHayase(
              engines: engines,
              prelude: preludeText(),
              shim: shim,
              sourceId: (c['sourceId'] as String?) ?? 'hayase.example',
              entry: entry,
              code: code,
              settings: ((c['settings'] as Map?) ?? const {}).cast<String, Object?>(),
              transport: transport,
            );
        if (c['call'] == 'parseManifest') {
          final context = open();
          addTearDown(context.dispose);
          final got = jsonDecode(context.parseHayaseManifest(
            File('$dir/${c['manifest']}').readAsStringSync(),
            c['manifestUrl']! as String,
          ));
          expect(got, (c['expect']! as Map)['equals']);
          return;
        }
        final parser = open();
        final parsed = jsonDecode(parser.parseHayaseManifest(
          File('$dir/${manifest['file']}').readAsStringSync(),
          manifest['url']! as String,
        )) as Map;
        parser.dispose();
        final entry = (parsed['extensions']! as List).cast<Map>().firstWhere((e) => e['id'] == c['extension']);
        final file = (spec['code']! as Map)[c['extension']] as String?;
        final expected = c['expect']! as Map;
        final MediaJsContext context;
        try {
          context = open(entry: jsonEncode(entry), code: file == null ? '' : File('$dir/$file').readAsStringSync());
        } catch (e) {
          // A load that fails is a case of its own (an extension importing other files).
          expect(expected['error'], isNotNull, reason: '$e');
          expect('$e', contains((expected['error']! as Map)['contains'] as String));
          return;
        }
        addTearDown(context.dispose);
        await _check(c, context, transport);
      });
    }
  });

  group('through the manager', () {
    late Directory directory;
    late MediaSourceManager manager;
    final loadedShims = SourceShims(
      sora: File(SourceShim.sora.asset).readAsStringSync(),
      hayase: File(SourceShim.hayase.asset).readAsStringSync(),
    );

    setUp(() {
      directory = Directory.systemTemp.createTempSync('shim-sources');
      manager = MediaSourceManager(
        directory: directory,
        store: InMemoryMediaRepoStore(),
        engines: engines,
        prelude: preludeText(),
        shims: loadedShims,
        transport: _RouteTransport(_json('$_contracts/fixtures/sources/sora/cases.json'), '$_contracts/fixtures/sources/sora'),
      );
    });

    tearDown(() {
      manager.dispose();
      directory.deleteSync(recursive: true);
    });

    test('a Sora module link is a one-source repository that installs, runs and reloads', () async {
      final dir = '$_contracts/fixtures/sources/sora';
      final address = Uri.parse('https://sora.example.test/module.json');
      final index = MediaRepoParser.parse(File('$dir/normal/module.json').readAsBytesSync(), address);
      expect(index.format, MediaRepoFormat.sora);
      final entry = index.entries.single;
      expect(entry.name, 'Example Sora');
      expect(entry.types, ['anime']);
      expect(entry.lang, 'en');
      expect(entry.isVerified, isFalse);
      final installed = await manager.installScript(File('$dir/normal/module.js').readAsBytesSync(), entry);
      expect(installed.description.info.name, 'Example Sora');
      final results = await installed.host.search('example show');
      expect(results.map((r) => r.title), isNotEmpty);
      expect(manager.installedSources().single.id, installed.id);

      await manager.loadInstalled();
      expect(manager.installedSources().single.entry.format, MediaRepoFormat.sora);
      expect(manager.brokenSources(), isEmpty);
    });

    test('a Hayase manifest lists its extensions; a torrent one installs and offers, a Usenet one is refused in words', () async {
      final dir = '$_contracts/fixtures/sources/hayase';
      final spec = _json('$dir/cases.json');
      manager.dispose();
      manager = MediaSourceManager(
        directory: directory,
        store: InMemoryMediaRepoStore(),
        engines: engines,
        prelude: preludeText(),
        shims: loadedShims,
        transport: _RouteTransport(spec, dir),
      );
      final manifest = spec['manifest']! as Map;
      final index = await manager.hayaseIndex(File('$dir/${manifest['file']}').readAsStringSync(), Uri.parse(manifest['url']! as String));
      expect(index.format, MediaRepoFormat.hayase);
      final torrents = index.entries.firstWhere((e) => e.scriptId == 'example-torrents');
      final usenet = index.entries.firstWhere((e) => e.scriptId == 'example-usenet');
      expect(torrents.offerKind, 'torrent');
      expect(torrents.isSupported, isTrue);
      expect(usenet.isSupported, isFalse);
      expect(() => manager.installScript(utf8.encode(''), usenet), throwsA(isA<Object>()));

      final code = File('$dir/example-torrents.js').readAsBytesSync();
      final installed = await manager.installScript(code, torrents);
      // Offers feed the stream lists, not the browsable sources.
      expect(manager.installedSources(), isEmpty);
      expect(manager.offerSources().single.id, installed.id);
      final answer = await HayaseOffers.torrents(
        installed.host,
        const HayaseQuery(anilistId: 1001, titles: ['Example Show'], episode: 3),
      );
      expect(answer.offers, isNotEmpty);
      expect(answer.offers.every((o) => o.infoHash == null || RegExp(r'^[0-9a-f]{40}$').hasMatch(o.infoHash!)), isTrue);

      await manager.uninstall(installed.id);
      expect(manager.offerSources(), isEmpty);
    });

    test('a Hayase subtitle source gives the player external subtitle tracks', () async {
      final dir = '$_contracts/fixtures/sources/hayase';
      final spec = _json('$dir/cases.json');
      manager.dispose();
      manager = MediaSourceManager(
        directory: directory,
        store: InMemoryMediaRepoStore(),
        engines: engines,
        prelude: preludeText(),
        shims: loadedShims,
        transport: _RouteTransport(spec, dir),
      );
      final manifest = spec['manifest']! as Map;
      final index = await manager.hayaseIndex(File('$dir/${manifest['file']}').readAsStringSync(), Uri.parse(manifest['url']! as String));
      final entry = index.entries.firstWhere((e) => e.scriptId == 'example-subtitles');
      expect(entry.offerKind, 'subtitle');
      final installed = await manager.installScript(File('$dir/example-subtitles.js').readAsBytesSync(), entry);
      final tracks = await HayaseSubtitles.tracksOf(
        installed.host,
        const HayaseQuery(anilistId: 1001, titles: ['Example Show'], episode: 3),
      );
      expect(tracks.map((t) => (t.url, t.lang, t.label, t.format)), [
        ('https://subs.example.test/files/example-03.en.ass', 'en', 'Example Subs', 'ass'),
        ('https://subs.example.test/files/example-03.es.srt', 'es', 'Ejemplo', 'srt'),
      ]);
    });
  });

  test('the prelude the shims run on is the pinned one', () {
    expect(
      MediaPrelude.sha256Hex(File('lib/sources/media/resources/media-prelude.js').readAsBytesSync()),
      File('lib/sources/media/resources/media-prelude.sha256').readAsStringSync().trim().split(RegExp(r'\s+')).first,
    );
  });
}

Future<void> _check(Map<String, Object?> c, MediaJsContext context, _RouteTransport transport) async {
  final expected = c['expect']! as Map<String, Object?>;
  Object? value;
  String? error;
  if (c['call'] == 'describe') {
    value = jsonDecode(context.describeJson());
  } else {
    try {
      for (final pre in ((c['before'] as List?) ?? const []).cast<Map<String, Object?>>()) {
        await context.invoke(pre['call']! as String, jsonEncode(pre['args']));
      }
      value = jsonDecode(await context.invoke(c['call']! as String, jsonEncode(c['args'])));
    } catch (e) {
      error = '$e';
    }
  }
  final wanted = expected['error'] as Map?;
  if (wanted != null) {
    expect(error, isNotNull, reason: 'expected an error with "${wanted['contains']}"');
    // The app shows a script's error without its "<source> <method> failed: " lead-in (`mediaErrorFromMessage`).
    final want = wanted['contains']! as String;
    final marker = ' ${c['call']} failed: ';
    expect(error, contains(want.contains(marker) ? want.substring(want.indexOf(marker) + marker.length) : want));
  } else {
    expect(error, isNull);
    if (expected.containsKey('equals')) expect(value, expected['equals']);
  }
  if (expected['requests'] != null) expect(transport.requests, (expected['requests']! as List).cast<String>());
}
