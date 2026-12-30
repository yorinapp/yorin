/// The live stream loader (iOS `MediaPlaybackBuilder.loader(host:sourceID:)`): a source's `getVideoSources`, with sub
/// or dub as the category, each lookup recorded in source health (success, the error, or "No streams").
library;

import 'package:flutter_riverpod/misc.dart' show ProviderListenable;

import '../../../domain/media/media.dart';
import '../../../sources/media/media_models.dart';
import '../../../sources/media/media_source_host.dart';
import '../../sources/source_health.dart';

/// What source health records when a lookup answers with nothing (iOS `NoStreamsFound`).
class NoStreamsFound implements Exception {
  const NoStreamsFound();

  @override
  String toString() => 'No streams';
}

/// The source category for a kind: `sub`, `dub` or null (iOS `MediaPlaybackBuilder.category`).
String? streamCategory(StreamKind? kind) => switch (kind) {
      StreamKind.sub => 'sub',
      StreamKind.dub => 'dub',
      _ => null,
    };

/// [host]'s streams for [episodeUrl] (the address unchanged), recorded under [sourceId] when given.
Future<List<MediaStream>> loadSourceStreams(
  T Function<T>(ProviderListenable<T> provider) read,
  MediaSourceHost host, {
  required String episodeUrl,
  String? category,
  int? sourceId,
}) async {
  void record(Object? error) {
    if (sourceId == null) return;
    try {
      read(sourceHealthProvider.notifier).record(sourceId, SourceOperation.streams, error: error);
    } on Object {
      // Health is best effort (tests without the store).
    }
  }

  try {
    final streams = await host.getVideoSources(
      episodeUrl,
      options: category == null ? MediaCallOptions.none : MediaCallOptions(category: category),
    );
    record(streams.isEmpty ? const NoStreamsFound() : null);
    return streams;
  } catch (error) {
    record(error);
    rethrow;
  }
}
