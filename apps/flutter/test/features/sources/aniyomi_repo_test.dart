// Adding an Aniyomi (or Mihon) extension repository on Android: the folder, `index.min.json` and `repo.json` links all
// reach the device host as the address it reads, the sources page detects a folder link, and a failure says why.
// The fixtures are trimmed copies of real indexes (test/fixtures/aniyomi_repo).
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/settings/settings_backend.dart';
import 'package:yorin/data/settings/settings_providers.dart';
import 'package:yorin/data/settings/settings_store.dart';
import 'package:yorin/features/sources/add_link_detection.dart';
import 'package:yorin/features/sources/repositories.dart';
import 'package:yorin/features/sources/source_links.dart';
import 'package:yorin/features/sources/sources_catalog.dart';
import 'package:yorin/l10n/l10n.dart';
import 'package:yorin/sources/mihon/mihon_sources.dart';
import 'package:yorin_extensions/yorin_extensions.dart';

String _fixture(String name) => File('test/fixtures/aniyomi_repo/$name').readAsStringSync();

/// A host whose `repo` answers like Kotlin's reader for the fixtures, or throws [failure].
class _Host implements ExtensionHost {
  _Host({this.failure});
  final ExtensionHostException? failure;
  final asked = <String>[];

  @override
  Future<Map<String, Object?>> call(String method, Map<String, Object?> args) async {
    if (method != 'repo') return {'result': null};
    asked.add(args['url']! as String);
    if (failure != null) throw failure!;
    final meta = (jsonDecode(_fixture('repo.json')) as Map)['meta'] as Map;
    final list = jsonDecode(_fixture('index.min.json')) as List;
    return {
      'result': {
        'store': {'indexUrl': args['url'], 'name': meta['name'], 'signingKey': meta['signingKeyFingerprint']},
        'extensions': [
          for (final e in list.cast<Map>())
            {
              'name': (e['name'] as String).replaceFirst('Aniyomi: ', ''),
              'pkg': e['pkg'],
              'family': 'anime',
              'apkUrl': 'https://x/apk/${e['apk']}',
              'iconUrl': '',
              'libVersion': 16.0,
              'versionCode': e['code'],
              'versionName': e['version'],
              'lang': e['lang'],
              'contentWarning': 'SAFE',
              'sources': const <Object?>[],
            },
        ],
      },
    };
  }

  @override
  Stream<HostEvent> events() => const Stream.empty();
}

ProviderContainer _container(_Host host) {
  final container = ProviderContainer(overrides: [
    extensionHostProvider.overrideWithValue(host),
    settingsStoreProvider.overrideWithValue(AsyncData(SettingsStore(MemorySettingsBackend()))),
  ]);
  addTearDown(container.dispose);
  return container;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('DeviceRepositoryLink.normalise', () {
    test('a folder names its index.min.json, with or without the slash', () {
      expect(DeviceRepositoryLink.normalise('https://example.github.io/aniyomi-extensions/repo'),
          'https://example.github.io/aniyomi-extensions/repo/index.min.json');
      expect(DeviceRepositoryLink.normalise(' https://raw.githubusercontent.com/o/anime-repo/repo/ '),
          'https://raw.githubusercontent.com/o/anime-repo/repo/index.min.json');
      expect(DeviceRepositoryLink.normalise('https://example.org'), 'https://example.org/index.min.json');
    });

    test('index.min.json, repo.json and index.pb stay as they are', () {
      for (final link in [
        'https://raw.githubusercontent.com/o/r/repo/index.min.json',
        'https://raw.githubusercontent.com/o/r/repo/repo.json',
        'https://example.org/index.pb',
      ]) {
        expect(DeviceRepositoryLink.normalise(link), link);
      }
    });

    test('an add-repo link is unwrapped', () {
      expect(DeviceRepositoryLink.normalise('aniyomi://add-repo?url=https%3A%2F%2Fexample.org%2Fanime%2Frepo'),
          'https://example.org/anime/repo/index.min.json');
    });
  });

  group('adding an Aniyomi repository on Android', () {
    setUp(() => debugDefaultTargetPlatformOverride = TargetPlatform.android);
    tearDown(() => debugDefaultTargetPlatformOverride = null);

    for (final (label, link, asked) in [
      ('its folder', 'https://raw.githubusercontent.com/yuzono/anime-repo/repo', 'https://raw.githubusercontent.com/yuzono/anime-repo/repo/index.min.json'),
      ('its index.min.json', 'https://raw.githubusercontent.com/yuzono/anime-repo/repo/index.min.json', 'https://raw.githubusercontent.com/yuzono/anime-repo/repo/index.min.json'),
      ('its repo.json', 'https://raw.githubusercontent.com/yuzono/anime-repo/repo/repo.json', 'https://raw.githubusercontent.com/yuzono/anime-repo/repo/repo.json'),
    ]) {
      test('$label is read as $asked, kept once, and lists the anime extensions', () async {
        final host = _Host();
        final container = _container(host);
        final repo = await container.read(sourceRepositoriesProvider).addDeviceRepository(link);
        expect(host.asked, [asked]);
        expect(repo.name, 'Yūzōnō');
        expect(repo.extensions, hasLength(3));
        expect(repo.extensions.every((e) => e.isAnime), isTrue);
        expect(container.read(mihonRepoUrlsProvider), [asked]);
        await container.read(sourceRepositoriesProvider).addDeviceRepository(link);
        expect(container.read(mihonRepoUrlsProvider), [asked]);
      });
    }

    test('the fixtures are what the sources page takes for an APK repository, not an iOS-only kind', () {
      final index = _fixture('index.min.json');
      expect(SourceLinks.detectLink('https://raw.githubusercontent.com/yuzono/anime-repo/repo/index.min.json', fetched: index),
          SourceLinkKind.unsupported);
      expect(SourceLinks.detectLink('https://raw.githubusercontent.com/yuzono/anime-repo/repo/repo.json', fetched: _fixture('repo.json')),
          SourceLinkKind.unsupported);
      expect(SourceLinks.detectLink('https://raw.githubusercontent.com/aniyomiorg/aniyomi-extensions/repo/index.min.json',
          fetched: _fixture('official-index.min.json')), SourceLinkKind.unsupported);
    });

    test('a folder link is detected from the index.min.json inside it', () async {
      final folder = 'https://example.github.io/anime-repo/repo';
      final seen = <String>[];
      final detector = AddLinkDetector(
        fetchText: (url) async {
          seen.add(url.toString());
          return url.toString() == '$folder/index.min.json' ? _fixture('index.min.json') : null;
        },
        looksLikeIndex: (_) async => false,
      );
      final found = await detector.detect(folder);
      expect(found.kind, SourceLinkKind.unsupported);
      expect(found.target, Uri.parse('$folder/index.min.json'));
    });

    test('a failure is the host reason, never the iPhone text', () async {
      final container = _container(_Host(failure: const ExtensionHostException('http', 'HTTP 404 for https://example.org/repo.json')));
      Object? caught;
      try {
        await container.read(sourceRepositoriesProvider).addDeviceRepository('https://example.org/anime');
      } catch (e) {
        caught = e;
      }
      final text = currentL10n().browseCouldNotReadRepo(installErrorText(caught!));
      expect(text, "Couldn't read that repository: HTTP 404 for https://example.org/repo.json");
      for (final ios in [currentL10n().browseRepoMihonUnusable, currentL10n().browseRepoAniyomiUnusable]) {
        expect(text, isNot(contains(ios)));
      }
      expect(text, isNot(contains('Suwayomi')));
    });
  });
}
