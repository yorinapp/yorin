/// Discover's "Recommended for you" on the TV Home (iOS `TVDiscoverModel.loadRecommended`, `TVTracking.recommendations`;
/// Android `TvRecommendations.recommendedForYou`): Trakt's recommended shows and movies, interleaved, as catalog items.
/// Empty when not logged in to Trakt.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/db/media_records.dart';
import '../../media_tracking/media_tracking_providers.dart';
import '../../media_tracking/trakt_client.dart';
import '../core/stremio_models.dart';

/// Cinemeta's poster for an IMDb id (the Trakt items carry none).
String stremioPosterFor(String imdbId) => 'https://images.metahub.space/poster/medium/$imdbId/img';

/// Alternates [a] and [b] (`TvRecommendations.interleave`).
List<T> interleaveRecommendations<T>(List<T> a, List<T> b) {
  final out = <T>[];
  final count = a.length > b.length ? a.length : b.length;
  for (var i = 0; i < count; i++) {
    if (i < a.length) out.add(a[i]);
    if (i < b.length) out.add(b[i]);
  }
  return out;
}

/// A Trakt item as a catalog item; null without an IMDb id, since Cinemeta opens titles by it.
StremioMetaPreview? stremioPreviewOf(TraktItem item) {
  final imdb = item.ids['imdb'];
  if (imdb == null || imdb.isEmpty) return null;
  return StremioMetaPreview(
    id: imdb,
    type: item.kind == MediaKind.movie ? 'movie' : 'series',
    name: item.title,
    poster: stremioPosterFor(imdb),
    releaseInfo: item.year?.toString(),
  );
}

/// Shows and movies interleaved, without repeats. A failing request only drops its half.
Future<List<StremioMetaPreview>> loadStremioRecommendations(Ref ref) async {
  final TraktClient trakt;
  try {
    trakt = await ref.read(traktClientProvider.future);
  } catch (_) {
    return const [];
  }
  if (!trakt.isLoggedIn) return const [];
  Future<List<StremioMetaPreview>> half(MediaKind kind) async {
    try {
      return [for (final item in await trakt.recommendations(kind)) ?stremioPreviewOf(item)];
    } catch (_) {
      return const [];
    }
  }

  final halves = await Future.wait([half(MediaKind.tv), half(MediaKind.movie)]);
  final seen = <String>{};
  return [for (final p in interleaveRecommendations(halves[0], halves[1])) if (seen.add(p.id)) p];
}
