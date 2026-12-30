import 'player_args.dart';
import 'player_settings.dart' show PlayerEnginePreference;

/// Which engine plays a stream. [system] is AVPlayer on iOS and Media3 ExoPlayer on Android (`video_player`'s backends);
/// [mpv] is libmpv through media_kit.
enum PlaybackEngineKind { system, mpv }

/// Which engine opens an item, and whether a failed system load is worth another try on mpv (iOS
/// `PlaybackEngineRouter`; Android's native player is Media3 only, so there MKV and WebM stay on the system engine).
abstract final class PlaybackEngineRouter {
  /// File types AVPlayer never opens.
  static const mpvExtensionsIos = {'mkv', 'webm', 'avi', 'flv', 'wmv', 'ogv'};

  /// File types Media3 never opens (it plays MKV and WebM).
  static const mpvExtensionsAndroid = {'avi', 'flv', 'wmv', 'ogv'};

  static const styledSubtitleFormats = {'ass', 'ssa'};

  /// [hasSystemEngine] is false off iOS and Android (desktop plays everything on mpv).
  static PlaybackEngineKind engine(
    PlayerArgs args, {
    required PlayerEnginePreference preference,
    required bool ios,
    bool hasSystemEngine = true,
  }) {
    if (!hasSystemEngine) return PlaybackEngineKind.mpv;
    switch (preference) {
      case PlayerEnginePreference.avPlayer:
        return PlaybackEngineKind.system;
      case PlayerEnginePreference.mpv:
        return PlaybackEngineKind.mpv;
      case PlayerEnginePreference.automatic:
        break;
    }
    // mpv waits for a torrent's first bytes (its network timeout follows `waitsForPeers`).
    if ((ios && args.isMkv) || needsMpv(args.originalUrl ?? args.url, ios: ios) || args.styledSubtitles || args.waitsForPeers) {
      return PlaybackEngineKind.mpv;
    }
    return PlaybackEngineKind.system;
  }

  /// Automatic only: the system engine failed before the item was ready, for a reason other than the network.
  static bool fallsBackToMpv({
    required PlayerEnginePreference preference,
    required bool failedBeforeReady,
    required bool networkError,
  }) => preference == PlayerEnginePreference.automatic && failedBeforeReady && !networkError;

  static bool needsMpv(String url, {required bool ios}) {
    final path = (Uri.tryParse(url)?.path ?? url).toLowerCase();
    final dot = path.lastIndexOf('.');
    if (dot < 0 || dot == path.length - 1) return false;
    return (ios ? mpvExtensionsIos : mpvExtensionsAndroid).contains(path.substring(dot + 1));
  }

  /// A failure another engine would repeat: the probe's web page (`NOT_A_VIDEO`) or the host's refusal (`HTTP 403`).
  static bool isHostRefusal(String? message) {
    final text = message ?? '';
    return text == 'NOT_A_VIDEO' || RegExp(r'^HTTP \d{3}$').hasMatch(text);
  }

  /// Whether a player error text is the network's (offline, timeout, host unreachable): another engine would fail too.
  static bool isNetworkError(String? message) {
    final text = (message ?? '').toLowerCase();
    return RegExp(
      r'network|offline|internet connection|timed out|timeout|unreachable|connection (was )?(lost|refused|reset)|'
      r'unknownhost|unable to resolve|sockettimeout|connectexception|nsurlerrordomain|-100[1-9]|-1200',
    ).hasMatch(text);
  }
}
