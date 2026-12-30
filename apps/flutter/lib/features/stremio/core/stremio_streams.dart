/// Turns add-on streams into what the app can use (port of `MediaCore/Stremio/StremioStreams.swift`):
/// - `url` (http/https): played, labelled with the add-on's name; `proxyHeaders.request` become request headers.
/// - `ytId`: a trailer link. `externalUrl`: a link opened outside the app.
/// - `infoHash` or a `magnet:` url: counted, and kept apart in `torrents` for torrent streaming.
library;

import '../../../domain/media/media_language.dart';
import '../../../domain/media/media_models.dart';
import '../../../domain/media/stream_ranker.dart';
import 'stream_facts.dart';
import 'stremio_models.dart';
import 'stremio_routes.dart';
import 'stremio_torrents.dart';

/// A stream the player can play, with what Stremio adds on top of [MediaStream].
class StremioPlayable {
  const StremioPlayable({
    required this.stream,
    this.bingeGroup,
    this.filename,
    this.videoSize,
    this.videoHash,
    this.detail,
    this.detailLine,
  });

  /// url, quality, label (= add-on name), container, request headers and subtitles.
  final MediaStream stream;

  /// The player ranks a stream of the previous episode's group first so autoplay stays on the release.
  final String? bingeGroup;
  final String? filename;
  final int? videoSize;
  final String? videoHash;

  /// The add-on's own line, whitespace folded: "Show S01E02 - 1.1 GB".
  final String? detail;

  /// The picker's subtitle: [detail], then the container.
  final String? detailLine;

  String? get addonName => stream.label;

  /// The hints subtitle add-ons take; null when the add-on gave none.
  StremioFileHints? get fileHints {
    final hints = StremioFileHints(filename: filename, videoSize: videoSize, videoHash: videoHash);
    return hints.isEmpty ? null : hints;
  }

  StremioPlayable withStream(MediaStream value) => StremioPlayable(
    stream: value,
    bingeGroup: bingeGroup,
    filename: filename,
    videoSize: videoSize,
    videoHash: videoHash,
    detail: detail,
    detailLine: detailLine,
  );
}

/// A trailer (opens YouTube) or an external link (opens outside the app).
class StremioLink {
  const StremioLink({required this.title, required this.url, required this.addonName});
  final String title;
  final String url;
  final String addonName;
}

/// What one add-on's (or several merged add-ons') streams give the app.
class StremioStreamResult {
  StremioStreamResult({
    List<StremioPlayable>? playable,
    List<StremioLink>? trailers,
    List<StremioLink>? externalLinks,
    this.hiddenTorrents = 0,
    List<StremioTorrent>? torrents,
    List<String>? problems,
  }) : playable = playable ?? [],
       trailers = trailers ?? [],
       externalLinks = externalLinks ?? [],
       torrents = torrents ?? [],
       problems = problems ?? [];

  /// Grouped by add-on (in add-on order), best quality first within each.
  List<StremioPlayable> playable;
  List<StremioLink> trailers;
  List<StremioLink> externalLinks;

  /// Every `infoHash` or `magnet:` stream, counted.
  int hiddenTorrents;

  /// The torrent streams with a valid info hash, best quality first.
  List<StremioTorrent> torrents;

  /// Why a provider had nothing, for the picker's footer.
  List<String> problems;

  /// The web/debrid streams: what autoplay, failover and downloads use. Never a torrent.
  List<MediaStream> get streams => [for (final p in playable) p.stream];

  bool get isEmpty => playable.isEmpty && trailers.isEmpty && externalLinks.isEmpty && hiddenTorrents == 0;
}

abstract final class StremioStreams {
  static const _qualityTokens = {
    '4320p': '4320p', '2160p': '2160p', '4k': '2160p', 'uhd': '2160p', '1440p': '1440p', '1080p': '1080p', //
    '720p': '720p', '576p': '576p', '480p': '480p', '360p': '360p', '240p': '240p',
  };

  static StremioStreamResult map(List<StremioStream> streams, {required String addonName}) {
    final playable = <StremioPlayable>[];
    final result = StremioStreamResult();
    for (final stream in streams) {
      final url = stream.url;
      if (url != null && _isPlayableUrl(url)) {
        playable.add(_play(stream, url, addonName));
      } else if (stream.ytId != null) {
        result.trailers.add(
          StremioLink(title: stream.title ?? stream.name ?? 'Trailer', url: youTubeUrl(stream.ytId!), addonName: addonName),
        );
      } else if (stream.externalUrl != null) {
        result.externalLinks.add(
          StremioLink(
            title: stream.title ?? stream.name ?? stream.externalUrl!,
            url: stream.externalUrl!,
            addonName: addonName,
          ),
        );
      } else if (stream.infoHash != null || (url?.toLowerCase().startsWith('magnet:') ?? false)) {
        result.hiddenTorrents += 1;
        final torrent = _torrent(stream, addonName);
        if (torrent != null) result.torrents.add(torrent);
      }
    }
    result.torrents = _byQuality(result.torrents, (t) => t.quality);
    result.playable = _byQuality(playable, (p) => p.stream.quality);
    return result;
  }

  /// Best quality first, stable.
  static List<T> _byQuality<T>(List<T> items, String? Function(T) quality) {
    final indexed = items.indexed.toList()
      ..sort((a, b) {
        final left = StreamRanker.qualityHeight(quality(a.$2)) ?? 0;
        final right = StreamRanker.qualityHeight(quality(b.$2)) ?? 0;
        return left != right ? right.compareTo(left) : a.$1.compareTo(b.$1);
      });
    return [for (final (_, item) in indexed) item];
  }

  /// Several add-ons' results in add-on order; a repeated URL (stream or link) is kept only the first time.
  static StremioStreamResult merge(List<StremioStreamResult> results) {
    final seen = <String>{};
    final merged = StremioStreamResult();
    for (final result in results) {
      merged.playable.addAll(result.playable.where((p) => seen.add(p.stream.url)));
      merged.trailers.addAll(result.trailers.where((l) => seen.add(l.url)));
      merged.externalLinks.addAll(result.externalLinks.where((l) => seen.add(l.url)));
      final torrents = result.torrents.where((t) => seen.add('torrent:${t.key}')).toList();
      // A torrent another add-on already listed is not one more hidden either.
      merged.hiddenTorrents += result.hiddenTorrents - (result.torrents.length - torrents.length);
      merged.torrents.addAll(torrents);
      merged.problems.addAll(result.problems);
    }
    return merged;
  }

  /// "3 torrent streams hidden" / "1 torrent stream hidden"; null for none.
  static String? hiddenTorrentsText(int count) {
    if (count < 1) return null;
    return count == 1 ? '1 torrent stream hidden' : '$count torrent streams hidden';
  }

  /// "1080p" from a stream's text ("4k" and "uhd" read as 2160p); null when none says.
  static String? quality(String text) {
    for (final token in text.toLowerCase().split(RegExp(r'[^\p{L}\p{N}_]', unicode: true))) {
      final q = _qualityTokens[token];
      if (q != null) return q;
    }
    return null;
  }

  /// From the URL, else the file name the add-on gave.
  static StreamContainer container({required String url, String? filename}) {
    final fromUrl = StreamContainer.sniff(url);
    if (fromUrl != StreamContainer.unknown || filename == null) return fromUrl;
    return StreamContainer.sniff('https://file/$filename');
  }

  /// For the next episode: streams of the same binge group first, order otherwise unchanged.
  static List<StremioPlayable> preferGroup(List<StremioPlayable> streams, String? bingeGroup) {
    if (bingeGroup == null) return streams;
    return [
      ...streams.where((s) => s.bingeGroup == bingeGroup),
      ...streams.where((s) => s.bingeGroup != bingeGroup),
    ];
  }

  /// Subtitle refs from several add-ons: repeated URLs dropped, repeated language names numbered ("English 2").
  static List<SubtitleRef> subtitleRefs(List<StremioSubtitle> subtitles) {
    final seen = <String>{};
    final counts = <String, int>{};
    final result = <SubtitleRef>[];
    for (final subtitle in subtitles) {
      if (!seen.add(subtitle.url)) continue;
      final name = MediaLanguage.displayName(subtitle.lang);
      final count = (counts[name] ?? 0) + 1;
      counts[name] = count;
      result.add(SubtitleRef(url: subtitle.url, label: count == 1 ? name : '$name $count', lang: subtitle.lang));
    }
    return result;
  }

  static bool _isPlayableUrl(String url) {
    final lower = url.toLowerCase();
    return lower.startsWith('http://') || lower.startsWith('https://');
  }

  static String _text(StremioStream s) => [s.name, s.title, s.description, s.filename].whereType<String>().join(' ');

  static StremioPlayable _play(StremioStream stream, String url, String addonName) {
    final container = StremioStreams.container(url: url, filename: stream.filename);
    final facts = StremioStreamFacts.fromStream(stream);
    final media = MediaStream(
      url: url,
      quality: quality(_text(stream)),
      label: addonName,
      container: container,
      headers: stream.headers,
      subtitles: [
        for (final s in stream.subtitles)
          SubtitleRef(url: s.url, label: s.label ?? MediaLanguage.displayName(s.lang), lang: s.lang),
      ],
      debrid: facts.isDebrid ? facts.debrid : null,
      cached: facts.cached,
      sizeBytes: facts.sizeBytes,
      responseHeaders: stream.responseHeaders,
      filename: stream.filename,
      infoHash: stream.infoHash,
      fileIdx: stream.fileIdx,
      videoHash: stream.videoHash,
    );
    final detail = _detail(stream);
    // The container once: "Tears of Steel - MP4" stays as it is.
    String? containerName = container == StreamContainer.unknown ? null : container.rawValue.toUpperCase();
    if (containerName != null && (detail?.toUpperCase().endsWith(containerName) ?? false)) containerName = null;
    final line = [detail, containerName].whereType<String>().join(' · ');
    return StremioPlayable(
      stream: media,
      bingeGroup: stream.bingeGroup,
      filename: stream.filename,
      videoSize: stream.videoSize,
      videoHash: stream.videoHash,
      detail: detail,
      detailLine: line.isEmpty ? null : line,
    );
  }

  /// A torrent stream from `infoHash` (with `fileIdx` and `sources`) or a `magnet:` url; null without a valid hash.
  static StremioTorrent? _torrent(StremioStream stream, String addonName) {
    final url = stream.url;
    final magnet = url != null && url.toLowerCase().startsWith('magnet:') ? url : null;
    final hash =
        (stream.infoHash == null ? null : TorrentMagnet.normalizeInfoHash(stream.infoHash!)) ??
        (magnet == null ? null : TorrentMagnet.infoHashOfMagnet(magnet));
    if (hash == null) return null;
    final trackers = magnet == null ? const <String>[] : TorrentMagnet.trackersOfMagnet(magnet);
    final detail = _detail(stream);
    final lines = (stream.title ?? stream.description)?.split(RegExp(r'[\r\n]+'));
    final firstLine = lines == null || lines.isEmpty ? null : lines.first.trim();
    final fileIdx = stream.fileIdx;
    return StremioTorrent(
      infoHash: hash,
      fileIdx: fileIdx != null && fileIdx >= 0 ? fileIdx : null,
      sources: [...stream.sources, for (final t in trackers) 'tracker:$t'],
      filename: stream.filename,
      videoSize: stream.videoSize,
      quality: quality(_text(stream)),
      addonName: addonName,
      detail: detail,
      seeders: TorrentMagnet.seeders(_text(stream)),
      bingeGroup: stream.bingeGroup,
      name:
          (magnet == null ? null : TorrentMagnet.displayNameOfMagnet(magnet)) ??
          stream.filename ??
          (firstLine == null || firstLine.isEmpty ? null : firstLine),
    );
  }

  /// The stream's title (else description, else name), its lines trimmed and joined with " - ".
  static String? _detail(StremioStream stream) {
    final text = stream.title ?? stream.description ?? stream.name;
    if (text == null) return null;
    final line = text.split(RegExp(r'[\r\n]+')).map((l) => l.trim()).where((l) => l.isNotEmpty).join(' · ');
    return line.isEmpty ? null : line;
  }
}
