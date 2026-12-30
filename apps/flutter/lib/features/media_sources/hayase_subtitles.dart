import '../../domain/media/media_models.dart';
import '../../player/playback_session.dart';
import '../../sources/media/hayase_offers.dart';
import '../../sources/media/media_providers.dart';
import '../../sources/media/media_source_host.dart';
import 'anime_where_to_watch.dart' show ProviderReader;

/// The subtitle tracks of installed Hayase subtitle sources, for the player: asked by the title's AniList id and the
/// episode, passed on as [SubtitleRef]s like any other external subtitle (listed with the online ones).
abstract final class HayaseSubtitles {
  static Future<List<SubtitleRef>> Function(PlayerEpisode)? forAnime(
    ProviderReader read, {
    required int? anilistId,
    required String title,
  }) {
    if (anilistId == null) return null;
    return (episode) async {
      final sources = [
        for (final s in (await read(mediaSourceManagerProvider.future)).offerSources())
          if (s.entry.offerKind == 'subtitle') s,
      ];
      final tracks = <SubtitleRef>[];
      for (final source in sources) {
        try {
          tracks.addAll(await tracksOf(source.host, HayaseQuery(anilistId: anilistId, titles: [title], episode: episode.number.toInt())));
        } on Object {
          // One source failing leaves the others.
        }
      }
      return tracks;
    };
  }

  /// A subtitle source's tracks as player tracks.
  static Future<List<SubtitleRef>> tracksOf(MediaSourceHost host, HayaseQuery query) async => [
        for (final t in await HayaseOffers.subtitles(host, query))
          SubtitleRef(url: t.url, label: t.label, lang: t.lang, format: t.format, isDefault: t.isDefault ? true : null),
      ];
}
