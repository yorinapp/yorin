/// Real network: an anime is asked of Torrentio the way iOS asks it (`MediaPlaybackBuilder.animeIDs`,
/// `docs/stremio-anime.md`): AniList id → Kitsu id through Kitsu's mappings → `series/kitsu:<id>:<episode>`. Frieren
/// (AniList 154587) episode 1 must come back with streams, sorted into Sub/Dub by their release text. This is the path
/// Where to watch's "Add-ons & plugins" row and the player's anime fallback take. Run with
/// `flutter test test/network/torrentio_anime_test.dart`.
@Tags(['network'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/domain/media/media.dart';
import 'package:yorin/features/media_sources/stream_jobs.dart';
import 'package:yorin/features/stremio/core/anime_stremio.dart';
import 'package:yorin/features/stremio/core/stremio_client.dart';
import 'package:yorin/features/stremio/core/stremio_streams.dart' as addon;
import 'package:yorin/features/stremio/data/kitsu_mapping_client.dart';

const _torrentio = 'https://torrentio.strem.fun/manifest.json';

void main() {
  test('Torrentio answers Frieren E1 by its Kitsu id', () async {
    final http = DioMediaHttp();
    final kitsu = await KitsuMappingClient(http: http).entry(anilist: 154587);
    expect(kitsu, isNotNull, reason: "Kitsu maps AniList 154587");
    final bridge = AnimeStremio.ids(known: const AnimeKnownIds(anilist: 154587), kitsu: kitsu);
    final refs = AnimeStremioBridge.videoRefs(bridge.ids, entryEpisode: 1, movie: bridge.movie);
    expect(refs.first.id, 'kitsu:${kitsu!.id}:1');
    expect(refs.first.type, 'series');

    final client = StremioClient(http: http);
    final raw = await client.streams(_torrentio, type: refs.first.type, videoId: refs.first.id);
    final result = AnimeStremio.classified(addon.StremioStreams.map(raw, addonName: 'Torrentio'), title: 'Frieren');
    final adapted = StreamJobs.adapt(result);
    // ignore: avoid_print
    print('Torrentio kitsu:${kitsu.id}:1 → ${raw.length} streams, ${adapted.torrents.length} torrents');
    expect(adapted.torrents, isNotEmpty);
  }, timeout: const Timeout(Duration(seconds: 60)));
}
