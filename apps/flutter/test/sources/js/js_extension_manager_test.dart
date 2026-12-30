// Repository index, install (download + SHA-256 check), reload from disk and uninstall, against a local shelf server
// serving the fixture repository, with the real engine.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shelf/shelf.dart';
import 'package:yorin/sources/js/js_engine.dart';
import 'package:yorin/sources/js/js_extension_manager.dart';
import 'package:yorin/sources/js/js_models.dart';
import 'package:yorin/sources/js/js_preferences.dart';
import 'package:yorin/sources/js/js_runtime.dart';
import 'package:yorin/sources/js/js_transport.dart';
import 'package:yorin/sources/js/network_guard.dart';

import 'js_test_support.dart';

void main() {
  final engines = FlutterJsEngines();
  final script = File('${jsFixtures.path}/en.testsource/extension.js').readAsBytesSync();
  late HttpServer server;
  late String repository;
  late Directory directory;
  var tamper = false;
  var indexJson = File('${jsFixtures.path}/index.json').readAsStringSync();

  JsExtensionManager manager() => JsExtensionManager(
        directory: directory,
        repoTransport: DioJsTransport(guard: NetworkGuard.none),
        environment: JsEnvironment(
          engines: engines,
          transport: DioJsTransport(),
          preferences: (_) => MemoryJsPreferenceStore(),
        ),
      );

  setUp(() async {
    tamper = false;
    indexJson = File('${jsFixtures.path}/index.json').readAsStringSync();
    directory = await Directory.systemTemp.createTemp('js-extensions');
    server = await serve((request) => switch (request.url.path) {
          'repo/index.json' => Response.ok(indexJson),
          'repo/en.testsource.js' => Response.ok(tamper ? [...script, 0x20] : script),
          'repo/icon/en.testsource.png' => Response.ok([0x89, 0x50, 0x4e, 0x47]),
          _ => Response.notFound(''),
        });
    repository = 'http://127.0.0.1:${server.port}/repo/index.json';
  });

  tearDown(() async {
    await server.close(force: true);
    await directory.delete(recursive: true);
  });

  test('adds a repository, lists its extensions and saves the list', () async {
    final extensions = manager();
    await extensions.load();
    await extensions.addRepository(repository);
    expect(extensions.state.repositories, [repository]);
    expect(extensions.state.available.single.pkg, 'en.testsource');
    final reloaded = manager();
    await reloaded.load();
    expect(reloaded.state.repositories, [repository]);
  });

  test('a URL that is not an index is refused', () async {
    final extensions = manager();
    await extensions.load();
    await expectLater(extensions.addRepository('not a url'), throwsArgumentError);
    await expectLater(extensions.addRepository(repository.replaceFirst('index.json', 'nothing.json')), throwsException);
    expect(extensions.state.repositories, isEmpty);
  });

  test('installs a verified script, loads its sources and survives a restart', () async {
    final extensions = manager();
    await extensions.load();
    await extensions.addRepository(repository);
    await extensions.install(extensions.state.available.single);
    final installed = extensions.state.installed['en.testsource']!;
    expect(installed.sources.single.id, 2128163661150998060);
    expect(installed.icon, isNotNull);
    expect(File('${directory.path}/en.testsource/extension.js').readAsBytesSync(), script);
    expect(extensions.state.sources.single.name, 'Test Source');
    await extensions.dispose();

    final restarted = manager();
    await restarted.load();
    expect(restarted.state.loaded, isTrue);
    expect(restarted.state.sources.single.id, 2128163661150998060);
    expect(restarted.state.installed['en.testsource']!.repository, repository);
    await restarted.uninstall('en.testsource');
    expect(restarted.state.installed, isEmpty);
    expect(Directory('${directory.path}/en.testsource').existsSync(), isFalse);
    await restarted.dispose();
  });

  test('a script that does not match the index hash is not installed', () async {
    tamper = true;
    final extensions = manager();
    await extensions.load();
    await extensions.addRepository(repository);
    await expectLater(
      extensions.install(extensions.state.available.single),
      throwsA(isA<StateError>().having((e) => e.message, 'message', contains('does not match'))),
    );
    expect(extensions.state.installed, isEmpty);
    expect(Directory('${directory.path}/en.testsource').existsSync(), isFalse);
  });

  test('an extension for a newer host API is refused before download', () async {
    final entry = (jsonDecode(indexJson) as List).single as Map<String, Object?>;
    final future = JsExtensionInfo.fromJson({...entry, 'api': jsHostApiLevel + 1});
    await expectLater(manager().install(future), throwsA(isA<JsUnsupportedApiException>()));
  });

  test('a broken installed extension is listed, not thrown', () async {
    final folder = Directory('${directory.path}/en.broken')..createSync(recursive: true);
    File('${folder.path}/extension.json').writeAsStringSync('{}');
    final extensions = manager();
    await extensions.load();
    expect(extensions.state.broken.keys, ['en.broken']);
    expect(extensions.state.installed, isEmpty);
  });

  test('a package name that leaves the extensions folder is refused', () async {
    final entry = (jsonDecode(indexJson) as List).single as Map<String, Object?>;
    final extensions = manager();
    await extensions.load();
    final outside = Directory('${directory.path}/../keep-${directory.path.hashCode}')..createSync();
    addTearDown(() => outside.deleteSync(recursive: true));
    await expectLater(
      extensions.install(JsExtensionInfo.fromJson({...entry, 'pkg': '../keep-${directory.path.hashCode}'})),
      throwsArgumentError,
    );
    await expectLater(extensions.uninstall('../keep-${directory.path.hashCode}'), throwsArgumentError);
    expect(outside.existsSync(), isTrue);
    expect(JsExtensionManager.isSafePackageName('en.testsource'), isTrue);
    expect(JsExtensionManager.isSafePackageName('.hidden'), isFalse);
    expect(JsExtensionManager.isSafePackageName('a/b'), isFalse);
  });

  test('icon URL of a listed extension comes from its repository', () async {
    final extensions = manager();
    await extensions.load();
    await extensions.addRepository(repository);
    final info = extensions.state.available.single;
    expect(extensions.iconUrl(info).toString(), repository.replaceFirst('index.json', 'icon/en.testsource.png'));
    await extensions.removeRepository(repository);
    expect(extensions.iconUrl(info), isNull);
  });

  test('index icon URL falls back to the pipeline path', () {
    final entry = (jsonDecode(indexJson) as List).single as Map<String, Object?>;
    final info = JsExtensionInfo.fromJson({...entry}..remove('icon'));
    expect(info.iconUrl(Uri.parse('https://repo.test/x/index.json')).toString(), 'https://repo.test/x/icon/en.testsource.png');
    expect(info.toJson()['sources'], entry['sources']);
  });

  // iOS `ExtensionManager.refreshIcons` (ExtensionIcons.refreshOnce on Browse).
  test('refreshAllIcons saves a missing icon without an update, once', () async {
    final extensions = manager();
    await extensions.load();
    await extensions.addRepository(repository);
    await extensions.install(extensions.state.available.single);
    await extensions.dispose();
    // Installed before the repository published icons: none on disk.
    File('${directory.path}/en.testsource/icon.png').deleteSync();

    final restarted = manager();
    await restarted.load();
    expect(restarted.state.installed['en.testsource']!.icon, isNull);
    expect(await restarted.refreshAllIcons(), isTrue);
    final icon = restarted.state.installed['en.testsource']!.icon;
    expect(icon, isNotNull);
    expect(icon!.readAsBytesSync(), [0x89, 0x50, 0x4e, 0x47]);
    expect(restarted.state.sources.single.name, 'Test Source');
    // Already saved: nothing to do.
    expect(await restarted.refreshAllIcons(), isFalse);
    await restarted.dispose();
  });
}
