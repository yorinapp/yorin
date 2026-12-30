import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/sources/js/js_engine.dart';
import 'package:yorin/sources/media/media_errors.dart';
import 'package:yorin/sources/media/media_repo.dart';
import 'package:yorin/sources/media/media_source_manager.dart';

import 'media_test_support.dart';

void main() {
  final engines = FlutterJsEngines();
  final repository = Uri.parse('https://repo.example.test/media/media.json');
  final index = MediaRepoParser.parse(File('$mediaFixtures/scripts/media.json').readAsBytesSync(), repository);
  final script = File('$mediaFixtures/scripts/en.testmedia.js').readAsBytesSync();

  late Directory directory;
  late MediaSourceManager manager;

  setUp(() {
    directory = Directory.systemTemp.createTempSync('media-sources');
    manager = MediaSourceManager(
      directory: directory,
      store: InMemoryMediaRepoStore(),
      engines: engines,
      prelude: preludeText(),
      transport: FixtureMediaTransport('testmedia'),
    );
  });

  tearDown(() {
    manager.dispose();
    directory.deleteSync(recursive: true);
  });

  test('media.json parses as our format with a stable id', () {
    expect(index.format, MediaRepoFormat.shiori);
    final entry = index.entries.single;
    expect(entry.name, 'Test Media');
    expect(entry.scriptUrl, Uri.parse('https://repo.example.test/media/en.testmedia.js'));
    expect(entry.id, mediaSourceId('$repository', 'testmedia'));
    expect(entry.isSupported, isTrue);
  });

  test('installs a script whose hash matches, and reloads it from disk', () async {
    final installed = await manager.installScript(script, index.entries.single);
    expect(installed.description.info.name, 'Test Media');
    expect(File('${directory.path}/${installed.id}/source.js').existsSync(), isTrue);
    final manifest = jsonDecode(File('${directory.path}/${installed.id}/source.json').readAsStringSync()) as Map;
    expect(manifest['sha256'], index.entries.single.sha256);

    await manager.loadInstalled();
    expect(manager.installedSources().single.id, installed.id);
    expect(manager.brokenSources(), isEmpty);
  });

  test('refuses a script whose hash differs', () async {
    expect(
      manager.installScript(utf8.encode('// changed'), index.entries.single),
      throwsA(isA<MediaRuntimeException>().having((e) => e.failure, 'failure', MediaRuntimeFailure.integrity)),
    );
  });

  test('a changed file on disk is reported broken', () async {
    final installed = await manager.installScript(script, index.entries.single);
    File('${directory.path}/${installed.id}/source.js').writeAsStringSync('// tampered');
    await manager.loadInstalled();
    expect(manager.installedSources(), isEmpty);
    expect(manager.brokenSources().single.id, installed.id);
  });

  test('settings are stored and handed to the script; uninstall clears them', () async {
    final installed = await manager.installScript(script, index.entries.single);
    await manager.setSetting('https://mirror.media.example.test', key: 'baseUrl', id: installed.id);
    expect((await manager.settingValues(installed.id))['baseUrl'], 'https://mirror.media.example.test');
    await manager.uninstall(installed.id);
    expect(manager.installedSources(), isEmpty);
    expect(Directory('${directory.path}/${installed.id}').existsSync(), isFalse);
  });

  test('versions compare semantically', () {
    expect(SemanticVersion('1.10.0').compareTo(SemanticVersion('1.9.9')), greaterThan(0));
    expect(SemanticVersion('1.0').compareTo(SemanticVersion('1.0.0')), 0);
  });

  test('cache busting keeps the query', () {
    expect(
      MediaSourceManager.cacheBusting(Uri.parse('https://x.test/a.json?b=1'), 'abc').toString(),
      'https://x.test/a.json?b=1&v=abc',
    );
  });
}
