import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../domain/media/media_models.dart';

/// What the first request of a stream found.
sealed class StreamVerdict {
  const StreamVerdict();
}

/// The stream is this container.
class StreamIsContainer extends StreamVerdict {
  const StreamIsContainer(this.container);

  final StreamContainer container;

  @override
  bool operator ==(Object other) => other is StreamIsContainer && other.container == container;

  @override
  int get hashCode => container.hashCode;
}

/// A web page, not media: the host refused the request or sent its error page.
class StreamIsHtml extends StreamVerdict {
  const StreamIsHtml();

  @override
  bool operator ==(Object other) => other is StreamIsHtml;

  @override
  int get hashCode => 1;
}

/// The host answered with an error status.
class StreamRefused extends StreamVerdict {
  const StreamRefused(this.code);

  final int code;

  @override
  bool operator ==(Object other) => other is StreamRefused && other.code == code;

  @override
  int get hashCode => code;
}

/// Nothing to go on: the player decides by itself.
class StreamUnknown extends StreamVerdict {
  const StreamUnknown();

  @override
  bool operator ==(Object other) => other is StreamUnknown;

  @override
  int get hashCode => 2;
}

/// The error text the player model shows for a web page answer (Android `NOT_A_VIDEO`).
const notAVideo = 'NOT_A_VIDEO';

/// Tells what a stream is from what its server answered, for URLs that say nothing (no extension, a redirector).
/// A port of Android's `StreamSniffer` (`mihon/feature/media/core/StreamSniffer.kt`): the Content-Type is trusted
/// first, the first bytes second; an HTML page is reported apart so a blocked request (a Cloudflare or error page)
/// isn't tried as a video.
abstract final class StreamSniffer {
  static const probeBytes = 2048;
  static const _maxText = 64;

  /// Statuses that mean the host won't serve the stream (others, such as 416 for the probe's Range, say nothing).
  static const _refusals = {401, 403, 404, 410, 429};
  static const _mp4Boxes = {'ftyp', 'moov', 'mdat', 'free', 'styp'};
  static const _blank = {0xFEFF, 0x20, 0x0D, 0x0A, 0x09};

  /// The container a Content-Type names, or null when it names none.
  static StreamContainer? fromContentType(String? contentType) {
    final type = (contentType ?? '').split(';').first.trim().toLowerCase();
    if (type.isEmpty) return null;
    if (type == 'application/vnd.apple.mpegurl' ||
        type == 'application/x-mpegurl' ||
        type == 'audio/mpegurl' ||
        type == 'audio/x-mpegurl') {
      return StreamContainer.hls;
    }
    if (type == 'video/mp4' || type == 'video/quicktime' || type == 'video/x-m4v') return StreamContainer.mp4;
    if (type == 'video/x-matroska' || type == 'video/webm') return StreamContainer.mkv;
    return null;
  }

  static String _head(List<int> head) {
    final text = latin1.decode(head.length > _maxText ? head.sublist(0, _maxText) : head);
    var start = 0;
    while (start < text.length && _blank.contains(text.codeUnitAt(start))) {
      start++;
    }
    return text.substring(start);
  }

  /// The container the first bytes of the body show, or null when they show none.
  static StreamContainer? fromBytes(List<int> head) {
    if (_head(head).startsWith('#EXTM3U')) return StreamContainer.hls;
    // MKV and WebM begin with the EBML magic.
    if (head.length >= 4 && head[0] == 0x1A && head[1] == 0x45 && head[2] == 0xDF && head[3] == 0xA3) {
      return StreamContainer.mkv;
    }
    // ISO base media: a size, then "ftyp" (or "moov"/"mdat"/"free" when the file starts there).
    if (head.length >= 8 && _mp4Boxes.contains(latin1.decode(head.sublist(4, 8)))) return StreamContainer.mp4;
    return null;
  }

  static bool _looksLikeHtml(List<int> head) {
    final text = _head(head).toLowerCase();
    return text.startsWith('<!doctype html') ||
        text.startsWith('<html') ||
        text.startsWith('<head') ||
        text.startsWith('<body');
  }

  /// Combines the answer's status, Content-Type and first bytes.
  static StreamVerdict verdict(int code, String? contentType, List<int> head) {
    if (_refusals.contains(code) || code >= 500) return StreamRefused(code);
    if (code >= 400) return const StreamUnknown();
    final fromHead = fromBytes(head);
    if (fromHead != null) return StreamIsContainer(fromHead);
    if (_looksLikeHtml(head) || (contentType ?? '').split(';').first.trim().toLowerCase() == 'text/html') {
      return const StreamIsHtml();
    }
    if (code >= 200 && code <= 299) {
      final fromType = fromContentType(contentType);
      if (fromType != null) return StreamIsContainer(fromType);
    }
    return const StreamUnknown();
  }

  /// Asks the host for the first [probeBytes] of [url] (a ranged GET with the stream's own [headers]). Unknown when
  /// the host can't be asked, so the player tries on its own.
  static Future<StreamVerdict> probe(
    String url,
    Map<String, String> headers, {
    Duration timeout = const Duration(seconds: 15),
  }) async {
    final client = HttpClient()..connectionTimeout = timeout;
    try {
      final request = await client.getUrl(Uri.parse(url)).timeout(timeout);
      headers.forEach(request.headers.set);
      request.headers.set(HttpHeaders.rangeHeader, 'bytes=0-${probeBytes - 1}');
      final response = await request.close().timeout(timeout);
      final builder = BytesBuilder(copy: false);
      if (response.statusCode < 400) {
        await for (final chunk in response.timeout(timeout)) {
          builder.add(chunk);
          if (builder.length >= probeBytes) break;
        }
      } else {
        await response.drain<void>().timeout(timeout, onTimeout: () {});
      }
      final bytes = builder.takeBytes();
      final head = bytes.length > probeBytes ? Uint8List.sublistView(bytes, 0, probeBytes) : bytes;
      return verdict(response.statusCode, response.headers.value(HttpHeaders.contentTypeHeader), head);
    } on Object {
      return const StreamUnknown();
    } finally {
      client.close(force: true);
    }
  }
}
