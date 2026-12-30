/// What "Download from…" may offer (port of `MediaCore/DownloadSources.swift`): web streams (HTTP files and HLS) and
/// debrid links (TorBox placeholders, resolved to HTTPS when the download starts). Peer-to-peer torrents never
/// download; MKV doesn't play offline.
library;

import '../../../domain/media/media.dart';
import 'torbox.dart';
import '../../../l10n/l10n.dart';

sealed class DownloadUnavailable {
  const DownloadUnavailable();

  String get title => currentL10n().mediaNoDownloadableStream;
  String get message;
}

/// No add-on or source answered with a stream at all.
class NoStreams extends DownloadUnavailable {
  const NoStreams();
  @override
  String get message => currentL10n().mediaNoStreamForThis;
}

/// Only torrents (peer to peer), [count] of them.
class OnlyTorrents extends DownloadUnavailable {
  const OnlyTorrents(this.count);
  final int count;
  @override
  String get message => currentL10n().mediaOnlyTorrents(count);
}

/// Streams exist but are all MKV or another format that can't be saved.
class UnsupportedFormats extends DownloadUnavailable {
  const UnsupportedFormats(this.count);
  final int count;
  @override
  String get message => currentL10n().mediaUnsupportedFormats(count);
}

abstract final class DownloadSources {
  /// The debrid placeholder scheme; resolved before the download plans its files.
  static bool isDebridPlaceholder(String url) => TorBoxStreams.isPlaceholder(url);

  /// A `magnet:` link or a torrent the player would stream peer to peer (`yorin-torrent://`).
  static bool isTorrent(String url) {
    final lower = url.toLowerCase();
    return lower.startsWith('magnet:') || lower.startsWith('yorin-torrent://');
  }

  static bool isDownloadable(MediaStream stream) {
    if (isTorrent(stream.url)) return false;
    if (isDebridPlaceholder(stream.url)) return stream.container != StreamContainer.mkv;
    return DownloadStreamChoice.isDownloadable(stream);
  }

  /// Null when something can be downloaded; otherwise why not. [torrents] counts torrents an add-on returned apart from
  /// [streams] (Stremio keeps them separate).
  static DownloadUnavailable? unavailable(List<MediaStream> streams, {int torrents = 0}) {
    if (streams.any(isDownloadable)) return null;
    final torrentStreams = streams.where((s) => isTorrent(s.url)).length;
    final others = streams.length - torrentStreams;
    if (others > 0) return UnsupportedFormats(others);
    final torrentCount = torrents + torrentStreams;
    return torrentCount > 0 ? OnlyTorrents(torrentCount) : const NoStreams();
  }

  /// The downloadable streams with the remembered source's first (its label, or the add-on behind a TorBox label),
  /// otherwise in the given order.
  static List<MediaStream> preferring(String? remembered, List<MediaStream> streams) {
    final usable = streams.where(isDownloadable).toList();
    if (remembered == null || remembered.isEmpty) return usable;
    final key = sourceKey(remembered);
    bool same(MediaStream s) => s.label != null && sourceKey(s.label!) == key;
    return [...usable.where(same), ...usable.where((s) => !same(s))];
  }

  /// The source a stream label names: the label itself, without "TorBox · " so a debrid link and the add-on's own web
  /// stream count as one source.
  static String sourceKey(String label) {
    final prefix = TorBoxStreams.label('');
    final trimmed = label.startsWith(prefix) ? label.substring(prefix.length) : label;
    return trimmed.trim().toLowerCase();
  }
}
