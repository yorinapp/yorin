/// The rules behind the "Simpler Play" dock on an anime page: the chip beside Play and the rows of the watch sheet.
/// Pure, so they are tested without a screen.
library;

import 'media.dart';

/// What a source row of the watch sheet says about the episode.
sealed class SourceStatus {
  const SourceStatus();
}

/// Still looked up.
final class SourceChecking extends SourceStatus {
  const SourceChecking();
}

/// The source has no such episode (the row is dimmed).
final class SourceMissing extends SourceStatus {
  const SourceMissing();
}

/// The source has the episode: [servers] streams (null when not counted) with the best one at [quality] (null when
/// unknown).
final class SourceFound extends SourceStatus {
  const SourceFound({this.servers, this.quality});
  final int? servers;
  final String? quality;
}

abstract final class WatchDock {
  /// The source behind a stream label: "Name · Server" and "Name · P2P" are both "Name"; null for an empty label.
  static String? sourceOf(String? label) {
    final name = StreamProvider.name(label);
    if (name == null) return null;
    final cut = name.indexOf(' · ');
    final head = cut < 0 ? name : name.substring(0, cut).trim();
    return head.isEmpty ? null : head;
  }

  /// The chip's source: the one Watching from names, else the one playback last started from ("after playing, the chip
  /// shows the source used"), else null (the chip says Best match).
  static String? chipSource({String? watchingFrom, String? remembered}) {
    final named = watchingFrom?.trim();
    if (named != null && named.isNotEmpty) return named;
    return sourceOf(remembered);
  }

  /// The stream failover moves to when [failed]'s own streams are done: the first supported, untried stream of another
  /// source ([supported] and [tried] say which). Null when there is none.
  static MediaStream? failoverTarget(
    List<MediaStream> streams,
    String failed, {
    required bool Function(MediaStream) supported,
    required Set<String> tried,
  }) {
    for (final s in streams) {
      if (!supported(s) || tried.contains(s.url)) continue;
      if (StreamProvider.matches(s.label, failed)) continue;
      if (sourceOf(s.label) != null) return s;
    }
    return null;
  }

  /// The streams of [source] among [streams] (a stream's label may read "Name · Server"), best first as given.
  static List<MediaStream> streamsOf(List<MediaStream> streams, String source) =>
      [for (final s in streams) if (StreamProvider.matches(s.label, source)) s];

  /// The status of [source] for an episode whose streams are [streams]: Missing without any, else the count and the
  /// first stream's quality.
  static SourceStatus status(List<MediaStream> streams, String source) {
    final own = streamsOf(streams, source);
    if (own.isEmpty) return const SourceMissing();
    return SourceFound(servers: own.length, quality: qualityOf(own.first));
  }

  /// "1080p" and the like: the stream's own quality, else read off its label; null when there is none.
  static String? qualityOf(MediaStream stream) {
    final own = stream.quality?.trim();
    if (own != null && own.isNotEmpty) return own;
    final match = RegExp(r'(\d{3,4})p', caseSensitive: false).firstMatch(stream.label ?? '');
    return match == null ? null : '${match.group(1)}p';
  }
}
