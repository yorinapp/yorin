/// WebDAV: `PROPFIND` (`Depth: 1`) and its `multistatus` answer, and a client for one share (port of
/// `MediaCore/Shares/WebDAV.swift`). The answer is read namespace-agnostically (servers write `D:`, `d:`, `lp1:` or a
/// default namespace) and only from the `200` propstat.
library;

import 'dart:convert';
import 'dart:typed_data';

import '../../domain/media/media_http.dart';
import '../../domain/media/media_models.dart';
import 'share_models.dart';

class WebDavResponse {
  WebDavResponse({this.href = '', this.folder = false, this.size});
  String href;
  bool folder;
  int? size;
}

abstract final class WebDavPropfind {
  /// The request body: only what a listing needs.
  static const body = '<?xml version="1.0" encoding="utf-8"?><D:propfind xmlns:D="DAV:"><D:prop><D:resourcetype/>'
      '<D:getcontentlength/><D:getlastmodified/></D:prop></D:propfind>';
  static const contentType = 'application/xml; charset=utf-8';

  /// The responses of a `multistatus` document. Throws [ShareNotWebDav] when it isn't one.
  static List<WebDavResponse> parse(List<int> data) {
    final reader = _Reader();
    try {
      reader.read(utf8.decode(data, allowMalformed: true));
    } on FormatException {
      throw ShareError.notWebDav;
    }
    if (!reader.sawMultistatus) throw ShareError.notWebDav;
    return reader.out;
  }

  /// The decoded path of an href (absolute URL or absolute path), without a trailing slash.
  static String hrefPath(String href) {
    var path = href;
    final scheme = href.indexOf('://');
    if (scheme >= 0) {
      final rest = href.substring(scheme + 3);
      final slash = rest.indexOf('/');
      path = slash >= 0 ? rest.substring(slash) : '';
    }
    final cut = path.indexOf(RegExp('[?#]'));
    if (cut >= 0) path = path.substring(0, cut);
    var decoded = ShareUrl.decodePercent(path);
    while (decoded.endsWith('/')) {
      decoded = decoded.substring(0, decoded.length - 1);
    }
    return decoded;
  }

  /// A folder's entries from its `PROPFIND` answer: the folder itself is the response at the requested path (or, when a
  /// proxy rewrote the prefix, the first response if it is a collection); entries are its direct children.
  static List<ShareEntry> entries(List<int> data, {required String base, required String folder}) {
    final responses = parse(data);
    var trimmed = folder;
    while (trimmed.endsWith('/')) {
      trimmed = trimmed.substring(0, trimmed.length - 1);
    }
    final wanted = hrefPath(base) + trimmed;
    final paths = [for (final r in responses) hrefPath(r.href)];
    var me = paths.indexWhere((p) => p.toLowerCase() == wanted.toLowerCase());
    if (me < 0) me = responses.isNotEmpty && responses.first.folder ? 0 : -1;
    final own = (me >= 0 ? paths[me] : wanted).toLowerCase();
    final raw = <ShareRawEntry>[];
    for (var index = 0; index < responses.length; index++) {
      if (index == me) continue;
      final path = paths[index];
      final slash = path.lastIndexOf('/');
      if (slash < 0) continue;
      final parent = path.substring(0, slash);
      final name = path.substring(slash + 1);
      if (parent.toLowerCase() != own || name.isEmpty) continue;
      raw.add(ShareRawEntry(name: name, folder: responses[index].folder, size: responses[index].size));
    }
    return ShareListing.build(folder, raw);
  }
}

/// A forgiving reader for the one document shape PROPFIND returns.
class _Reader {
  final out = <WebDavResponse>[];
  var sawMultistatus = false;
  final _stack = <String>[];
  WebDavResponse? _current;
  var _inPropstat = false;
  var _propFolder = false;
  var _propSize = '';
  var _propStatus = '';
  var _text = StringBuffer();

  static final _token = RegExp(r'<!--.*?-->|<!\[CDATA\[(.*?)\]\]>|<\?.*?\?>|<!.*?>|<(/?)([^\s/>]+)([^>]*?)(/?)>', dotAll: true);

  void read(String xml) {
    var last = 0;
    for (final match in _token.allMatches(xml)) {
      if (match.start > last) _text.write(_unescape(xml.substring(last, match.start)));
      last = match.end;
      final cdata = match.group(1);
      if (cdata != null) {
        _text.write(cdata);
        continue;
      }
      final name = match.group(3);
      if (name == null) continue;
      final closing = match.group(2) == '/';
      final selfClosing = match.group(5) == '/';
      final local = _local(name);
      if (closing) {
        _end(local);
      } else {
        _start(local);
        if (selfClosing) _end(local);
      }
    }
    if (last < xml.length) _text.write(_unescape(xml.substring(last)));
    if (_stack.isNotEmpty) throw const FormatException('unbalanced');
  }

  void _start(String name) {
    switch (name) {
      case 'multistatus':
        sawMultistatus = true;
      case 'response':
        _current = WebDavResponse();
      case 'propstat':
        _inPropstat = true;
        _propFolder = false;
        _propSize = '';
        _propStatus = '';
      case 'collection' when _stack.contains('resourcetype'):
        _propFolder = true;
    }
    _text = StringBuffer();
    _stack.add(name);
  }

  void _end(String elementName) {
    if (_stack.isEmpty) throw const FormatException('unbalanced');
    final name = _stack.removeLast();
    final value = _text.toString().trim();
    switch (name) {
      case 'href' when !_inPropstat:
        _current?.href = value;
      case 'getcontentlength' when _inPropstat:
        _propSize = value;
      case 'status' when _inPropstat:
        _propStatus = value;
      case 'propstat':
        _inPropstat = false;
        final parts = _propStatus.split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
        final code = parts.length > 1 ? parts[1] : '200';
        final response = _current;
        if (code == '200' && response != null) {
          response.folder = response.folder || _propFolder;
          final size = int.tryParse(_propSize);
          if (size != null) response.size = size;
        }
      case 'response':
        final response = _current;
        if (response != null && response.href.isNotEmpty) out.add(response);
        _current = null;
    }
    _text = StringBuffer();
  }

  static String _local(String name) => name.split(':').last.toLowerCase();

  static String _unescape(String s) {
    if (!s.contains('&')) return s;
    return s.replaceAllMapped(RegExp(r'&(#x[0-9a-fA-F]+|#[0-9]+|amp|lt|gt|quot|apos);'), (m) {
      final e = m.group(1)!;
      switch (e) {
        case 'amp':
          return '&';
        case 'lt':
          return '<';
        case 'gt':
          return '>';
        case 'quot':
          return '"';
        case 'apos':
          return "'";
      }
      final code = e.startsWith('#x') ? int.tryParse(e.substring(2), radix: 16) : int.tryParse(e.substring(1));
      return code == null ? m.group(0)! : String.fromCharCode(code);
    });
  }
}

/// A share file as a player stream (WebDAV plays the server URL; SMB plays the loopback bridge's URL).
abstract final class ShareStreams {
  static MediaStream stream({
    required String url,
    required String name,
    required Map<String, String> headers,
    required List<(ShareSubtitle, String)> subtitles,
  }) {
    final container = switch (ShareListing.fileExtension(name) ?? '') {
      'mp4' || 'm4v' || 'mov' => StreamContainer.mp4,
      'mkv' => StreamContainer.mkv,
      _ => StreamContainer.unknown,
    };
    return MediaStream(
      url: url,
      label: name,
      container: container,
      headers: headers,
      kind: StreamKind.raw,
      subtitles: [
        for (final (sub, link) in subtitles) SubtitleRef(url: link, label: sub.lang ?? sub.name, lang: sub.lang, format: sub.format),
      ],
    );
  }
}

/// A client for one WebDAV share over [MediaHttp]. The password only travels in the `Authorization` header, and
/// [toString] never prints it.
class WebDavClient {
  const WebDavClient({required this._http, required this.base, required this.user, required this._password});

  final MediaHttp _http;
  final String base;
  final String user;
  final String _password;

  @override
  String toString() => 'WebDavClient($base, user $user)';

  /// The auth header, for requests and for the player (empty for a share without an account).
  Map<String, String> get headers {
    final auth = ShareUrl.basicAuth(user, _password);
    return auth == null ? const {} : {'Authorization': auth};
  }

  String url(String path, {bool folder = false}) => ShareUrl.fileUrl(base, path, folder: folder);

  /// A folder's folders and video files (`PROPFIND`, `Depth: 1`), with the shared rules applied.
  Future<List<ShareEntry>> list(String folder) async {
    final response = await _http.send(
      MediaHttpMethod.propfind,
      url(folder, folder: true),
      headers: {...headers, 'Depth': '1', 'Content-Type': WebDavPropfind.contentType},
      body: Uint8List.fromList(utf8.encode(WebDavPropfind.body)),
    );
    final status = response.status;
    if (status >= 200 && status < 300) return WebDavPropfind.entries(response.body, base: base, folder: folder);
    if (status == 401 || status == 403) throw ShareError.unauthorized;
    if (status == 404) throw ShareError.notFound;
    if (status == 405 || status == 501) throw ShareError.notWebDav;
    throw ShareHttpError(status);
  }

  /// A file's stream: the file with the auth header and the subtitles found next to it.
  MediaStream stream(ShareEntry entry) => ShareStreams.stream(
        url: url(entry.path),
        name: entry.name,
        headers: headers,
        subtitles: [for (final s in entry.subtitles) (s, url(s.path))],
      );
}
