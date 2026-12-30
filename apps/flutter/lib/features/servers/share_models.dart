/// Shared folders, WebDAV and SMB (port of `MediaCore/Shares/ShareURL.swift` and `ShareListing.swift`;
/// `contracts/fixtures/webdav/expected.json` is the answer key). Plain Dart.
library;

import 'dart:convert';

import '../../l10n/l10n.dart';
import '../../sources/runtime/source_ids.dart';

enum ShareKind {
  webdav('WebDAV'),
  smb('SMB');

  const ShareKind(this.title);
  final String title;

  static ShareKind fromRaw(String? raw) => raw == 'smb' ? smb : webdav;
}

/// An SMB address split up: `smb://host[:port]/share[/path]`.
class SmbAddress {
  const SmbAddress({required this.url, required this.host, required this.share, required this.path});

  /// `smb://host[:port]/share[/path]` (no trailing slash).
  final String url;

  /// `host` or `host:port`, lower-cased.
  final String host;
  final String share;

  /// The folder inside the share the user typed (`/` for its root).
  final String path;

  String get hostName => ShareUrl.hostOfAuthority(host);

  int? get port => host.contains(':') ? int.tryParse(host.split(':').last) : null;
}

sealed class ShareError implements Exception {
  const ShareError();

  static const unauthorized = ShareUnauthorized();
  static const notFound = ShareNotFound();
  static const notWebDav = ShareNotWebDav();
  static const invalidAddress = ShareInvalidAddress();

  String get message;

  @override
  String toString() => message;
}

class ShareUnauthorized extends ShareError {
  const ShareUnauthorized();
  @override
  String get message => currentL10n().serversWrongPassword;
}

class ShareNotFound extends ShareError {
  const ShareNotFound();
  @override
  String get message => currentL10n().serversFolderGone;
}

class ShareNotWebDav extends ShareError {
  const ShareNotWebDav();
  @override
  String get message => currentL10n().serversNoWebdav;
}

class ShareInvalidAddress extends ShareError {
  const ShareInvalidAddress();
  @override
  String get message => currentL10n().serversBadShareAddress;
}

class ShareHttpError extends ShareError {
  const ShareHttpError(this.status);
  final int status;
  @override
  String get message => currentL10n().serversHttpStatus(status);
}

/// A share that can't be used right now (SMB without its plugin, a message from the SMB library).
class ShareMessage extends ShareError {
  const ShareMessage(this.message);
  @override
  final String message;
}

abstract final class ShareUrl {
  /// `md5("<kind>/<url>/<user>")` as a Tachiyomi source id, the rule the Stremio and Jellyfin source ids follow.
  static int sourceId(ShareKind kind, String url, String user) => md5SourceId('${kind.name}/$url/$user');

  /// A typed WebDAV address as the base URL every request starts from: trimmed; `dav(s)://` and `webdav(s)://` read
  /// as http(s); no scheme gives `http://` on a home network, else `https://`; http(s) only; scheme and host
  /// lower-cased; a `user:password@` part, the query and the fragment dropped; each path segment percent-encoded once;
  /// no trailing slash.
  static String? normalizeWebDav(String input) {
    final raw = input.trim();
    if (raw.isEmpty) return null;
    var scheme = '';
    var rest = raw;
    final schemeEnd = raw.indexOf('://');
    if (schemeEnd >= 0) {
      scheme = raw.substring(0, schemeEnd).toLowerCase();
      rest = raw.substring(schemeEnd + 3);
    }
    final cut = rest.indexOf(RegExp('[?#]'));
    if (cut >= 0) rest = rest.substring(0, cut);
    String authority;
    var path = '';
    final slash = rest.indexOf('/');
    if (slash >= 0) {
      authority = rest.substring(0, slash);
      path = rest.substring(slash);
    } else {
      authority = rest;
    }
    authority = authority.split('@').last.toLowerCase();
    if (authority.isEmpty || authority.contains(RegExp(r'\s'))) return null;
    switch (scheme) {
      case '':
        scheme = isHomeNetwork(authority) ? 'http' : 'https';
      case 'http' || 'dav' || 'webdav':
        scheme = 'http';
      case 'https' || 'davs' || 'webdavs':
        scheme = 'https';
      default:
        return null;
    }
    final encoded = [
      for (final part in path.split('/'))
        if (part.isNotEmpty) '/${encodeSegment(decodePercent(part))}',
    ].join();
    return '$scheme://$authority$encoded';
  }

  /// A typed SMB address: `smb://host/share/path`, `host/share`, or `\\host\share\path`; host lower-cased, a `user@`
  /// part dropped, no trailing slash. Null without a share name or with another scheme.
  static SmbAddress? normalizeSmb(String input) {
    var raw = input.trim();
    if (raw.startsWith(r'\\')) {
      raw = raw.substring(2).replaceAll(r'\', '/');
    } else {
      final schemeEnd = raw.indexOf('://');
      if (schemeEnd >= 0) {
        if (raw.substring(0, schemeEnd).toLowerCase() != 'smb') return null;
        raw = raw.substring(schemeEnd + 3);
      }
    }
    final parts = [
      for (final p in raw.split('/'))
        if (p.isNotEmpty) p,
    ];
    if (parts.length < 2) return null;
    final host = parts[0].split('@').last.toLowerCase();
    if (host.isEmpty || host.contains(RegExp(r'\s'))) return null;
    final share = parts[1];
    final rest = parts.skip(2).toList();
    final path = rest.isEmpty ? '/' : '/${rest.join('/')}';
    final url = 'smb://$host/$share${rest.isEmpty ? '' : path}';
    return SmbAddress(url: url, host: host, share: share, path: path);
  }

  static bool isHomeNetwork(String authority) {
    final host = hostOfAuthority(authority);
    if (host == 'localhost' || host.endsWith('.local') || host.endsWith('.lan')) return true;
    final parts = host.split('.');
    final numbers = [for (final p in parts) int.tryParse(p)];
    if (parts.length != 4 || numbers.any((n) => n == null || n < 0 || n > 255)) return false;
    final a = numbers[0]!;
    final b = numbers[1]!;
    return a == 10 || (a == 192 && b == 168) || a == 127 || (a == 172 && b >= 16 && b <= 31);
  }

  static String hostOfAuthority(String authority) {
    final stripped = authority.split('@').last;
    final colon = stripped.lastIndexOf(':');
    if (colon >= 0) {
      final port = stripped.substring(colon + 1);
      if (port.isNotEmpty && port.codeUnits.every((c) => c >= 0x30 && c <= 0x39)) return stripped.substring(0, colon);
    }
    return stripped;
  }

  /// The name a new share gets: its host, without a port.
  static String shareName(String url) {
    final schemeEnd = url.indexOf('://');
    final rest = schemeEnd >= 0 ? url.substring(schemeEnd + 3) : url;
    final slash = rest.indexOf('/');
    return hostOfAuthority(slash >= 0 ? rest.substring(0, slash) : rest);
  }

  /// `Basic base64(user:password)` (UTF-8), or null for a share without an account.
  static String? basicAuth(String user, String password) =>
      user.isEmpty && password.isEmpty ? null : 'Basic ${base64.encode(utf8.encode('$user:$password'))}';

  /// The URL of a path inside a WebDAV share: each segment percent-encoded; a folder ends with `/`.
  static String fileUrl(String base, String path, {bool folder = false}) {
    final joined = [
      for (final s in path.split('/'))
        if (s.isNotEmpty) encodeSegment(s),
    ];
    var url = '$base/${joined.join('/')}';
    if (folder && joined.isNotEmpty) url += '/';
    return url;
  }

  static final _unreserved = RegExp(r'[A-Za-z0-9\-._~]');

  /// Everything but `A-Z a-z 0-9 - . _ ~`, as UTF-8.
  static String encodeSegment(String s) {
    final out = StringBuffer();
    for (final byte in utf8.encode(s)) {
      if (byte < 0x80 && _unreserved.hasMatch(String.fromCharCode(byte))) {
        out.writeCharCode(byte);
      } else {
        out.write('%${byte.toRadixString(16).toUpperCase().padLeft(2, '0')}');
      }
    }
    return out.toString();
  }

  /// Decodes `%XX` escapes as UTF-8 (a `+` stays a `+`; a stray `%` stays as typed).
  static String decodePercent(String s) {
    final bytes = utf8.encode(s);
    final out = <int>[];
    var i = 0;
    while (i < bytes.length) {
      if (bytes[i] == 0x25 && i + 2 < bytes.length) {
        final high = _hex(bytes[i + 1]);
        final low = _hex(bytes[i + 2]);
        if (high != null && low != null) {
          out.add(high * 16 + low);
          i += 3;
          continue;
        }
      }
      out.add(bytes[i]);
      i++;
    }
    return utf8.decode(out, allowMalformed: true);
  }

  static int? _hex(int b) {
    if (b >= 0x30 && b <= 0x39) return b - 0x30;
    if (b >= 0x61 && b <= 0x66) return b - 0x61 + 10;
    if (b >= 0x41 && b <= 0x46) return b - 0x41 + 10;
    return null;
  }
}

/// A subtitle file next to a video with the same base name (`Movie.srt`, `Movie.en.srt`).
class ShareSubtitle {
  const ShareSubtitle({required this.name, required this.path, this.lang});
  final String name;
  final String path;

  /// The part between the video's base name and the extension (`en` in `Movie.en.srt`).
  final String? lang;

  /// `srt`, `ass` (also for `.ssa`) or `vtt`.
  String get format {
    final ext = ShareListing.fileExtension(name) ?? '';
    return ext == 'ssa' ? 'ass' : ext;
  }
}

/// A folder or a video file in a share. [path] is the decoded path inside the share (`/Movies/Alien.mkv`).
class ShareEntry {
  const ShareEntry({
    required this.name,
    required this.path,
    required this.folder,
    this.size,
    this.subtitles = const [],
  });

  final String name;
  final String path;
  final bool folder;
  final int? size;
  final List<ShareSubtitle> subtitles;

  String get id => path;

  /// The title a video gets in the library.
  String get title => folder ? name : ShareListing.fileTitle(name);
}

/// One entry as a server lists it, before the rules.
class ShareRawEntry {
  const ShareRawEntry({required this.name, required this.folder, this.size});
  final String name;
  final bool folder;
  final int? size;
}

/// The folder rules every platform shares (WebDAV and SMB): hidden entries are left out, folders and video files show
/// (folders first, natural sort by name), subtitles with the video's base name ride along with it, and a file's title
/// is cleaned up from its name.
abstract final class ShareListing {
  static const videoExtensions = {'mkv', 'mp4', 'webm', 'avi', 'm4v', 'mov', 'ts'};
  static const subtitleExtensions = {'srt', 'ass', 'ssa', 'vtt'};

  /// NAS bookkeeping folders, left out like dot files.
  static const _hidden = {'@eadir', '#recycle', '#snapshot', r'$recycle.bin', 'system volume information', 'lost+found'};

  /// The lower-cased extension after the last dot.
  static String? fileExtension(String name) {
    final dot = name.lastIndexOf('.');
    if (dot <= 0) return null;
    final ext = name.substring(dot + 1);
    return ext.isEmpty ? null : ext.toLowerCase();
  }

  static String stem(String name) {
    if (fileExtension(name) == null) return name;
    return name.substring(0, name.lastIndexOf('.'));
  }

  static bool isVideo(String name) => videoExtensions.contains(fileExtension(name));

  static bool isSubtitle(String name) => subtitleExtensions.contains(fileExtension(name));

  static bool isHidden(String name) => name.startsWith('.') || _hidden.contains(name.toLowerCase());

  /// `folder` + `/` + `name` (`/` is the root).
  static String childPath(String folder, String name) {
    var base = folder;
    while (base.endsWith('/')) {
      base = base.substring(0, base.length - 1);
    }
    return '$base/$name';
  }

  /// The parent folder of a path (`/` for a top-level entry).
  static String parentPath(String path) {
    var p = path;
    while (p.endsWith('/')) {
      p = p.substring(0, p.length - 1);
    }
    final slash = p.lastIndexOf('/');
    if (slash <= 0) return '/';
    return p.substring(0, slash);
  }

  static String lastSegment(String path) {
    final parts = [
      for (final s in path.split('/'))
        if (s.isNotEmpty) s,
    ];
    return parts.isEmpty ? '' : parts.last;
  }

  /// Applies the rules to a folder's raw entries.
  static List<ShareEntry> build(String folder, List<ShareRawEntry> raw) {
    final visible = [
      for (final r in raw)
        if (!isHidden(r.name)) r,
    ];
    final subs = [
      for (final r in visible)
        if (!r.folder && isSubtitle(r.name)) r,
    ]..sort((a, b) => naturalCompare(a.name, b.name));
    final folders = [
      for (final r in visible)
        if (r.folder) ShareEntry(name: r.name, path: childPath(folder, r.name), folder: true),
    ]..sort((a, b) => naturalCompare(a.name, b.name));
    final videos = [
      for (final video in visible)
        if (!video.folder && isVideo(video.name))
          () {
            final base = stem(video.name);
            final subtitles = <ShareSubtitle>[];
            for (final sub in subs) {
              final match = _subtitleLang(base, stem(sub.name));
              if (match != null) {
                subtitles.add(ShareSubtitle(name: sub.name, path: childPath(folder, sub.name), lang: match.$1));
              }
            }
            return ShareEntry(
              name: video.name,
              path: childPath(folder, video.name),
              folder: false,
              size: video.size,
              subtitles: subtitles,
            );
          }(),
    ]..sort((a, b) => naturalCompare(a.name, b.name));
    return [...folders, ...videos];
  }

  /// A record `(lang)` when a subtitle's base name belongs to the video's (equal, or the video's plus `.lang…`),
  /// case-insensitively; null when it doesn't.
  static (String?,)? _subtitleLang(String video, String sub) {
    final v = video.toLowerCase();
    final s = sub.toLowerCase();
    if (s == v) return (null,);
    if (!s.startsWith('$v.')) return null;
    final rest = sub.substring(video.length + 1);
    final lang = rest.split('.').first;
    return (lang.isEmpty ? null : lang,);
  }

  /// The entries whose name contains [query] (case-insensitive); a blank query keeps them all.
  static List<ShareEntry> search(List<ShareEntry> entries, String query) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return entries;
    return [
      for (final e in entries)
        if (e.name.toLowerCase().contains(q)) e,
    ];
  }

  /// Natural order on names: lower-cased, digit runs compared as numbers ("Episode 2" before "Episode 10"), other
  /// runs by Unicode scalar; ties broken by the raw names.
  static int naturalCompare(String a, String b) {
    final ca = _chunks(a.toLowerCase());
    final cb = _chunks(b.toLowerCase());
    final n = ca.length < cb.length ? ca.length : cb.length;
    for (var i = 0; i < n; i++) {
      final x = ca[i];
      final y = cb[i];
      int order;
      if (x.digit && y.digit) {
        final nx = x.text.replaceFirst(RegExp('^0+'), '');
        final ny = y.text.replaceFirst(RegExp('^0+'), '');
        order = nx.length != ny.length ? (nx.length < ny.length ? -1 : 1) : _scalarCompare(nx, ny);
      } else {
        order = _scalarCompare(x.text, y.text);
      }
      if (order != 0) return order;
    }
    if (ca.length != cb.length) return ca.length < cb.length ? -1 : 1;
    return _scalarCompare(a, b);
  }

  static bool naturalLess(String a, String b) => naturalCompare(a, b) < 0;

  static int _scalarCompare(String a, String b) {
    final x = a.runes.toList();
    final y = b.runes.toList();
    final n = x.length < y.length ? x.length : y.length;
    for (var i = 0; i < n; i++) {
      if (x[i] != y[i]) return x[i] < y[i] ? -1 : 1;
    }
    if (x.length == y.length) return 0;
    return x.length < y.length ? -1 : 1;
  }

  static List<({bool digit, String text})> _chunks(String s) {
    final out = <({bool digit, String text})>[];
    for (final rune in s.runes) {
      final digit = rune >= 0x30 && rune <= 0x39;
      if (out.isNotEmpty && out.last.digit == digit) {
        out[out.length - 1] = (digit: digit, text: out.last.text + String.fromCharCode(rune));
      } else {
        out.add((digit: digit, text: String.fromCharCode(rune)));
      }
    }
    return out;
  }

  /// Words that end a release name's title part (resolution, source, codec).
  static const _stop = {
    '2160p', '1440p', '1080p', '1080i', '720p', '576p', '480p', '360p', '4k', 'uhd', 'hdr', 'hdr10', 'bluray', //
    'bdrip', 'brrip', 'bdremux', 'remux', 'web-dl', 'webdl', 'webrip', 'hdtv', 'dvdrip', 'x264', 'x265', 'h264',
    'h265', 'hevc', 'xvid',
  };

  /// A title from a video's file name: `Alien.1979.Directors.Cut.1080p.BluRay.x264-GROUP.mkv` becomes `Alien (1979)`,
  /// `Some_Show_S01E02_The_Pilot.mkv` becomes `Some Show S01E02`. Bracketed parts go; the words split on spaces, dots
  /// and underscores; the title ends at a year (kept as `(1979)`), an `S01E02` tag (kept) or a release word (dropped),
  /// never at the first word.
  static String fileTitle(String name) {
    final base = isVideo(name) ? stem(name) : name;
    final chars = base.split('');
    final cleaned = StringBuffer();
    var i = 0;
    while (i < chars.length) {
      final close = chars[i] == '[' ? ']' : (chars[i] == '{' ? '}' : null);
      if (close != null) {
        final end = chars.indexOf(close, i + 1);
        if (end >= 0) {
          cleaned.write(' ');
          i = end + 1;
          continue;
        }
      }
      cleaned.write(chars[i]);
      i++;
    }
    final words = [
      for (final w in cleaned.toString().split(RegExp(r'[ ._]')))
        if (w.isNotEmpty) w,
    ];
    final kept = <String>[];
    String? tail;
    for (final (index, word) in words.indexed) {
      if (index > 0) {
        var bare = word;
        if (bare.startsWith('(')) bare = bare.substring(1);
        if (bare.endsWith(')')) bare = bare.substring(0, bare.length - 1);
        if (bare.length == 4 && RegExp(r'^[0-9]{4}$').hasMatch(bare)) {
          final year = int.parse(bare);
          if (year >= 1900 && year <= 2099) {
            tail = '($year)';
            break;
          }
        }
        final tag = _episodeTag(word);
        if (tag != null) {
          tail = 'S${tag.$1.toString().padLeft(2, '0')}E${tag.$2.toString().padLeft(2, '0')}';
          break;
        }
        final lower = word.toLowerCase();
        final head = lower.split('-').first;
        if (_stop.contains(lower) || _stop.contains(head)) break;
      }
      kept.add(word);
    }
    final title = kept.join(' ').replaceAll(RegExp(r'^[ \-–_.]+|[ \-–_.]+$'), '');
    if (title.isEmpty) return base.trim();
    return tail == null ? title : '$title $tail';
  }

  /// `S01E02` / `s2e3` gives (1, 2) / (2, 3).
  static (int, int)? _episodeTag(String word) {
    final lower = word.toLowerCase();
    if (!lower.startsWith('s')) return null;
    final e = lower.indexOf('e', 1);
    if (e < 0) return null;
    final season = lower.substring(1, e);
    final episode = lower.substring(e + 1);
    final digits = RegExp(r'^[0-9]+$');
    if (season.isEmpty || season.length > 2 || episode.isEmpty || episode.length > 3) return null;
    if (!digits.hasMatch(season) || !digits.hasMatch(episode)) return null;
    return (int.parse(season), int.parse(episode));
  }
}
