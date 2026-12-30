/// Play for a Movies & TV title (port of `MediaDetailModel.stremioPlay` in `App/Media/Stremio/StremioDetail.swift`):
/// the player's loader runs on the same live lookup as Where to watch (`StreamLookup`: every add-on, then every
/// plugin). Play starts as soon as a web/debrid stream is there (after a short grace for the others) instead of waiting
/// for the slowest provider. Web streams first (the remembered add-on's first, the plugins' after the add-ons'), then
/// the torrents as offers (`StreamOffers`: TorBox streams for the ones TorBox has cached, else P2P; started only when
/// one plays). `waitAll` waits for the providers still searching and gives every stream, for the player's late list.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/db/media_records.dart';
import '../../domain/media/media.dart' hide PluginStreamOrder, StreamProvider;
import '../../data/settings/settings_providers.dart' show settingsStoreProvider;
import '../media_providers/core/stremio_streams.dart';
import '../media_show/detail/anilist_title.dart' show AniListTitle;
import '../media_providers/nuvio_plugins.dart';
import '../media_providers/providers.dart';
import '../media_providers/torrent/torrent_streaming.dart' show SeasonEpisode;
import '../stremio/core/stremio_models.dart' show StremioRef;
import '../stremio/data/stremio_detail.dart';
import '../stremio/data/stremio_hub.dart';
import 'engine_title_ids.dart';
import 'stream_jobs.dart';
import 'stream_lookup.dart';

/// Season and episode of an IMDb series id (`tt…:1:5`), for season packs; null otherwise (iOS
/// `MediaDetailModel.episode(of:)`).
SeasonEpisode? stremioEpisodeOf(StremioRef ref) {
  final parts = ref.id.split(':');
  if (ref.type != 'series' || parts.length < 3 || !parts.first.startsWith('tt')) return null;
  final season = int.tryParse(parts[parts.length - 2]);
  final number = int.tryParse(parts[parts.length - 1]);
  if (season == null || number == null || number < 1) return null;
  return (season: season, number: number);
}

/// The CloudStream extension [entryUrl] was switched to ("Watching from"), null when none.
String? chosenExtensionKey(Ref ref, String entryUrl) {
  final key = ref.read(settingsStoreProvider).value?.get(AniListTitle.watchExtensionKey(entryUrl));
  return key == null || key.isEmpty ? null : key;
}

/// The add-on and plugin jobs for one Stremio episode (the same as Where to watch's).
Future<List<StreamProviderJob>> stremioPlayJobs(Ref ref, StremioRef stremioRef, {required MediaRecord media}) async {
  final hub = ref.read(stremioHubProvider.notifier);
  final ids = ref.read(externalIdStoreProvider);
  final parts = stremioRef.id.split(':');
  final season = stremioRef.type == 'series' && parts.length >= 3 ? int.tryParse(parts[parts.length - 2]) : null;
  final number = stremioRef.type == 'series' && parts.length >= 3 ? double.tryParse(parts.last) : null;
  final asking = await EngineTitleIds.askIds(
    http: ref.read(stremioHttpProvider),
    ids: ids,
    mediaId: media.id,
    ref: stremioRef,
    titleKey: media.url,
    name: media.title,
    year: media.year,
    season: season,
    number: number ?? 1,
  );
  final addons = await stremioProviderJobs(
    hub,
    stremioRef,
    chosenKey: chosenExtensionKey(ref, media.url),
    shared: asking.shared,
  );
  NuvioPlugins? plugins;
  try {
    plugins = await ref.read(nuvioPluginsProvider.future);
  } catch (_) {
    plugins = null;
  }
  final pluginRef = asking.shared ?? stremioRef;
  return StreamJobs.stremio(
    addons: addons,
    plugins: plugins,
    type: stremioRef.type,
    pluginRequest: () async => plugins?.request(
      ids: ids,
      mediaId: media.id,
      cinemetaTmdb: asking.tmdb,
      stremioType: pluginRef.type,
      videoId: pluginRef.id,
      season: season,
      number: number ?? 1,
    ),
  );
}

/// The streams Play hands the player for [episodeUrl] of [media].
Future<List<MediaStream>> stremioPlayStreams(
  Ref ref, {
  required MediaRecord media,
  required String episodeUrl,
  required bool waitAll,
  required bool prefersRemembered,
}) async {
  final stremioRef = StremioRef.parse(episodeUrl);
  if (stremioRef == null) return const [];
  final live = await StreamLookup.shared(
    key: stremioLookupKey(media.url, stremioRef),
    jobs: () => stremioPlayJobs(ref, stremioRef, media: media),
  );
  if (waitAll) {
    await live.finished();
  } else {
    await live.firstPlayable();
  }
  final result = live.result;
  var list = PluginStreamOrder.pluginsLast(result.streams, plugins: live.pluginNames);
  if (prefersRemembered) {
    final remembered = await ref.read(stremioHubProvider.notifier).rememberedAddon(media.url);
    if (remembered != null) {
      list = [...list.where((s) => s.label == remembered), ...list.where((s) => s.label != remembered)];
    }
  }
  if (result.torrents.isEmpty) return list;
  final offers = await ref.read(streamOffersProvider.future);
  return [...list, ...await offers.offers(result.torrents, episode: stremioEpisodeOf(stremioRef))];
}
