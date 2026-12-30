// Port of MediaCoreTests/StremioAnimeKindTests.swift.
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/db/media_records.dart';
import 'package:yorin/data/db/migrations.dart';
import 'package:yorin/data/db/repositories/media_repository.dart';
import 'package:yorin/data/db/yorin_database.dart';
import 'package:yorin/features/stremio/core/stremio_anime_kind.dart';
import 'package:yorin/features/stremio/core/stremio_client.dart';
import 'package:yorin/features/stremio/core/stremio_models.dart';
import 'package:yorin/features/stremio/data/stremio_entry_store.dart';
import 'package:yorin/features/stremio/data/stremio_hub.dart';

void main() {
  test('an extension with only anime types', () {
    expect(StremioAnimeKind.isAnime(id: 'tt1', genres: const [], extensionTypes: const ['Anime', 'animemovie', 'OVA']), isTrue);
  });

  test('a mixed extension decides nothing', () {
    expect(StremioAnimeKind.isAnime(id: 'tt1', genres: const [], extensionTypes: const ['Anime', 'TvSeries']), isFalse);
    expect(StremioAnimeKind.isAnime(id: 'tt1', genres: const [], extensionTypes: const []), isFalse);
    expect(StremioAnimeKind.isAnime(id: 'tt1', genres: const []), isFalse);
  });

  test('id prefixes', () {
    for (final id in ['kitsu:1', 'mal:5', 'anilist:9', 'AniDB:3']) {
      expect(StremioAnimeKind.isAnime(id: id, genres: const []), isTrue, reason: id);
    }
    expect(StremioAnimeKind.isAnime(id: 'tt0944947', genres: const ['Drama']), isFalse);
  });

  test('genre', () {
    expect(StremioAnimeKind.isAnime(id: 'tt1', genres: const ['Action', 'anime']), isTrue);
    expect(StremioAnimeKind.isAnime(id: 'tt1', genres: const ['Animation']), isFalse);
  });

  group('store and message', storeAndMessageTests);
}

// The show page and the library use it (iOS `StremioEntryStore.store`, `StremioHub.metaAnswer`).
void storeAndMessageTests() {
  late YorinDatabase db;
  late MediaRepository repo;
  setUp(() {
    db = YorinDatabase.openInMemory(loadMigrationsFromDirectory(migrationAssetDir));
    repo = MediaRepository(db);
  });
  tearDown(() => db.close());

  test('an anime from an add-on saves as anime; a series stays TV', () {
    const kitsu = StremioMeta(id: 'kitsu:1', type: 'series', name: 'Frieren');
    expect(StremioEntryStore.store(repo, kitsu, url: 'series/kitsu:1').media.kind, MediaKind.anime);
    const cs = StremioMeta(id: 'cs3:Ext:1', type: 'series', name: 'Show');
    expect(
      StremioEntryStore.store(repo, cs, url: 'series/cs3:Ext:1', extensionTypes: const ['Anime', 'OVA']).media.kind,
      MediaKind.anime,
    );
    const drama = StremioMeta(id: 'cs3:Ext:2', type: 'series', name: 'Drama');
    expect(
      StremioEntryStore.store(repo, drama, url: 'series/cs3:Ext:2', extensionTypes: const ['Anime', 'TvSeries']).media.kind,
      MediaKind.tv,
    );
  });

  test('a failed add-on is named with the reason', () {
    expect(
      StremioHubNotifier.metaFailureText('Example', const StremioHttpError(500)),
      "Example couldn't open this title (HTTP 500). The add-on or its site may not work right now.",
    );
  });
}
