// A Yorin server's CloudStream extensions as add-ons: installed through the add-on store, answering their own ids
// whatever type a title loads as, and listed under Anime when their CloudStream types are anime.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/features/servers/server_records.dart';
import 'package:yorin/features/servers/yorin_server_addons.dart';
import 'package:yorin/features/servers/yorin_server_hub.dart';
import 'package:yorin/features/stremio/core/stremio_manifest.dart';

void main() {
  test('a server add-on answers its own ids for any type, other ids by its types', () {
    final manifest = StremioManifest.parseText(
      '{"id":"app.yorin.cloudstream.Example","name":"Example","resources":["catalog","meta","stream","subtitles"],'
      '"types":["movie"],"idPrefixes":["cs3:Example:"]}',
    )!;
    // Listed as a movie, loaded as a series: its streams are still asked for.
    expect(manifest.answers(resource: 'stream', type: 'series', id: 'cs3:Example:abc'), isTrue);
    expect(manifest.answers(resource: 'meta', type: 'series', id: 'cs3:Example:abc'), isTrue);
    expect(manifest.answers(resource: 'stream', type: 'movie', id: 'cs3:Other:abc'), isFalse);
    expect(manifest.answers(resource: 'stream', type: 'series', id: 'tt1'), isFalse);
    expect(StremioManifest.isServerPrefix('cs3:Example:'), isTrue);
    expect(StremioManifest.isServerPrefix('aniyomi:eu.example:'), isTrue);
    expect(StremioManifest.isServerPrefix('cs3'), isFalse);
    expect(StremioManifest.isServerPrefix('tt'), isFalse);
  });

  test('the app hands the server extensions to the add-on store', () {
    final container = ProviderContainer(overrides: yorinServerAddonOverrides);
    addTearDown(container.dispose);
    // Without this sink the extensions were installed on the server but never became add-ons.
    expect(container.read(managedAddonSinkProvider), isA<StremioManagedAddons>());
    expect(ProviderContainer().read(managedAddonSinkProvider), isA<NoManagedAddons>());
  });

  test('a record keeps which add-ons are anime', () {
    const url = 'http://10.0.0.5:4610/t/x/AnimeExt/manifest.json';
    final record = YorinServerRecord(
      serverId: 7,
      name: 'Home',
      url: 'http://10.0.0.5:4610',
      addedAt: 1,
      state: 'ok',
      animeAddons: const {url: 'only'},
    );
    final back = YorinServerRecord.fromJson(record.toJson())!;
    expect(back.animeAddons, {url: 'only'});
    // Records saved before the field still read.
    final old = Map<String, Object?>.of(record.toJson())..remove('animeAddons');
    expect(YorinServerRecord.fromJson(old)!.animeAddons, isEmpty);
  });
}
