/// Anime episodes from the Stremio add-ons that answer anime ids (port of `MediaPlaybackBuilder.animeAddonStreams` and
/// `animeIDs` in `App/MediaDownloads/MediaPlaybackOffline.swift`, `docs/stremio-anime.md`): the Kitsu id from Kitsu's
/// mappings (else the stored or ani.zip one), IMDb + TVDB numbering from ani.zip, each add-on asked for the id it
/// takes (a title with no ids is identified through AniList by its name first, `animeLookupIds`); streams get Sub/Dub
/// from their release text. Their torrents join as offers (TorBox or P2P, started only when one plays). Nothing is
/// looked up when no add-on answers anime ids.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/db/media_records.dart';
import '../../domain/media/media.dart' hide StreamProvider;
import '../../player/playback_session.dart' show PlayerEpisode;
import '../media_providers/providers.dart';
import '../stremio/core/anime_stremio.dart';
import '../stremio/data/stremio_hub.dart';
import 'anime_where_to_watch.dart';
import 'stream_jobs.dart';

Future<List<MediaStream>> animeAddonPlayStreams(
  Ref ref, {
  required MediaRecord media,
  required PlayerEpisode episode,
  required bool movie,
  StreamKind? asked,
  int? anilistId,
}) async {
  final hub = ref.read(stremioHubProvider.notifier);
  await hub.start();
  if (hub.animeRefs.isEmpty) return const [];
  // The AniList-backed page knows its AniList id from its url; any other title from its stored ids, or AniList
  // identifies it by its name first (a source's own entry with no ids).
  final ids = await animeLookupIds(
    ref.read,
    mediaId: media.id,
    number: episode.number,
    movie: movie,
    anilistId: anilistId,
    title: media.title,
  );
  if (ids == null || ids.refs.isEmpty) return const [];
  final result = AnimeStremio.classified(await hub.bridgeStreams(ids.refs), title: media.title, asked: asked);
  final adapted = StreamJobs.adapt(result);
  if (adapted.torrents.isEmpty) return adapted.streams;
  final offers = await ref.read(streamOffersProvider.future);
  return [...adapted.streams, ...await offers.offers(adapted.torrents)];
}
