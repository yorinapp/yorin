import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/domain/manga.dart';
import 'package:yorin/sources/mihon/mihon_models.dart';
import 'package:yorin/sources/mihon/mihon_source.dart';
import 'package:yorin/sources/mihon/mihon_sources.dart';
import 'package:yorin_extensions/yorin_extensions.dart';

class FakeHost implements ExtensionHost {
  FakeHost(this.results);

  final Map<String, Object? Function(Map<String, Object?> args)> results;
  final calls = <String>[];

  @override
  Future<Map<String, Object?>> call(String method, Map<String, Object?> args) async {
    calls.add(method);
    final answer = results[method];
    if (answer == null) throw ExtensionHostException('unsupported', method);
    return {'result': answer(args)};
  }

  @override
  Stream<HostEvent> events() => const Stream.empty();
}

const _sources = [
  {'id': '1', 'name': 'Manga One', 'lang': 'en', 'supportsLatest': true, 'family': 'manga'},
  {'id': '2', 'name': 'Anime Two', 'lang': 'en', 'family': 'anime'},
  {'id': '3', 'name': 'Old host', 'lang': 'ja'},
];

ProviderContainer _container(ExtensionHost host, {required bool supported, bool? enabled}) {
  final container = ProviderContainer(
    overrides: [
      extensionHostProvider.overrideWithValue(host),
      mihonSupportedProvider.overrideWithValue(supported),
      if (enabled != null) localExtensionsEnabledProvider.overrideWithValue(enabled),
    ],
  );
  addTearDown(container.dispose);
  return container;
}

void main() {
  test('the switch is on by default on Android and iOS, under the same stored key', () {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    expect(localExtensionsEnabledKey.defaultValue, isTrue);
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    expect(localExtensionsEnabledKey.defaultValue, isTrue);
    expect(localExtensionsEnabledKey.name, 'manga.localExtensions.enabled');
    debugDefaultTargetPlatformOverride = null;
  });

  test('with extensions turned off there are no sources and the host is never asked', () async {
    final host = FakeHost({'sources': (_) => _sources});
    final container = _container(host, supported: true, enabled: false);
    expect(container.read(mihonEnabledProvider), isFalse);
    expect(await container.read(mihonSourceInfosProvider.future), isEmpty);
    expect(host.calls, isEmpty);
  });

  test('off Android there are no Mihon sources and the host is never asked', () async {
    final host = FakeHost({'sources': (_) => _sources});
    final container = _container(host, supported: false);
    expect(await container.read(mihonSourceInfosProvider.future), isEmpty);
    expect(container.read(mihonSourcesProvider), isEmpty);
    expect(host.calls, isEmpty);
  });

  test('on Android the manga sources of the installed extensions become MangaSources', () async {
    final container = _container(FakeHost({'sources': (_) => _sources}), supported: true);
    expect(container.read(mihonSourcesProvider), isEmpty, reason: 'empty until loaded');
    await container.read(mihonSourceInfosProvider.future);
    final sources = container.read(mihonSourcesProvider);
    expect(sources.map((s) => s.name), ['Manga One', 'Old host']);
    expect(sources.first, isA<MihonSource>());
  });

  test('a host that does not run here gives no sources instead of an error', () async {
    final container = _container(FakeHost({}), supported: true);
    expect(await container.read(mihonSourceInfosProvider.future), isEmpty);
  });

  test('installing passes the trust inputs and reloads the sources', () async {
    var installed = false;
    Map<String, Object?>? installArgs;
    final host = FakeHost({
      'sources': (_) => installed ? _sources.take(1).toList() : const [],
      'install': (args) {
        installArgs = args;
        installed = true;
        return {
          'pkgName': 'eu.kanade.tachiyomi.extension.en.one',
          'name': 'Tachiyomi: One',
          'versionName': '1.4.2',
          'versionCode': 2,
          'libVersion': 1.4,
          'lang': 'en',
          'sources': _sources.take(1).toList(),
        };
      },
    });
    final container = _container(host, supported: true);
    expect(await container.read(mihonSourceInfosProvider.future), isEmpty);

    final extension = await container.read(mihonExtensionsProvider).installApk(
      apkUrl: 'https://repo.example/apk/one.apk',
      signingKeys: ['abc'],
      trustedExtensions: {'p:1:sig'},
    );
    expect(installArgs, {
      'apkUrl': 'https://repo.example/apk/one.apk',
      'signingKeys': ['abc'],
      'trustedExtensions': ['p:1:sig'],
      // Native's loader checks the allowed content warnings of an install too.
      'allowedContentWarnings': ['MIXED', 'NSFW', 'SAFE'],
    });
    expect(extension.displayName, 'One');
    expect(extension.sources.single.id, 1);
    expect(await container.read(mihonSourceInfosProvider.future), hasLength(1));
  });

  test('a user install names the installer (native ExtensionInstaller); the silent restore names none', () async {
    final seen = <Map<String, Object?>>[];
    final host = FakeHost({
      'install': (args) {
        seen.add(args);
        return {'pkgName': 'p', 'name': 'Tachiyomi: One', 'versionName': '1', 'versionCode': 1, 'lang': 'en', 'sources': <Object?>[], 'systemInstall': true};
      },
    });
    final extensions = _container(host, supported: true).read(mihonExtensionsProvider);
    final installed = await extensions.installApk(apkUrl: 'https://r/a.apk', pkgName: 'p', installer: 'packageInstaller');
    await extensions.installApk(apkUrl: 'https://r/a.apk', pkgName: 'p');
    expect(seen.first['installer'], 'packageInstaller');
    expect(seen.last.containsKey('installer'), isFalse);
    // Handed to Android: the answer says so, and nothing is flipped to loaded here.
    expect(installed.systemInstall, isTrue);
  });

  test('a repository maps its store and extensions', () async {
    final host = FakeHost({
      'repo': (args) => {
            'store': {'indexUrl': args['url'], 'name': 'Example', 'signingKey': 'abc'},
            'extensions': [
              {
                'name': 'Tachiyomi: One',
                'pkg': 'eu.kanade.tachiyomi.extension.en.one',
                'family': 'manga',
                'apkUrl': 'https://repo.example/apk/one.apk',
                'libVersion': 1.4,
                'versionCode': 2,
                'versionName': '1.4.2',
                'lang': 'en',
                'contentWarning': 'SAFE',
                'sources': <Object?>[],
              },
              {
                'name': 'Old',
                'pkg': 'old',
                'apkUrl': 'https://repo.example/apk/old.apk',
                'libVersion': 1.3,
                'versionCode': 1,
                'versionName': '1.3.1',
                'lang': 'en',
              },
            ],
          },
    });
    final repo = await MihonExtensions(host, onChanged: () {}).repository('https://repo.example/index.min.json');
    expect(repo.signingKey, 'abc');
    expect(repo.extensions.map((e) => (e.displayName, e.isSupportedLib)), [('One', true), ('Old', false)]);
  });

  test("an extension's memo survives the source list being rebuilt by an install", () async {
    final pageArgs = <Map<String, Object?>>[];
    final host = FakeHost({
      'sources': (_) => _sources.take(1).toList(),
      'update': (_) => {
            'manga': {'url': '/m/1', 'title': 'M'},
            'chapters': [
              {'url': '/c/1', 'name': 'One', 'memo': {'token': 't1'}},
            ],
          },
      'pages': (args) {
        pageArgs.add(args);
        return const [];
      },
      'uninstall': (_) => true,
    });
    final container = _container(host, supported: true);
    await container.read(mihonSourceInfosProvider.future);
    final before = container.read(mihonSourcesProvider).single;
    final chapter = (await before.chapters(const SourceManga(url: '/m/1', title: 'M'))).single;

    await container.read(mihonExtensionsProvider).uninstall('other');
    await container.read(mihonSourceInfosProvider.future);
    final after = container.read(mihonSourcesProvider).single;
    expect(identical(before, after), isFalse);
    await after.pages(chapter);
    expect((pageArgs.single['chapter']! as Map)['memo'], {'token': 't1'});
  });

  test('a non-string source id is refused', () {
    expect(() => MihonSourceInfo.fromJson({'id': 1.5, 'name': 'x', 'lang': 'en'}), throwsFormatException);
  });

  _browseReloadTests();
}

/// A host that answers from a mutable list and can say its extensions changed.
class _ChangingHost extends FakeHost {
  _ChangingHost(super.results);

  final changes = StreamController<HostEvent>.broadcast();

  @override
  Stream<HostEvent> events() => changes.stream;
}

void _browseReloadTests() {
  test('Browse gets the sources of an extension the host loaded after the first list, and after each change', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    var listed = <Map<String, Object?>>[_sources.first];
    final host = _ChangingHost({
      'configure': (_) => {'strict': true, 'signingKeys': 0},
      'sources': (_) => listed,
    });
    final container = _container(host, supported: true);
    final seen = <int>[];
    container.listen(mihonSourcesProvider, (_, sources) => seen.add(sources.length), fireImmediately: true);

    await container.read(mihonSourceInfosProvider.future);
    expect(host.calls, ['configure', 'sources'], reason: 'the host is configured before it lists anything');
    expect(container.read(mihonSourcesProvider).map((s) => s.name), ['Manga One']);

    // The host finishes loading (or a trust changes): the app is told and lists again, repeatedly.
    listed = [_sources.first, _sources.last];
    host.changes.add(const HostEvent('extensions', {'change': 'trust'}));
    await Future<void>.delayed(Duration.zero);
    await container.read(mihonSourceInfosProvider.future);
    expect(container.read(mihonSourcesProvider).map((s) => s.name), ['Manga One', 'Old host']);

    listed = [_sources.first];
    host.changes.add(const HostEvent('extensions', {'change': 'removed'}));
    await Future<void>.delayed(Duration.zero);
    await container.read(mihonSourceInfosProvider.future);
    expect(container.read(mihonSourcesProvider).map((s) => s.name), ['Manga One']);
  });
}
