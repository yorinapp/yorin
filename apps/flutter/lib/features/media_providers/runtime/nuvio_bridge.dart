import 'dart:convert';

import '../../../sources/js/html/dom.dart';
import '../../../sources/js/html/html_parser.dart';
import '../../../sources/js/html/selector.dart';

/// The HTML half of the Nuvio bridge, behind the prelude's cheerio subset: documents and node ids over the app's
/// Jsoup-compatible tree (`lib/sources/js/html`). Port of `NuvioDocuments`.
class NuvioDocuments {
  NuvioDocuments({required this.limit});

  final int limit;
  final _docs = <int, _Doc>{};
  var _next = 0;

  void clear() => _docs.clear();

  int _idOf(HtmlElement element, int d) {
    final doc = _docs[d]!;
    final known = doc.ids[element];
    if (known != null) return known;
    final id = doc.nodes.length;
    doc.nodes.add(element);
    doc.ids[element] = id;
    return id;
  }

  HtmlElement? _element(int d, int n) {
    final doc = _docs[d];
    if (doc == null) throw StateError('This HTML document is no longer available');
    return n >= 0 && n < doc.nodes.length ? doc.nodes[n] : null;
  }

  int? parse(String html) {
    if (_docs.length >= limit) throw StateError('too many HTML documents in one run');
    final document = parseHtml(html);
    _next++;
    _docs[_next] = _Doc([document], {document: 0});
    return _next;
  }

  List<int> select_(int d, int n, String css) {
    final element = _element(d, n);
    if (element == null) return const [];
    return [for (final e in select(element, css)) _idOf(e, d)];
  }

  /// Runs bridge operation [op]; the same names the prelude calls on `N`.
  Object? call(String op, List<Object?> a) {
    int i(int index) => (a[index]! as num).toInt();
    switch (op) {
      case 'parseHtml':
        return parse('${a[0]}');
      case 'select':
        return select_(i(0), i(1), '${a[2]}');
      case 'text':
        return _element(i(0), i(1))?.text() ?? '';
      case 'html':
        return _element(i(0), i(1))?.html() ?? '';
      case 'outerHtml':
        return _element(i(0), i(1))?.outerHtml() ?? '';
      case 'attr':
        final e = _element(i(0), i(1));
        final name = '${a[2]}';
        return e == null || !e.hasAttr(name) ? null : e.attr(name);
      case 'attributes':
        final e = _element(i(0), i(1));
        return e == null ? const [] : [for (final entry in e.attributes.entries) [entry.key, entry.value]];
      case 'tagName':
        return _element(i(0), i(1))?.tag ?? '';
      case 'data':
        return _element(i(0), i(1))?.data() ?? '';
      case 'val':
        return _element(i(0), i(1))?.val() ?? '';
      case 'parent':
        final p = _element(i(0), i(1))?.parent;
        return p == null ? -1 : _idOf(p, i(0));
      case 'children':
        final e = _element(i(0), i(1));
        return e == null ? const [] : [for (final c in e.children) _idOf(c, i(0))];
      case 'next':
        final s = _element(i(0), i(1))?.nextElementSibling;
        return s == null ? -1 : _idOf(s, i(0));
      case 'prev':
        final s = _element(i(0), i(1))?.previousElementSibling;
        return s == null ? -1 : _idOf(s, i(0));
      case 'root':
        return 0;
    }
    throw ArgumentError('Unknown host function $op');
  }

  static const ops = {
    'parseHtml', 'select', 'text', 'html', 'outerHtml', 'attr', 'attributes', 'tagName', 'data', 'val', 'parent',
    'children', 'next', 'prev', 'root',
  };
}

class _Doc {
  _Doc(this.nodes, this.ids);
  final List<HtmlElement> nodes;
  final Map<HtmlElement, int> ids;
}

/// `URL` parsing for the prelude's `URL` class: the parts as JSON, WHATWG-style for http(s) (lower-case scheme and
/// host, default ports dropped, an empty path read as `/`). Null when it isn't a URL.
abstract final class NuvioUrl {
  static String? parse(String href, {String? base}) {
    final trimmed = href.trim();
    Uri? resolved;
    try {
      if (base != null && base.isNotEmpty) {
        final baseUri = Uri.parse(base);
        if (!baseUri.hasScheme) return null;
        resolved = baseUri.resolve(trimmed);
      } else {
        resolved = Uri.parse(trimmed);
      }
    } on FormatException {
      return null;
    }
    if (!resolved.hasScheme) return null;
    final scheme = resolved.scheme.toLowerCase();
    final special = const ['http', 'https', 'ws', 'wss', 'ftp'].contains(scheme);
    final host = resolved.host.toLowerCase();
    if (special && host.isEmpty) return null;
    var port = resolved.hasPort ? resolved.port : null;
    if ((scheme == 'http' && port == 80) || (scheme == 'https' && port == 443)) port = null;
    var path = resolved.path;
    if (special && path.isEmpty) path = '/';
    final query = resolved.hasQuery ? resolved.query : '';
    final fragment = resolved.hasFragment ? resolved.fragment : '';
    final userInfo = resolved.userInfo;
    final colon = userInfo.indexOf(':');
    final user = colon < 0 ? userInfo : userInfo.substring(0, colon);
    final password = colon < 0 ? '' : userInfo.substring(colon + 1);
    final portText = port?.toString() ?? '';
    final search = query.isEmpty ? '' : '?$query';
    final hash = fragment.isEmpty ? '' : '#$fragment';
    final credentials = user.isEmpty ? '' : '$user${password.isEmpty ? '' : ':$password'}@';
    final authority = host.isEmpty ? '' : '//$credentials$host${portText.isEmpty ? '' : ':$portText'}';
    return jsonEncode({
      'href': '$scheme:$authority$path$search$hash',
      'protocol': '$scheme:',
      'username': user,
      'password': password,
      'hostname': host,
      'port': portText,
      'pathname': path,
      'search': search,
      'hash': hash,
      'origin': special ? '$scheme://$host${portText.isEmpty ? '' : ':$portText'}' : 'null',
    });
  }
}

/// `btoa` / `atob` the way a browser has them: Latin-1 text in, Base64 out and back.
abstract final class NuvioBase64 {
  static String btoa(String text) {
    final bytes = <int>[];
    for (final unit in text.codeUnits) {
      if (unit > 0xFF) throw const FormatException('btoa: the string contains characters outside of Latin1');
      bytes.add(unit);
    }
    return base64.encode(bytes);
  }

  static String atob(String text) {
    var cleaned = text.replaceAll(RegExp(r'\s'), '');
    while (cleaned.endsWith('=')) {
      cleaned = cleaned.substring(0, cleaned.length - 1);
    }
    if (cleaned.length % 4 == 1) throw const FormatException('atob: the string is not correctly encoded');
    final padded = cleaned + '=' * ((4 - cleaned.length % 4) % 4);
    try {
      return String.fromCharCodes(base64.decode(padded));
    } on FormatException {
      throw const FormatException('atob: the string is not correctly encoded');
    }
  }
}
