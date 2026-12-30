/// The providers of a title's live stream list (port of `App/Media/Stremio/StreamJobs.swift`): every stream add-on that
/// answers the id, then every plugin (Nuvio, SkyStream) with the TMDB id looked up once for all of them.
///
/// The add-on side is the Stremio feature's (`features/stremio`): its jobs and results are adapted here to the types the
/// picker and the torrent/TorBox code use (`media_providers/core`).
library;

import '../media_providers/core/nuvio_manifest.dart';
import '../media_providers/core/skystream.dart';
import '../media_providers/core/stremio_streams.dart';
import '../media_providers/core/torrent_models.dart';
import '../media_providers/nuvio_plugins.dart';
import '../stremio/core/stremio_streams.dart' as addon;
import '../stremio/core/stremio_torrents.dart' as addon_torrents;
import '../stremio/data/stremio_detail.dart' show StremioProviderJob;
import '../../sources/media/hayase_offers.dart';
import '../../sources/media/media_source_host.dart';
import 'stream_lookup.dart';
import '../../l10n/l10n.dart';

abstract final class StreamJobs {
  /// An add-on feature result as the picker's result type.
  static StremioStreamResult adapt(addon.StremioStreamResult result) => StremioStreamResult(
    playable: [
      for (final p in result.playable)
        StremioPlayable(
          stream: p.stream,
          bingeGroup: p.bingeGroup,
          filename: p.filename,
          videoSize: p.videoSize,
          videoHash: p.videoHash,
          detail: p.detail,
          detailLine: p.detailLine,
        ),
    ],
    trailers: [for (final l in result.trailers) StremioLink(title: l.title, url: l.url, addonName: l.addonName)],
    externalLinks: [for (final l in result.externalLinks) StremioLink(title: l.title, url: l.url, addonName: l.addonName)],
    hiddenTorrents: result.hiddenTorrents,
    torrents: [for (final t in result.torrents) _torrent(t)],
    problems: List.of(result.problems),
  );

  static StremioTorrent _torrent(addon_torrents.StremioTorrent t) => StremioTorrent(
    infoHash: t.infoHash,
    fileIdx: t.fileIdx,
    sources: t.sources,
    filename: t.filename,
    videoSize: t.videoSize,
    quality: t.quality,
    addonName: t.addonName,
    detail: t.detail,
    seeders: t.seeders,
    bingeGroup: t.bingeGroup,
    name: t.name,
  );

  /// One Stremio add-on job (`stremioProviderJobs`) as a lookup job.
  static StreamProviderJob fromAddon(StremioProviderJob job) =>
      StreamProviderJob(id: job.id, name: job.name, timeout: job.timeout, run: (_) async => adapt(await job.run()));

  /// The plugins for [type]: each its own row, all sharing one [request] (the TMDB id is looked up once, only when a row
  /// asks). A null request is "nothing to ask" (an empty answer); a failure is thrown by every row.
  static List<StreamProviderJob> plugins(
    NuvioPlugins plugins, {
    required NuvioMediaType type,
    required Future<(NuvioStreamRequest?, NuvioDownloadError?)?> Function() request,
    SkyStreamTitle? Function(NuvioStreamRequest request)? title,
  }) {
    final providers = plugins.providers(type);
    if (providers.isEmpty) return const [];
    Future<(NuvioStreamRequest?, NuvioDownloadError?)?>? asked;
    return [
      for (final provider in providers)
        StreamProviderJob(
          id: provider.key,
          name: provider.name,
          isPlugin: true,
          timeout: StreamLookup.pluginTimeout,
          run: (cancelled) async {
            final answer = await (asked ??= request());
            if (answer == null) return StremioStreamResult();
            final (req, error) = answer;
            if (req == null) throw error ?? NuvioDownloadError(currentL10n().mediaTitleNoTmdbId);
            try {
              return await plugins.streams(provider.key, req, title: title?.call(req), cancel: cancelled);
            } on NuvioCancelled {
              throw const StreamLookupCancelled();
            }
          },
        ),
    ];
  }

  /// One installed Hayase torrent source as a lookup row: [query] says what to look for, and the offers come back as
  /// torrents like a Stremio add-on's `infoHash` streams (the picker, the torrent engine and TorBox's cached check
  /// take them from there). A web-seed offer without a hash plays over HTTP. A null [query] is "nothing to ask".
  static StreamProviderJob hayase({
    required String id,
    required String name,
    required MediaSourceHost Function() host,
    required HayaseQuery? Function() query,
    bool movie = false,
    bool batch = false,
  }) => StreamProviderJob(
    id: 'hayase:$id',
    name: name,
    run: (_) async {
      final asked = query();
      if (asked == null) return StremioStreamResult();
      final answer = await HayaseOffers.torrents(host(), asked, method: movie ? 'movie' : (batch ? 'batch' : 'single'));
      return hayaseResult(answer, name: name);
    },
  );

  /// A Hayase answer as an add-on result: hashes become torrents (best seeded first), direct files playable streams.
  static StremioStreamResult hayaseResult(HayaseAnswer answer, {required String name}) {
    final torrents = <StremioTorrent>[];
    final playable = <StremioPlayable>[];
    for (final offer in answer.offers) {
      final hash = offer.infoHash;
      if (hash != null && hash.isNotEmpty) {
        torrents.add(StremioTorrent(
          infoHash: hash,
          sources: offer.sources,
          filename: offer.title,
          videoSize: offer.size,
          quality: StremioStreams.quality(offer.title),
          addonName: name,
          detail: offer.title,
          seeders: offer.seeders,
          name: offer.title,
        ));
      } else if (offer.direct && offer.url.isNotEmpty) {
        playable.addAll(
          StremioStreams.map([StremioStream(url: offer.url, name: name, title: offer.title, filename: offer.title)], addonName: name).playable,
        );
      }
    }
    torrents.sort((a, b) => (b.seeders ?? 0).compareTo(a.seeders ?? 0));
    return StremioStreamResult(
      playable: playable,
      torrents: torrents,
      hiddenTorrents: torrents.length,
    );
  }

  /// A Movies & TV episode or movie: the add-ons ([addons], from `stremioProviderJobs`), then the plugins.
  static List<StreamProviderJob> stremio({
    required List<StremioProviderJob> addons,
    NuvioPlugins? plugins,
    required String type,
    required Future<(NuvioStreamRequest?, NuvioDownloadError?)?> Function() pluginRequest,
    SkyStreamTitle? Function(NuvioStreamRequest request)? title,
  }) => [
    for (final job in addons) fromAddon(job),
    if (plugins != null)
      ...StreamJobs.plugins(
        plugins,
        type: type == 'movie' ? NuvioMediaType.movie : NuvioMediaType.tv,
        request: pluginRequest,
        title: title,
      ),
  ];

  /// An anime episode: every add-on that answers anime ids, then every plugin asked by the TMDB id the caller's
  /// [pluginRequest] maps the entry to (movies and TV providers both).
  static List<StreamProviderJob> anime({
    required List<StreamProviderJob> addons,
    NuvioPlugins? plugins,
    required Future<(NuvioStreamRequest?, NuvioDownloadError?)?> Function() pluginRequest,
    required NuvioMediaType type,
    SkyStreamTitle? Function(NuvioStreamRequest request)? title,
  }) => [
    ...addons,
    if (plugins != null) ...StreamJobs.plugins(plugins, type: type, request: pluginRequest, title: title),
  ];
}
