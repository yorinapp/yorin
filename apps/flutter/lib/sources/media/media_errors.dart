import '../../l10n/l10n.dart';

/// A site showed a Cloudflare or captcha check. The runtime never solves it (house rule): the app offers "Open in
/// WebView" at [url], and after the user passes the check, the WebView's cookies (copied into the shared cookie
/// store) and User-Agent go with this source's later requests.
class ChallengeRequired implements Exception {
  ChallengeRequired(this.host) : url = Uri.tryParse('https://$host/') ?? Uri.parse('https://invalid.invalid/');

  final String host;

  /// `https://<host>/`, the page to open in the WebView.
  final Uri url;

  @override
  String toString() => '$host is showing a Cloudflare or captcha check. Open it in the WebView to continue.';

  @override
  bool operator ==(Object other) => other is ChallengeRequired && other.host == host;

  @override
  int get hashCode => host.hashCode;
}

/// A call failed inside the source's script: [message] is the first line of what it said.
class MediaSourceException implements Exception {
  const MediaSourceException({required this.method, required this.message, this.details});
  final String method;
  final String message;

  /// The script's stack and the rest of the message, when it gave one.
  final String? details;

  @override
  String toString() => message;
}

enum MediaRuntimeFailure { load, unsupportedApi, integrity, timeout, invalidResult, repository, notInstalled }

/// Everything else the media runtime can fail with.
class MediaRuntimeException implements Exception {
  const MediaRuntimeException(this.failure, this.message);

  factory MediaRuntimeException.load(String message) =>
      MediaRuntimeException(MediaRuntimeFailure.load, currentL10n().coreMediaSourceLoadFailed(message));

  factory MediaRuntimeException.unsupportedApi(int required, int available) => MediaRuntimeException(
        MediaRuntimeFailure.unsupportedApi,
        currentL10n().coreMediaSourceApi(required, available),
      );

  factory MediaRuntimeException.integrity(String expected, String actual) => MediaRuntimeException(
        MediaRuntimeFailure.integrity,
        currentL10n().coreMediaSourceIntegrity(_short(expected), _short(actual)),
      );

  factory MediaRuntimeException.timeout(String method, Duration limit) =>
      MediaRuntimeException(MediaRuntimeFailure.timeout, '$method took longer than ${limit.inSeconds} s.');

  factory MediaRuntimeException.invalidResult(String method, String reason) =>
      MediaRuntimeException(MediaRuntimeFailure.invalidResult, '$method returned unexpected data: $reason');

  factory MediaRuntimeException.repository(String message) =>
      MediaRuntimeException(MediaRuntimeFailure.repository, message);

  factory MediaRuntimeException.notInstalled(int id) =>
      MediaRuntimeException(MediaRuntimeFailure.notInstalled, currentL10n().coreMediaSourceNotInstalled(id));

  final MediaRuntimeFailure failure;
  final String message;

  static String _short(String hash) => hash.length > 12 ? hash.substring(0, 12) : hash;

  @override
  String toString() => message;
}

/// The calling screen went away: the script's late answer is dropped.
class MediaCallCancelled implements Exception {
  const MediaCallCancelled();

  @override
  String toString() => 'cancelled';
}

/// Maps an `invoke` error string (docs/MEDIA-HOST.md "Errors") to a Dart error.
Exception mediaErrorFromMessage(String message, String method) {
  const challengePrefix = 'challenge: ';
  if (message.startsWith(challengePrefix)) {
    final host = message.substring(challengePrefix.length).split(' ').first;
    if (host.isNotEmpty) return ChallengeRequired(host);
  }
  final newline = message.indexOf('\n');
  final head = newline < 0 ? message : message.substring(0, newline);
  final details = newline < 0 ? null : message.substring(newline + 1);
  final marker = ' $method failed: ';
  final at = head.indexOf(marker);
  return MediaSourceException(
    method: method,
    message: at >= 0 ? head.substring(at + marker.length) : head,
    details: details,
  );
}
