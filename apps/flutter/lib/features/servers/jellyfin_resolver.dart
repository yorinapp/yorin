/// The Jellyfin and Emby stream resolver for the player: asks the server which version of an item can play as is
/// (direct play) and which needs a transcode, and returns player streams for both, each with the auth headers (the
/// token never goes in a URL). Direct play first; the HLS transcode is next when the file is too big for the
/// connection or its codecs don't fit.
library;

import 'dart:convert';

import '../../domain/media/media_models.dart';
import '../../l10n/l10n.dart';
import 'jellyfin_client.dart';
import 'jellyfin_models.dart';
import 'server_store.dart' show ServerPrefs;

enum JellyfinPlayMode {
  /// Direct play when the server says it works, then a direct stream (the server re-wraps the file into HLS and
  /// copies the codecs), a transcode otherwise.
  auto,

  /// The original file, or failing that a direct stream; never a re-encode.
  directStreamPreferred,

  /// Only the original file.
  directOnly,

  /// Only an HLS transcode (a slow connection or a codec the player can't open).
  transcodeOnly,
}

/// What this device can play and how much bandwidth to use.
class JellyfinPlayPrefs {
  const JellyfinPlayPrefs({
    this.mode = JellyfinPlayMode.auto,
    this.maxBitrate,
    this.containers = const ['mp4', 'm4v', 'mov', 'mkv', 'webm', 'avi', 'ts'],
    this.videoCodecs = const ['h264', 'hevc', 'vp9', 'av1', 'mpeg4', 'vp8'],
    this.audioCodecs = const ['aac', 'mp3', 'ac3', 'eac3', 'opus', 'flac', 'vorbis', 'dts', 'truehd', 'alac'],
    this.transcodeBitrate = 8000000,
    this.maxAudioChannels = 6,
  });

  final JellyfinPlayMode mode;

  /// The most bits per second the connection should carry (null for no cap); a source above it is transcoded.
  final int? maxBitrate;
  final List<String> containers;
  final List<String> videoCodecs;
  final List<String> audioCodecs;

  /// The video bitrate a transcode aims for when the server doesn't say.
  final int transcodeBitrate;
  final int maxAudioChannels;

  /// The picker's choices for the bitrate cap, in bits per second (null is "Auto", no cap).
  static const bitratePresets = <int?>[null, 120000000, 60000000, 40000000, 20000000, 10000000, 8000000, 4000000, 2000000, 1000000];

  /// "Auto", "20 Mbps", "800 kbps".
  static String bitrateLabel(int? bps) {
    if (bps == null) return currentL10n().serversModeAuto;
    return bps >= 1000000 ? '${(bps / 1000000).toStringAsFixed(bps % 1000000 == 0 ? 0 : 1)} Mbps' : '${bps ~/ 1000} kbps';
  }

  JellyfinPlayPrefs copyWith({JellyfinPlayMode? mode, Object? maxBitrate = _keep}) => JellyfinPlayPrefs(
        mode: mode ?? this.mode,
        maxBitrate: identical(maxBitrate, _keep) ? this.maxBitrate : maxBitrate as int?,
        containers: containers,
        videoCodecs: videoCodecs,
        audioCodecs: audioCodecs,
        transcodeBitrate: transcodeBitrate,
        maxAudioChannels: maxAudioChannels,
      );

  /// For the settings store.
  Map<String, Object?> toJson() => {'mode': mode.name, 'maxBitrate': maxBitrate};

  factory JellyfinPlayPrefs.fromJson(Map<String, Object?>? json) {
    final name = json?['mode'];
    final bitrate = json?['maxBitrate'];
    return JellyfinPlayPrefs(
      mode: JellyfinPlayMode.values.where((m) => m.name == name).firstOrNull ?? JellyfinPlayMode.auto,
      maxBitrate: bitrate is num && bitrate > 0 ? bitrate.toInt() : null,
    );
  }

  static const _keep = Object();
}

/// The play mode's name in the server's settings.
extension JellyfinPlayModeTitle on JellyfinPlayMode {
  String get title => switch (this) {
        JellyfinPlayMode.auto => currentL10n().serversModeAuto,
        JellyfinPlayMode.directOnly => currentL10n().serversModeOriginalOnly,
        JellyfinPlayMode.directStreamPreferred => currentL10n().serversModeDirectPreferred,
        JellyfinPlayMode.transcodeOnly => currentL10n().serversModeTranscode,
      };
}

/// Each server's [JellyfinPlayPrefs], kept with the server records (a device setting, not synced).
abstract final class JellyfinPlayPrefsStore {
  static String key(int sourceId) => 'jellyfin.play.$sourceId';

  static JellyfinPlayPrefs read(ServerPrefs prefs, int sourceId) {
    final raw = prefs.read(key(sourceId));
    if (raw == null || raw.isEmpty) return const JellyfinPlayPrefs();
    try {
      final json = jsonDecode(raw);
      return JellyfinPlayPrefs.fromJson(json is Map ? json.cast<String, Object?>() : null);
    } on FormatException {
      return const JellyfinPlayPrefs();
    }
  }

  static Future<void> write(ServerPrefs prefs, int sourceId, JellyfinPlayPrefs value) =>
      prefs.write(key(sourceId), jsonEncode(value.toJson()));
}

/// How a version reaches the player.
enum JellyfinPlayKind {
  directPlay('Original'),
  directStream('Direct stream'),
  transcode('Transcode');

  const JellyfinPlayKind(this.title);
  final String title;
}

/// One version of an item: how it plays and the URL to open.
class JellyfinResolvedStream {
  const JellyfinResolvedStream({
    required this.stream,
    required this.direct,
    required this.mediaSourceId,
    this.reasons = const [],
    JellyfinPlayKind? kind,
  }) : kind = kind ?? (direct ? JellyfinPlayKind.directPlay : JellyfinPlayKind.transcode);
  final MediaStream stream;

  /// True for the original file, false for an HLS direct stream or transcode.
  final bool direct;

  final JellyfinPlayKind kind;
  final String mediaSourceId;

  /// Why a transcode is needed (`TranscodeReasons`), for the version picker.
  final List<String> reasons;
}

class JellyfinResolved {
  const JellyfinResolved({this.playSessionId, required this.streams});
  final String? playSessionId;
  final List<JellyfinResolvedStream> streams;

  List<MediaStream> get playerStreams => [for (final s in streams) s.stream];
}

abstract final class JellyfinResolver {
  /// The device profile sent to `PlaybackInfo`.
  static Map<String, Object?> deviceProfile(JellyfinPlayPrefs prefs, {int? maxBitrate}) => {
        'DeviceProfile': {
          'Name': 'Yorin',
          'MaxStreamingBitrate': ?maxBitrate,
          'MusicStreamingTranscodingBitrate': 192000,
          'DirectPlayProfiles': [
            {
              'Container': prefs.containers.join(','),
              'Type': 'Video',
              'VideoCodec': prefs.videoCodecs.join(','),
              'AudioCodec': prefs.audioCodecs.join(','),
            },
          ],
          'TranscodingProfiles': [
            {
              'Container': 'ts',
              'Type': 'Video',
              'AudioCodec': 'aac,mp3',
              'VideoCodec': 'h264',
              'Protocol': 'hls',
              'Context': 'Streaming',
              'MaxAudioChannels': '${prefs.maxAudioChannels}',
              'MinSegments': '1',
              'BreakOnNonKeyFrames': true,
            },
          ],
          'CodecProfiles': const <Object?>[],
          'SubtitleProfiles': [
            {'Format': 'vtt', 'Method': 'External'},
            {'Format': 'srt', 'Method': 'External'},
            {'Format': 'ass', 'Method': 'External'},
            {'Format': 'ssa', 'Method': 'External'},
          ],
        },
      };

  /// An HLS master playlist URL for a transcode, for servers that gave no `TranscodingUrl`.
  static String transcodeUrl(
    String base,
    String item,
    String mediaSource, {
    required JellyfinPlayPrefs prefs,
    String? playSessionId,
    String? deviceId,
  }) {
    final query = <String>[
      'MediaSourceId=${JellyfinPaths.encode(mediaSource)}',
      'VideoCodec=h264',
      'AudioCodec=aac,mp3',
      'TranscodingMaxAudioChannels=${prefs.maxAudioChannels}',
      'VideoBitrate=${prefs.maxBitrate == null ? prefs.transcodeBitrate : (prefs.maxBitrate! * 0.9).toInt()}',
      'AudioBitrate=192000',
      'SegmentContainer=ts',
      'MinSegments=1',
      'BreakOnNonKeyFrames=true',
      'TranscodeReasons=ContainerBitrateExceedsLimit',
      if (playSessionId != null) 'PlaySessionId=${JellyfinPaths.encode(playSessionId)}',
      if (deviceId != null) 'DeviceId=${JellyfinPaths.encode(deviceId)}',
    ];
    return '$base/Videos/$item/master.m3u8?${query.join('&')}';
  }

  /// A server-given relative URL (`/videos/<id>/master.m3u8?…`) as an absolute one under [base] (which may carry a
  /// reverse-proxy path the server doesn't know about).
  static String absolute(String base, String url) {
    if (url.startsWith('http://') || url.startsWith('https://')) return url;
    return url.startsWith('/') ? '$base$url' : '$base/$url';
  }

  /// The streams for an answer to `PlaybackInfo`: per media source the direct one (when the server says it plays as
  /// is, or the mode forces it) and the transcode (when it says it must, or the mode forces it).
  static JellyfinResolved resolve({
    required String base,
    required String item,
    required Map<String, Object?> json,
    required Map<String, String> headers,
    required JellyfinPlayPrefs prefs,
    String? deviceId,
  }) {
    final session = JellyfinJson.text(json, 'PlaySessionId');
    final direct = {for (final s in JellyfinMapping.playbackInfo(base, item, json).streams) s.mediaSourceId: s};
    final out = <JellyfinResolvedStream>[];
    final transcodes = <JellyfinResolvedStream>[];
    final directStreams = <JellyfinResolvedStream>[];
    for (final source in JellyfinJson.objects(json, 'MediaSources')) {
      final id = JellyfinJson.text(source, 'Id');
      final base0 = id == null ? null : direct[id];
      if (id == null || base0 == null) continue;
      final cap = prefs.maxBitrate;
      final bitrate = JellyfinJson.int_(source, 'Bitrate');
      final overCap = cap != null && bitrate != null && bitrate > cap;
      final serverDirect = JellyfinJson.bool_(source, 'SupportsDirectPlay') ?? true;
      // The server judged the profile and the cap; an older one may not, so the cap is checked here too.
      final supportsDirect = serverDirect && !overCap;
      final supportsDirectStream = (JellyfinJson.bool_(source, 'SupportsDirectStream') ?? false) && !overCap;
      final supportsTranscode = JellyfinJson.bool_(source, 'SupportsTranscoding') ?? true;
      final url = JellyfinJson.text(source, 'TranscodingUrl');
      final streamUrl = JellyfinJson.text(source, 'DirectStreamUrl');
      final reasons = _reasons(url);
      final mode = prefs.mode;
      if (mode != JellyfinPlayMode.transcodeOnly && (supportsDirect || mode == JellyfinPlayMode.directOnly)) {
        out.add(JellyfinResolvedStream(stream: base0.mediaStream(headers), direct: true, mediaSourceId: id));
      }
      // Direct stream: the file's own codecs in another container, which the server remuxes on the fly.
      if ((mode == JellyfinPlayMode.auto || mode == JellyfinPlayMode.directStreamPreferred) &&
          !supportsDirect &&
          supportsDirectStream &&
          streamUrl != null) {
        final stream = MediaStream(
          url: absolute(base, streamUrl),
          quality: base0.quality,
          label: [currentL10n().serversDirectStream, ?base0.quality, ?base0.label].join(' · '),
          container: base0.mediaStream(headers).container,
          headers: headers,
          kind: StreamKind.raw,
          audioLang: base0.audioLangs.firstOrNull,
          subtitles: base0.mediaStream(headers).subtitles,
        );
        directStreams.add(JellyfinResolvedStream(
          stream: stream,
          direct: false,
          mediaSourceId: id,
          kind: JellyfinPlayKind.directStream,
        ));
      }
      final wantsTranscode = mode == JellyfinPlayMode.transcodeOnly ||
          ((mode == JellyfinPlayMode.auto || mode == JellyfinPlayMode.directStreamPreferred) && !supportsDirect && !supportsDirectStream);
      if (mode != JellyfinPlayMode.directOnly && supportsTranscode && (wantsTranscode || url != null)) {
        final target = url != null
            ? absolute(base, url)
            : transcodeUrl(base, item, id, prefs: prefs, playSessionId: session, deviceId: deviceId);
        final label = [
          currentL10n().serversModeTranscode,
          if (base0.quality != null) base0.quality!,
          if (base0.label != null) base0.label!,
        ].join(' · ');
        final stream = MediaStream(
          url: target,
          quality: base0.quality,
          label: label,
          container: StreamContainer.hls,
          headers: headers,
          kind: StreamKind.raw,
          audioLang: base0.audioLangs.firstOrNull,
          subtitles: [
            for (final s in base0.subtitles)
              SubtitleRef(url: s.url, label: s.label, lang: s.lang, format: 'vtt', isDefault: s.isDefault),
          ],
        );
        final resolved = JellyfinResolvedStream(stream: stream, direct: false, mediaSourceId: id, reasons: reasons);
        // A transcode the server insisted on takes the direct stream's place; an optional one goes after all directs.
        if (wantsTranscode) {
          out.add(resolved);
        } else {
          transcodes.add(resolved);
        }
      }
    }
    return JellyfinResolved(playSessionId: session, streams: [...out, ...directStreams, ...transcodes]);
  }

  static List<String> _reasons(String? url) {
    if (url == null) return const [];
    final query = Uri.tryParse(absolute('http://x', url))?.queryParameters ?? const {};
    final text = query['TranscodeReasons'] ?? query['transcodereasons'];
    return text == null || text.isEmpty ? const [] : text.split(',');
  }

  /// A readable line for a transcode reason, for the version picker.
  static String describeReason(String reason) => switch (reason) {
        'ContainerBitrateExceedsLimit' => currentL10n().serversReasonBitrate,
        'VideoCodecNotSupported' => currentL10n().serversReasonVideo,
        'AudioCodecNotSupported' => currentL10n().serversReasonAudio,
        'ContainerNotSupported' => currentL10n().serversReasonContainer,
        'SubtitleCodecNotSupported' => currentL10n().serversReasonSubtitle,
        _ => reason,
      };
}

extension JellyfinClientResolve on JellyfinClient {
  /// Asks the server how each version of [item] plays and returns the streams, direct play first.
  Future<JellyfinResolved> resolveStreams(String item, {JellyfinPlayPrefs prefs = const JellyfinPlayPrefs()}) async {
    final json = await playbackInfoFor(
      item,
      JellyfinResolver.deviceProfile(prefs, maxBitrate: prefs.maxBitrate),
      maxStreamingBitrate: prefs.maxBitrate,
    );
    return JellyfinResolver.resolve(
      base: base,
      item: item,
      json: json,
      headers: headers,
      prefs: prefs,
      deviceId: info.deviceId,
    );
  }
}
