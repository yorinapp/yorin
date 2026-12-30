import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/features/sources/sources_logic.dart';
import 'package:yorin/features/stremio/core/local_aniyomi_addons.dart';
import 'package:yorin/features/stremio/data/local_aniyomi_bridge.dart';
import 'package:yorin/sources/mihon/mihon_models.dart';

void main() {
  test('a repository written two ways is one (native SourcesPageModel.key)', () {
    const key = 'https://example.org/repo/index.min.json';
    expect(SourcesLogic.repositoryKey('http://Example.org/repo/index.min.json//'), key);
    expect(SourcesLogic.repositoryKey('  https://example.org/repo/index.min.json '), key);
  });

  test('on-device anime extensions become enabled add-ons at yorin-local manifest URLs', () {
    final ext = MihonInstalledExtension(
      pkgName: 'eu.kanade.tachiyomi.animeextension.all.exampleanime',
      name: 'Aniyomi: Example Anime',
      versionName: '14.3',
      versionCode: 3,
      libVersion: 14,
      lang: 'en',
      family: 'anime',
      sources: const [MihonSourceInfo(id: 45, name: 'Example Anime', lang: 'en', family: 'anime')],
    );
    final refs = localAniyomiAddonRefs([ext]);
    expect(refs.single.manifestUrl, 'yorin-local://aniyomi/eu.kanade.tachiyomi.animeextension.all.exampleanime/manifest.json');
    expect(LocalAniyomiAddons.isLocal(refs.single.manifestUrl), isTrue);
    expect(refs.single.isUsable, isTrue);
    expect(refs.single.manifest.catalogs.map((c) => c.name), ['Example Anime: Popular', 'Example Anime: Search']);
  });
}
