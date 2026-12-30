import 'dart:convert';

import '../domain/media/media.dart';

/// Subtitle renditions of an HLS master (`EXT-X-MEDIA:TYPE=SUBTITLES`), read by us and drawn by our overlay. mpv's own
/// WebVTT rendition tracks end playback a few seconds after they are selected (checked on the iOS simulator with the
/// player fixtures), and iOS shows them through AVPlayer's legible output, in the overlay too.
abstract final class HlsSubtitles {
  /// Marks a [SubtitleRef] whose URL is a rendition's media playlist.
  static const format = 'hls';

  static List<SubtitleRef> refs(HlsMaster master) => [
    for (final r in master.subtitles)
      if (r.url != null && r.url!.isNotEmpty)
        SubtitleRef(url: r.url!, label: r.name, lang: r.language, format: format, isDefault: r.isDefault),
  ];

  static bool isRendition(SubtitleRef ref) => ref.format == format;

  /// The segment URLs of a media playlist, resolved against [baseUrl].
  static List<String> segmentUrls(String playlist, String baseUrl) {
    final base = Uri.tryParse(baseUrl);
    return [
      for (final raw in playlist.split(RegExp(r'\r?\n')))
        if (raw.trim().isNotEmpty && !raw.trim().startsWith('#'))
          base?.resolve(raw.trim()).toString() ?? raw.trim(),
    ];
  }

  /// The cues of every segment in one list; a cue repeated at a segment boundary counts once.
  static List<SubtitleCue> merge(Iterable<List<SubtitleCue>> segments) {
    final seen = <(int, int, String)>{};
    return [
      for (final cues in segments)
        for (final c in cues)
          if (seen.add((c.startMs, c.endMs, c.text))) c,
    ];
  }

  /// Downloads the rendition's playlist and segments with [fetch] and returns its cues.
  static Future<List<SubtitleCue>> load(String url, Future<List<int>> Function(String url) fetch) async {
    final playlist = utf8.decode(await fetch(url), allowMalformed: true);
    final urls = segmentUrls(playlist, url);
    // A playlist that is itself a subtitle file (some hosts point the rendition straight at the .vtt).
    if (urls.isEmpty || playlist.trimLeft().startsWith('WEBVTT')) {
      return SubtitleParser.parse(playlist).cues;
    }
    final parsed = <List<SubtitleCue>>[];
    for (final segment in urls) {
      parsed.add(SubtitleParser.parseBytes(await fetch(segment)).cues);
    }
    return SubtitleParser.sortStable(merge(parsed));
  }
}
