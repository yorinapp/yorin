/// What an add-on's (or plugin's) streams give the app (port of `MediaCore/Stremio/StremioStreams.swift`, with the
/// `StremioStream` and `StremioSubtitle` wire models of `StremioModels.swift`).
library;

import '../../../domain/media/media.dart';
import '../../../domain/media/media_text.dart';
import 'torrent_models.dart';
import '../../../l10n/l10n.dart';

/// A subtitle track from a subtitles add-on or a stream.
class StremioSubtitle {
  const StremioSubtitle({this.id, required this.url, this.lang, this.label});

  final String? id;
  final String url;
  final String? lang;

  /// A name to show for it ("English", "English (forced)"), when the stream gave one (plugins do).
  final String? label;
}

/// One entry of an add-on's `streams[]`.
class StremioStream {
  const StremioStream({
    this.url,
    this.ytId,
    this.externalUrl,
    this.infoHash,
    this.fileIdx,
    this.sources = const [],
    this.name,
    this.title,
    this.description,
    this.headers = const {},
    this.notWebReady = false,
    this.bingeGroup,
    this.filename,
    this.videoSize,
    this.videoHash,
    this.subtitles = const [],
  });

  final String? url;
  final String? ytId;
  final String? externalUrl;
  final String? infoHash;

  /// The file to play in a torrent (`infoHash` streams).
  final int? fileIdx;

  /// Torrent peer sources: `tracker:<url>`, `dht:<hash>` or bare tracker URLs.
  final List<String> sources;
  final String? name;
  final String? title;
  final String? description;

  /// `behaviorHints.proxyHeaders.request`.
  final Map<String, String> headers;
  final bool notWebReady;
  final String? bingeGroup;
  final String? filename;
  final int? videoSize;
  final String? videoHash;
  final List<StremioSubtitle> subtitles;
}

/// The hints subtitle add-ons take.
class StremioFileHints {
  const StremioFileHints({this.filename, this.videoSize, this.videoHash});

  final String? filename;
  final int? videoSize;
  final String? videoHash;

  bool get isEmpty => filename == null && videoSize == null && videoHash == null;
}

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

  /// The add-on's own line, whitespace folded: "Show S01E02 · 1.1 GB".
  final String? detail;

  /// The picker's subtitle: [detail], then the container ("Show S01E02 · 1.1 GB · MP4").
  final String? detailLine;

  String? get addonName => stream.label;

  /// The hints subtitle add-ons take; null when the add-on gave none.
  StremioFileHints? get fileHints {
    final hints = StremioFileHints(filename: filename, videoSize: videoSize, videoHash: videoHash);
    return hints.isEmpty ? null : hints;
  }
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
  const StremioStreamResult({
    this.playable = const [],
    this.trailers = const [],
    this.externalLinks = const [],
    this.hiddenTorrents = 0,
    this.torrents = const [],
    this.problems = const [],
  });

  /// Grouped by add-on (in add-on order), best quality first within each.
  final List<StremioPlayable> playable;
  final List<StremioLink> trailers;
  final List<StremioLink> externalLinks;

  /// Every `infoHash` or `magnet:` stream, counted (the picker's "N torrent streams hidden").
  final int hiddenTorrents;

  /// The torrent streams with a valid info hash, best quality first. Never in [streams].
  final List<StremioTorrent> torrents;

  /// Why a stream provider had nothing ("Plugin A: The provider took longer than 15 s"), for the picker's footer.
  final List<String> problems;

  /// The web/debrid streams: what autoplay, failover and downloads use. Never a torrent.
  List<MediaStream> get streams => [for (final p in playable) p.stream];

  bool get isEmpty => playable.isEmpty && trailers.isEmpty && externalLinks.isEmpty && hiddenTorrents == 0;

  StremioStreamResult copyWith({
    List<StremioPlayable>? playable,
    List<StremioLink>? trailers,
    List<StremioLink>? externalLinks,
    int? hiddenTorrents,
    List<StremioTorrent>? torrents,
    List<String>? problems,
  }) => StremioStreamResult(
    playable: playable ?? this.playable,
    trailers: trailers ?? this.trailers,
    externalLinks: externalLinks ?? this.externalLinks,
    hiddenTorrents: hiddenTorrents ?? this.hiddenTorrents,
    torrents: torrents ?? this.torrents,
    problems: problems ?? this.problems,
  );
}

/// Turns add-on streams into what the app can use:
/// - `url` (http/https): played, labelled with the add-on's name; `proxyHeaders.request` become request headers.
/// - `ytId`: a trailer link that opens YouTube. `externalUrl`: a link opened outside the app.
/// - `infoHash` or a `magnet:` url: counted, and kept apart in `torrents` for torrent streaming (only the stream
///   picker offers them; nothing plays or downloads one on its own).
abstract final class StremioStreams {
  static const _qualityTokens = {
    '4320p': '4320p',
    '2160p': '2160p',
    '4k': '2160p',
    'uhd': '2160p',
    '1440p': '1440p',
    '1080p': '1080p',
    '720p': '720p',
    '576p': '576p',
    '480p': '480p',
    '360p': '360p',
    '240p': '240p',
  };

  static StremioStreamResult map(List<StremioStream> streams, {required String addonName}) {
    final playable = <StremioPlayable>[];
    final trailers = <StremioLink>[];
    final externals = <StremioLink>[];
    var hidden = 0;
    final torrents = <StremioTorrent>[];
    for (final stream in streams) {
      final url = stream.url;
      if (url != null && _isPlayableUrl(url)) {
        playable.add(_play(stream, url, addonName));
      } else if (stream.ytId != null) {
        trailers.add(
          StremioLink(title: stream.title ?? stream.name ?? 'Trailer', url: youTubeUrl(stream.ytId!), addonName: addonName),
        );
      } else if (stream.externalUrl != null) {
        final external = stream.externalUrl!;
        externals.add(StremioLink(title: stream.title ?? stream.name ?? external, url: external, addonName: addonName));
      } else if (stream.infoHash != null || (url?.toLowerCase().startsWith('magnet:') ?? false)) {
        hidden++;
        final torrent = _torrent(stream, addonName);
        if (torrent != null) torrents.add(torrent);
      }
    }
    int height(String? quality) => StreamRanker.qualityHeight(quality) ?? 0;
    return StremioStreamResult(
      playable: stableSorted(playable, (a, b) => height(b.stream.quality).compareTo(height(a.stream.quality))),
      trailers: trailers,
      externalLinks: externals,
      hiddenTorrents: hidden,
      torrents: stableSorted(torrents, (a, b) => height(b.quality).compareTo(height(a.quality))),
    );
  }

  /// Several add-ons' results in add-on order; a repeated URL (stream or link) is kept only the first time.
  static StremioStreamResult merge(List<StremioStreamResult> results) {
    final seen = <String>{};
    final playable = <StremioPlayable>[];
    final trailers = <StremioLink>[];
    final externals = <StremioLink>[];
    final torrents = <StremioTorrent>[];
    final problems = <String>[];
    var hidden = 0;
    for (final result in results) {
      playable.addAll(result.playable.where((p) => seen.add(p.stream.url)));
      trailers.addAll(result.trailers.where((l) => seen.add(l.url)));
      externals.addAll(result.externalLinks.where((l) => seen.add(l.url)));
      final fresh = result.torrents.where((t) => seen.add('torrent:${t.key}')).toList();
      // A torrent another add-on already listed isn't one more hidden either.
      hidden += result.hiddenTorrents - (result.torrents.length - fresh.length);
      torrents.addAll(fresh);
      problems.addAll(result.problems);
    }
    return StremioStreamResult(
      playable: playable,
      trailers: trailers,
      externalLinks: externals,
      hiddenTorrents: hidden,
      torrents: torrents,
      problems: problems,
    );
  }

  /// "3 torrent streams hidden" / "1 torrent stream hidden"; null for none.
  static String? hiddenTorrentsText(int count) {
    if (count < 1) return null;
    return currentL10n().mediaTorrentsHidden(count);
  }

  static String youTubeUrl(String ytId) => 'https://www.youtube.com/watch?v=$ytId';

  /// "1080p" from a stream's text ("4k" and "uhd" read as 2160p); null when none says.
  static String? quality(String text) {
    final tokens = text.toLowerCase().split(RegExp(r'[^\p{L}\p{N}_]', unicode: true));
    for (final token in tokens) {
      final q = _qualityTokens[token];
      if (q != null) return q;
    }
    return null;
  }

  /// From the URL, else the file name the add-on gave.
  static StreamContainer container(String url, String? filename) {
    final fromUrl = StreamContainer.sniff(url);
    if (fromUrl != StreamContainer.unknown || filename == null) return fromUrl;
    return StreamContainer.sniff('https://file/$filename');
  }

  /// For the next episode: streams of the same binge group first, order otherwise unchanged.
  static List<StremioPlayable> preferGroup(List<StremioPlayable> streams, {String? bingeGroup}) {
    if (bingeGroup == null) return streams;
    return [...streams.where((s) => s.bingeGroup == bingeGroup), ...streams.where((s) => s.bingeGroup != bingeGroup)];
  }

  /// Subtitle refs from several add-ons: repeated URLs dropped, repeated language names numbered ("English 2").
  static List<SubtitleRef> subtitleRefs(List<StremioSubtitle> subtitles) {
    final seen = <String>{};
    final counts = <String, int>{};
    final out = <SubtitleRef>[];
    for (final subtitle in subtitles) {
      if (!seen.add(subtitle.url)) continue;
      final name = MediaLanguage.displayName(subtitle.lang);
      final count = (counts[name] ?? 0) + 1;
      counts[name] = count;
      out.add(SubtitleRef(url: subtitle.url, label: count == 1 ? name : '$name $count', lang: subtitle.lang));
    }
    return out;
  }

  static bool _isPlayableUrl(String url) {
    final lower = url.toLowerCase();
    return lower.startsWith('http://') || lower.startsWith('https://');
  }

  static StremioPlayable _play(StremioStream stream, String url, String addonName) {
    final text = [stream.name, stream.title, stream.description, stream.filename].whereType<String>().join(' ');
    final container = StremioStreams.container(url, stream.filename);
    final media = MediaStream(
      url: url,
      quality: quality(text),
      label: addonName,
      container: container,
      headers: stream.headers,
      subtitles: [
        for (final s in stream.subtitles)
          SubtitleRef(url: s.url, label: s.label ?? MediaLanguage.displayName(s.lang), lang: s.lang),
      ],
    );
    final detail = _detail(stream);
    // The container once: "Tears of Steel · MP4" stays as it is.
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
    final trackers = magnet == null ? const <String>[] : TorrentMagnet.trackers(magnet);
    final text = [stream.name, stream.title, stream.description, stream.filename].whereType<String>().join(' ');
    final detail = _detail(stream);
    final source = stream.title ?? stream.description;
    String? firstLine;
    if (source != null) {
      final lines = source.split(RegExp(r'[\r\n]+')).where((l) => l.isNotEmpty);
      if (lines.isNotEmpty) firstLine = trimSpaces(lines.first);
    }
    return StremioTorrent(
      infoHash: hash,
      fileIdx: stream.fileIdx != null && stream.fileIdx! >= 0 ? stream.fileIdx : null,
      sources: [...stream.sources, ...trackers.map((t) => 'tracker:$t')],
      filename: stream.filename,
      videoSize: stream.videoSize,
      quality: quality(text),
      addonName: addonName,
      detail: detail,
      seeders: TorrentMagnet.seeders(text),
      bingeGroup: stream.bingeGroup,
      name:
          (magnet == null ? null : TorrentMagnet.displayName(magnet)) ??
          stream.filename ??
          (firstLine == null || firstLine.isEmpty ? null : firstLine),
    );
  }

  /// The stream's title (else description, else name), its lines trimmed and joined with " · ".
  static String? _detail(StremioStream stream) {
    final text = stream.title ?? stream.description ?? stream.name;
    if (text == null) return null;
    final line = text.split(RegExp(r'[\r\n]+')).map(trimSpaces).where((l) => l.isNotEmpty).join(' · ');
    return line.isEmpty ? null : line;
  }
}

/// Plugin streams (Nuvio, SkyStream) are never the automatic first pick while an add-on, source or server has a
/// stream: they rank after them for autoplay and for Best match. They stay selectable (`PluginStreamOrder`).
abstract final class PluginStreamOrder {
  /// The streams with the plugins' after everyone else's, each part in its own order.
  static List<MediaStream> pluginsLast(List<MediaStream> streams, {required Set<String> plugins}) {
    if (plugins.isEmpty) return streams;
    bool isPlugin(MediaStream s) => s.label != null && plugins.contains(s.label);
    return [...streams.where((s) => !isPlugin(s)), ...streams.where(isPlugin)];
  }

  /// The same for anything with a provider name (the picker's rows).
  static List<Item> pluginsLastBy<Item>(List<Item> items, {required Set<String> plugins, required String? Function(Item) name}) {
    if (plugins.isEmpty) return items;
    final others = <Item>[];
    final last = <Item>[];
    for (final item in items) {
      final label = name(item);
      if (label != null && plugins.contains(label)) {
        last.add(item);
      } else {
        others.add(item);
      }
    }
    return [...others, ...last];
  }

  /// Whether Play keeps waiting before starting: only plugin streams are there so far while an add-on (or source,
  /// server) is still searching.
  static bool waitsForOthers({
    required List<MediaStream> playable,
    required Set<String> plugins,
    required bool othersSearching,
  }) {
    if (!othersSearching) return false;
    return !playable.any((s) => !(s.label != null && plugins.contains(s.label)));
  }
}
