/// Sub or dub for an anime title (port of `MediaCore/SubDubChoice.swift`): which streams match the choice, how a
/// source's episode address carries it, which audio track of a multi-audio stream to start with, and what to tell
/// the viewer when the choice isn't there.
library;

import 'media_language.dart';
import 'media_models.dart';
import 'media_text.dart';

/// An audio track of the loaded stream (an HLS rendition, an mpv `aid`, an ExoPlayer group).
class AudioTrack {
  const AudioTrack({required this.id, this.language, required this.name});

  final int id;
  final String? language;
  final String name;

  @override
  bool operator ==(Object other) =>
      other is AudioTrack && other.id == id && other.language == language && other.name == name;

  @override
  int get hashCode => Object.hash(id, language, name);
}

abstract final class SubDubChoice {
  // MARK: Streams

  /// The stream's kind as the viewer would read it. Untagged streams come out as `sub` (the host's default), so a
  /// label that says "dub" wins over `sub` and `unknown`; an explicit `dub` or `raw` stays.
  static StreamKind effectiveKind(MediaStream stream) {
    switch (stream.kind) {
      case StreamKind.dub:
      case StreamKind.raw:
        return stream.kind;
      case StreamKind.sub:
      case StreamKind.unknown:
        final text = _labelText(stream);
        if (!isMultiAudio(stream) && containsWord(text, const ['dub', 'dubbed', 'dubs'])) {
          return StreamKind.dub;
        }
        if (stream.kind == StreamKind.unknown &&
            containsWord(text, const ['sub', 'subbed', 'softsub', 'hardsub', 'subs'])) {
          return StreamKind.sub;
        }
        return stream.kind;
    }
  }

  static const _multiAudio = [
    'dual audio', 'dual-audio', 'multi audio', 'multi-audio', 'dual aud', 'multiaudio', 'dualaudio', //
  ];

  /// Streams that carry both the original and a dubbed audio track ("Dual audio", "Multi-Audio").
  static bool isMultiAudio(MediaStream stream) {
    final text = _labelText(stream);
    return _multiAudio.any(text.contains);
  }

  /// How well a stream fits `wanted`: 0 matches, 1 carries both audios, 2 can't tell, 3 is the other kind.
  static int matchRank(MediaStream stream, StreamKind? wanted) {
    if (wanted == null || (wanted != StreamKind.sub && wanted != StreamKind.dub)) return 0;
    final kind = effectiveKind(stream);
    if (kind == wanted) return 0;
    if (isMultiAudio(stream)) return 1;
    return kind == StreamKind.unknown ? 2 : 3;
  }

  /// The sub and dub kinds a list offers (multi-audio streams offer both), in that order.
  static List<StreamKind> offeredKinds(List<MediaStream> streams) {
    var sub = false;
    var dub = false;
    for (final stream in streams) {
      if (isMultiAudio(stream)) {
        sub = true;
        dub = true;
        continue;
      }
      switch (effectiveKind(stream)) {
        case StreamKind.sub:
          sub = true;
        case StreamKind.dub:
          dub = true;
        default:
          break;
      }
    }
    return [if (sub) StreamKind.sub, if (dub) StreamKind.dub];
  }

  // MARK: Episode addresses

  /// Some sources put the category first in the episode address (`example://sub/123/4`). Rewrites that segment to
  /// `kind`; other addresses stay.
  static String episodeUrl(String url, StreamKind? kind) {
    if (kind == null || (kind != StreamKind.sub && kind != StreamKind.dub)) return url;
    final range = url.indexOf('://');
    if (range < 0) return url;
    final scheme = url.substring(0, range);
    if (scheme.isEmpty || const ['http', 'https', 'file'].contains(scheme.toLowerCase())) return url;
    final rest = url.substring(range + 3);
    final slash = rest.indexOf('/');
    final segment = slash < 0 ? rest : rest.substring(0, slash);
    if (!const ['sub', 'dub'].contains(segment.toLowerCase()) || rest.length <= segment.length) return url;
    return '$scheme://${kind.rawValue}${rest.substring(segment.length)}';
  }

  /// Whether two episode addresses name the same episode, whichever kind they carry.
  static bool sameEpisode(String lhs, String rhs) =>
      episodeUrl(lhs, StreamKind.sub) == episodeUrl(rhs, StreamKind.sub);

  /// The kind an episode address asks for, null when it doesn't carry one.
  static StreamKind? episodeUrlKind(String url) {
    final range = url.indexOf('://');
    if (range < 0) return null;
    final rest = url.substring(range + 3);
    final slash = rest.indexOf('/');
    final segment = (slash < 0 ? rest : rest.substring(0, slash)).toLowerCase();
    return segment == 'sub'
        ? StreamKind.sub
        : segment == 'dub'
        ? StreamKind.dub
        : null;
  }

  // MARK: Fallback notice

  /// "Dub not available for this episode, playing Sub". Null when it matches, carries both audios, or its kind
  /// can't be told.
  static String? fallbackNotice({required StreamKind? wanted, required MediaStream? playing}) {
    if (wanted == null || (wanted != StreamKind.sub && wanted != StreamKind.dub) || playing == null) return null;
    if (matchRank(playing, wanted) != 3) return null;
    return '${title(wanted)} not available for this episode, playing ${title(effectiveKind(playing))}';
  }

  static String title(StreamKind kind) => switch (kind) {
    StreamKind.sub => 'Sub',
    StreamKind.dub => 'Dub',
    StreamKind.raw => 'Raw',
    StreamKind.unknown => 'Default',
  };

  // MARK: Audio tracks

  /// The audio track that fits the choice, null to keep what the stream starts with. Dub: the first dub language
  /// that is there (default English), else any track that isn't the original language. Sub: the original
  /// language (Japanese).
  static int? audioTrack(
    List<AudioTrack> tracks, {
    required StreamKind? kind,
    List<String> dubLanguages = const ['en'],
    String originalLanguage = 'ja',
  }) {
    if (tracks.length <= 1 || kind == null) return null;
    switch (kind) {
      case StreamKind.dub:
        for (final lang in [...dubLanguages, 'en']) {
          if (MediaLanguage.matches(lang, originalLanguage)) continue;
          for (final t in tracks) {
            if (isLanguage(t, lang)) return t.id;
          }
        }
        for (final t in tracks) {
          if (containsWord(t.name.toLowerCase(), const ['dub', 'dubbed'])) return t.id;
        }
        if (!tracks.any((t) => isLanguage(t, originalLanguage))) return null;
        for (final t in tracks) {
          if (!isLanguage(t, originalLanguage) && (t.language ?? '').isNotEmpty) return t.id;
        }
        return null;
      case StreamKind.sub:
        for (final t in tracks) {
          if (isLanguage(t, originalLanguage)) return t.id;
        }
        return null;
      default:
        return null;
    }
  }

  /// Whether the tracks hold both the original language and another one: the stream itself can switch.
  static bool tracksOfferBoth(List<AudioTrack> tracks, {String originalLanguage = 'ja'}) {
    final original = tracks.any((t) => isLanguage(t, originalLanguage));
    final other = tracks.any(
      (t) => !isLanguage(t, originalLanguage) && t.language != null && t.language!.isNotEmpty && t.language != 'und',
    );
    return original && other;
  }

  /// The kind an audio track stands for: the original language is sub, anything else known is dub.
  static StreamKind? kindOf(AudioTrack track, {String originalLanguage = 'ja'}) {
    if (isLanguage(track, originalLanguage)) return StreamKind.sub;
    final lang = track.language;
    if (lang == null || lang.isEmpty || lang == 'und') return null;
    return StreamKind.dub;
  }

  static bool isLanguage(AudioTrack track, String lang) {
    if (MediaLanguage.matches(track.language, lang)) return true;
    final name = MediaLanguage.displayName(lang).toLowerCase();
    return track.name.toLowerCase().contains(name);
  }

  // MARK: Text

  static String _labelText(MediaStream stream) =>
      [stream.label, stream.quality].whereType<String>().join(' ').toLowerCase();

  /// Whole-word match, so "subway" or "dubai" don't count.
  static bool containsWord(String text, List<String> words) =>
      splitKeeping(text, isLetterChar).any(words.contains);
}
