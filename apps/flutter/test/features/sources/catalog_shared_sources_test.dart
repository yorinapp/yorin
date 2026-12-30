import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/features/sources/sources_catalog.dart';
import 'package:yorin/sources/novel/novel_providers.dart';
import 'package:yorin/sources/runtime/aix/aix_sources.dart';
import 'package:yorin/sources/js/js_sources_provider.dart';
import 'package:yorin/sources/media/media_providers.dart';
import 'package:yorin/sources/runtime/aix/aix_runtime.dart';

AixListEntry _aix(String id, int version) => AixListEntry(
      info: AixSourceInfo(id: id, name: 'S $id', lang: 'en', version: version),
      packageUrl: Uri.parse('https://example.org/$id.aix'),
    );

final _quiet = [
  jsExtensionsProvider.overrideWith((ref) => const Stream.empty()),
  mediaRepoIndexesProvider.overrideWith((ref) async => []),
  novelRepoIndexesProvider.overrideWith((ref) async => []),
  mihonRepositoriesProvider.overrideWith((ref) async => []),
  mihonInstalledProvider.overrideWith((ref) async => []),
  installedMediaSourcesProvider.overrideWith((ref) => Stream.value(const [])),
  installedMediaOffersProvider.overrideWith((ref) => Stream.value(const [])),
  installedNovelPluginsProvider.overrideWith((ref) => Stream.value(const [])),
  aixInstalledProvider.overrideWith((ref) async => const AixInstalled()),
];

void main() {
  // Desktop 0206d7d2d: a repository lists everything its own index offers, also what another one shares.
  test('two lists sharing sources each list all of them; the unique view keeps the newest', () async {
    final container = ProviderContainer(overrides: [
      ..._quiet,
      aidokuListsProvider.overrideWith((ref) async => [
            RepoIndexLoad('https://a.example.org/index.json', 'A', index: [_aix('one', 3), _aix('two', 1), _aix('three', 1)]),
            RepoIndexLoad('https://b.example.org/index.json', 'B', index: [_aix('one', 5), _aix('two', 1)]),
          ]),
    ]);
    addTearDown(container.dispose);
    await container.read(aidokuListsProvider.future);
    final all = container.read(catalogProvider);
    List<String> of(String repo) => [for (final e in all) if (e.repository.contains(repo)) e.pkg];
    expect(of('a.example'), ['one', 'two', 'three']);
    expect(of('b.example'), ['one', 'two']);

    final unique = container.read(uniqueCatalogProvider);
    expect(unique.map((e) => e.pkg), ['one', 'two', 'three']);
    expect(unique.firstWhere((e) => e.pkg == 'one').repository, contains('b.example'));
    expect(unique.firstWhere((e) => e.pkg == 'two').repository, contains('a.example'), reason: 'a tie keeps the first list');
  });

  test('a repeated id inside one list is listed once', () async {
    final container = ProviderContainer(overrides: [
      ..._quiet,
      aidokuListsProvider.overrideWith((ref) async => [
            RepoIndexLoad('https://a.example.org/index.json', 'A', index: [_aix('one', 1), _aix('one', 2)]),
          ]),
    ]);
    addTearDown(container.dispose);
    await container.read(aidokuListsProvider.future);
    expect(container.read(catalogProvider), hasLength(1));
  });
}
