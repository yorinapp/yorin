import 'package:media_kit/media_kit.dart';

import '../sources/runtime/http_client.dart' show SourceHttpClient;
import 'player_args.dart';
import 'stream_headers.dart';

/// The mpv calls a stream open needs. `MediaKitEngine` forwards them to media_kit's `NativePlayer`; tests record
/// them.
abstract interface class MpvTarget {
  Future<void> setProperty(String name, String value);

  Future<void> command(List<String> args);

  Future<void> openMedia(Media media);
}

/// The only way a stream reaches mpv. Every [Media] is built here with the stream's normalised headers, and the same
/// headers are applied as mpv properties before the open, so nothing plays a remote URL without them
/// (docs/flutter-rewrite.md section 4).
class StreamOpener {
  const StreamOpener();

  /// The User-Agent when a stream gives none: the app's Safari one, set every time so one show's agent does not leak
  /// into the next. Never mpv's "libmpv" (some anime CDNs and hosters refuse it) and never empty: FFmpeg then sends an
  /// empty `User-Agent:` header, which archive.org answers with 460 (a CloudStream Internet Archive stream that iOS,
  /// on AVPlayer, plays).
  static String get defaultUserAgent => SourceHttpClient.defaultUserAgent;

  /// True for `http(s)://` URLs, the only ones headers are sent with. Local files and `content://` go bare.
  static bool isRemote(String url) {
    final lower = url.trimLeft().toLowerCase();
    return lower.startsWith('http://') || lower.startsWith('https://');
  }

  /// The normalised headers [args] will be opened with (empty for a local file).
  Map<String, String> headersFor(PlayerArgs args) =>
      isRemote(args.url) ? StreamHeaders.normalise(args.headers) : const {};

  /// The [Media] for [args]. Its `httpHeaders` (which media_kit writes to `http-header-fields` when the file loads)
  /// are every normalised header except the User-Agent and Referer: those go only to mpv's `user-agent` and
  /// `referrer` properties, as on iOS. FFmpeg adds the `referrer` property as a Referer header even when the header
  /// list has one, so sending it both ways gave `Referer: a,a` and a 403 on the device check.
  ///
  /// Always a map, never null: media_kit fills a null from a static cache keyed by URL, so a bare open of a URL
  /// opened before would silently reuse that stream's headers.
  Media media(PlayerArgs args) {
    final fields = {
      for (final MapEntry(:key, :value) in headersFor(args).entries)
        if (!_propertyHeaders.contains(key.toLowerCase())) key: value,
    };
    return Media(
      args.url,
      httpHeaders: Map.unmodifiable(fields),
      start: args.start > Duration.zero ? args.start : null,
    );
  }

  static const _propertyHeaders = {'user-agent', 'referer'};

  /// The header properties, in the order they are set: everything reset first (a previous stream's headers must
  /// not carry over), then the User-Agent and Referer properties.
  List<(String, String)> properties(PlayerArgs args) {
    final mpv = MpvHeaders.from(headersFor(args));
    return [
      ('http-header-fields', ''),
      ('user-agent', mpv.userAgent ?? defaultUserAgent),
      ('referrer', mpv.referrer ?? ''),
    ];
  }

  /// Applies the headers to [target], then opens the stream, then adds [PlayerArgs.subtitles].
  Future<void> open(PlayerArgs args, MpvTarget target) async {
    for (final (name, value) in properties(args)) {
      await target.setProperty(name, value);
    }
    // One entry per header through change-list: a string list set as one value would split at the commas inside
    // User-Agents and cookies.
    for (final field in MpvHeaders.from(headersFor(args)).fields) {
      await target.command(['change-list', 'http-header-fields', 'append', field]);
    }
    await target.openMedia(media(args));
    for (final subtitle in args.subtitles) {
      await target.command(subAdd(subtitle));
    }
  }

  /// mpv's `sub-add <url> <select|auto> <title> <lang>`.
  static List<String> subAdd(PlayerSubtitle subtitle) => [
        'sub-add',
        subtitle.url,
        subtitle.selected ? 'select' : 'auto',
        subtitle.title ?? '',
        subtitle.language ?? '',
      ];
}
