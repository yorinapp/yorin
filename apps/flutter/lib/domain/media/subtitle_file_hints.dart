/// What subtitle add-ons match a release by (`docs/streaming-reliability.md`, "Subtitles"): the video's file name (the
/// add-on's, else the stream URL's last path segment), its size and its OpenSubtitles hash.
library;

/// The file hints sent with a subtitle request, as Stremio's `videoHash`, `videoSize` and `filename` extras.
class SubtitleFileHints {
  const SubtitleFileHints({this.filename, this.videoSize, this.videoHash});

  final String? filename;
  final int? videoSize;
  final String? videoHash;

  bool get isEmpty => filename == null && videoSize == null && videoHash == null;

  /// File extensions a stream URL's last segment must have to count as the video's file name.
  static const videoExtensions = {'mkv', 'mp4', 'avi', 'webm', 'mov', 'm4v', 'ts', 'wmv', 'flv', 'mpg', 'mpeg'};

  /// The video's file name from a stream URL: its last path segment, decoded, when it ends in a video extension.
  static String? filenameFromUrl(String url) {
    final uri = Uri.tryParse(url);
    if (uri == null || uri.pathSegments.isEmpty) return null;
    final last = uri.pathSegments.last;
    final dot = last.lastIndexOf('.');
    if (dot <= 0 || !videoExtensions.contains(last.substring(dot + 1).toLowerCase())) return null;
    try {
      return Uri.decodeComponent(last);
    } on ArgumentError {
      return last;
    }
  }

  /// `videoHash=…&videoSize=…&filename=…`, each encoded, empty when there is nothing to send.
  String get extraSegment => [
    if (videoHash != null) 'videoHash=${Uri.encodeComponent(videoHash!)}',
    if (videoSize != null) 'videoSize=$videoSize',
    if (filename != null) 'filename=${Uri.encodeComponent(filename!)}',
  ].join('&');
}

/// The OpenSubtitles hash: the file size plus the first and last 64 KiB read as little-endian 64-bit words, summed
/// modulo 2^64, as 16 hex digits.
abstract final class OpenSubtitlesHash {
  static const chunk = 65536;

  /// [head] is the first [chunk] bytes and [tail] the last [chunk] (fewer for a small file). Null for a file shorter
  /// than one chunk, which OpenSubtitles doesn't hash.
  static String? compute({required int size, required List<int> head, required List<int> tail}) {
    if (size < chunk || head.length < chunk || tail.length < chunk) return null;
    // Two 32-bit halves, so the sum wraps at 2^64 on every platform.
    var lo = size & 0xFFFFFFFF;
    var hi = (size ~/ 0x100000000) & 0xFFFFFFFF;
    void add(List<int> bytes) {
      for (var i = 0; i + 8 <= chunk; i += 8) {
        final wordLo = bytes[i] | bytes[i + 1] << 8 | bytes[i + 2] << 16 | bytes[i + 3] << 24;
        final wordHi = bytes[i + 4] | bytes[i + 5] << 8 | bytes[i + 6] << 16 | bytes[i + 7] << 24;
        final sumLo = lo + (wordLo & 0xFFFFFFFF);
        lo = sumLo & 0xFFFFFFFF;
        hi = (hi + (wordHi & 0xFFFFFFFF) + (sumLo >> 32)) & 0xFFFFFFFF;
      }
    }

    add(head);
    add(tail);
    return hi.toRadixString(16).padLeft(8, '0') + lo.toRadixString(16).padLeft(8, '0');
  }
}
