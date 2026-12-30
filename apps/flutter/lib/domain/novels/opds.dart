/// OPDS 1.2 (Atom) and 2.0 (JSON) catalogs read into one model. The rules and the recorded feeds are
/// `contracts/fixtures/novels/opds/`; iOS, desktop and Android implement the same. No network here: the caller
/// fetches, this reads.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'markup.dart';
import '../../l10n/l10n.dart';

const _acquisitionRel = 'http://opds-spec.org/acquisition';
const _openAccessRel = 'http://opds-spec.org/acquisition/open-access';
const _imageRel = 'http://opds-spec.org/image';
const _thumbnailRel = 'http://opds-spec.org/image/thumbnail';
const _stanzaCover = 'x-stanza-cover-image';
const _stanzaThumbnail = 'x-stanza-cover-image-thumbnail';

enum OpdsFailureKind { notAFeed, invalid }

class OpdsException implements Exception {
  const OpdsException(this.kind, [this.reason = '']);
  final OpdsFailureKind kind;
  final String reason;

  String get message => kind == OpdsFailureKind.notAFeed
      ? currentL10n().coreOpdsNotACatalog
      : currentL10n().coreOpdsUnreadable(reason);

  @override
  String toString() => message;
}

class OpdsNavLink {
  const OpdsNavLink({required this.title, required this.href, this.summary});
  final String title;
  final String href;

  /// The entry's `summary` or `content` as plain text (OPDS 1 only).
  final String? summary;

  Map<String, Object?> toJson() => {'title': title, 'href': href, 'summary': summary};

  @override
  bool operator ==(Object other) =>
      other is OpdsNavLink && other.title == title && other.href == href && other.summary == summary;

  @override
  int get hashCode => Object.hash(title, href, summary);
}

class OpdsAcquisition {
  const OpdsAcquisition({required this.href, required this.type});
  final String href;
  final String type;

  Map<String, Object?> toJson() => {'href': href, 'type': type};

  @override
  bool operator ==(Object other) => other is OpdsAcquisition && other.href == href && other.type == type;

  @override
  int get hashCode => Object.hash(href, type);
}

class OpdsPublication {
  const OpdsPublication({
    this.id,
    required this.title,
    this.authors = const [],
    this.summary,
    this.language,
    this.cover,
    this.thumbnail,
    this.acquisitions = const [],
  });

  /// The Atom `id`, OPDS 2 `metadata.identifier`, else the `self` link; null when none.
  final String? id;
  final String title;
  final List<String> authors;
  final String? summary;
  final String? language;
  final String? cover;
  final String? thumbnail;
  final List<OpdsAcquisition> acquisitions;

  /// The library url of the book: its id, else its first download's address.
  String? get libraryUrl => id ?? (acquisitions.isEmpty ? null : acquisitions.first.href);

  Map<String, Object?> toJson() => {
        'id': id,
        'title': title,
        'authors': authors,
        'summary': summary,
        'language': language,
        'cover': cover,
        'thumbnail': thumbnail,
        'acquisitions': [for (final a in acquisitions) a.toJson()],
      };
}

/// An OPDS 2 group (a titled shelf); OPDS 1 has none.
class OpdsGroup {
  const OpdsGroup({required this.title, this.href, required this.navigation, required this.publications});
  final String title;

  /// The group's `self` link ("more").
  final String? href;
  final List<OpdsNavLink> navigation;
  final List<OpdsPublication> publications;
}

/// Where a catalog can be searched: an OpenSearch description to fetch, a ready template, or both.
class OpdsSearch {
  const OpdsSearch({this.description, this.template});
  final String? description;
  final String? template;
}

/// One catalog page, every URL absolute.
class OpdsFeed {
  OpdsFeed({
    this.title = '',
    List<OpdsNavLink>? navigation,
    List<OpdsPublication>? publications,
    List<OpdsGroup>? groups,
    this.next,
    this.previous,
    this.search,
  })  : navigation = navigation ?? [],
        publications = publications ?? [],
        groups = groups ?? [];

  String title;
  final List<OpdsNavLink> navigation;
  final List<OpdsPublication> publications;
  final List<OpdsGroup> groups;
  String? next;
  String? previous;
  OpdsSearch? search;

  /// The model as the fixtures' `expected.json` write it (`null` where a value is missing).
  Map<String, Object?> toJson() => {
        'title': title,
        'navigation': [for (final n in navigation) n.toJson()],
        'publications': [for (final p in publications) p.toJson()],
        'groups': [
          for (final g in groups)
            {
              'title': g.title,
              'href': g.href,
              'navigation': [for (final n in g.navigation) n.toJson()],
              'publications': [for (final p in g.publications) p.toJson()],
            },
        ],
        'next': next,
        'previous': previous,
        'search': search == null ? null : {'description': search!.description, 'template': search!.template},
      };
}

enum OpdsBookFormat { epub, pdf }

abstract final class Opds {
  // MARK: URLs

  /// [href] against [base] (RFC 3986). A `{variable}` of a URI template survives. Null for an empty href or a base
  /// that is not a URL.
  static String? resolve(String base, String href) {
    final ref = href.trim();
    if (ref.isEmpty) return null;
    if (_hasScheme(ref)) return ref;
    final baseParts = _UrlParts.parse(base);
    if (baseParts == null || baseParts.scheme == null) return null;
    final reference = _UrlParts.parse(ref, allowScheme: false) ?? _UrlParts();
    final result = _UrlParts()..scheme = baseParts.scheme;
    if (reference.authority != null) {
      result.authority = reference.authority;
      result.path = _removeDotSegments(reference.path);
      result.query = reference.query;
    } else {
      result.authority = baseParts.authority;
      if (reference.path.isEmpty) {
        result.path = baseParts.path;
        result.query = reference.query ?? baseParts.query;
      } else {
        if (reference.path.startsWith('/')) {
          result.path = _removeDotSegments(reference.path);
        } else {
          result.path = _removeDotSegments(_merge(baseParts, reference.path));
        }
        result.query = reference.query;
      }
    }
    result.fragment = reference.fragment;
    return result.string;
  }

  static bool _isAsciiLetter(int c) => (c >= 0x41 && c <= 0x5A) || (c >= 0x61 && c <= 0x7A);

  static bool _isSchemeChars(String s) {
    for (final c in s.codeUnits) {
      if (!(_isAsciiLetter(c) || (c >= 0x30 && c <= 0x39) || c == 0x2B || c == 0x2D || c == 0x2E)) return false;
    }
    return true;
  }

  static bool _hasScheme(String text) {
    final colon = text.indexOf(':');
    if (colon < 0 || text.isEmpty || !_isAsciiLetter(text.codeUnitAt(0))) return false;
    return _isSchemeChars(text.substring(0, colon));
  }

  static String _merge(_UrlParts base, String path) {
    if (base.authority != null && base.path.isEmpty) return '/$path';
    final slash = base.path.lastIndexOf('/');
    if (slash < 0) return path;
    return base.path.substring(0, slash + 1) + path;
  }

  static String _removeDotSegments(String path) {
    final output = <String>[];
    final segments = path.split('/');
    for (var index = 0; index < segments.length; index++) {
      final segment = segments[index];
      final isLast = index == segments.length - 1;
      switch (segment) {
        case '.':
          if (isLast) output.add('');
        case '..':
          if (output.length > 1) output.removeLast();
          if (isLast) output.add('');
        default:
          output.add(segment);
      }
    }
    final joined = output.join('/');
    return path.startsWith('/') && !joined.startsWith('/') ? '/$joined' : joined;
  }

  /// Whether two addresses share scheme, host and port: the only place a server's credentials may go.
  static bool sameOrigin(String first, String second) {
    String? origin(String text) {
      final uri = Uri.tryParse(text);
      if (uri == null || uri.scheme.isEmpty || uri.host.isEmpty) return null;
      return '${uri.scheme.toLowerCase()}://${uri.host.toLowerCase()}:${uri.port}';
    }

    final one = origin(first);
    final two = origin(second);
    return one != null && two != null && one == two;
  }

  /// The percent-encoding of one URL component: everything but `A-Z a-z 0-9 - . _ ~`.
  static String encodeComponent(String text) {
    final out = StringBuffer();
    for (final byte in utf8.encode(text)) {
      if ((byte >= 0x30 && byte <= 0x39) ||
          (byte >= 0x41 && byte <= 0x5A) ||
          (byte >= 0x61 && byte <= 0x7A) ||
          byte == 0x2D ||
          byte == 0x2E ||
          byte == 0x5F ||
          byte == 0x7E) {
        out.writeCharCode(byte);
      } else {
        out.write('%${byte.toRadixString(16).toUpperCase().padLeft(2, '0')}');
      }
    }
    return out.toString();
  }

  static String? _templateValue(String name, String terms, int page) => switch (name) {
        'searchTerms' || 'query' => encodeComponent(terms),
        'startPage' || 'page' => (page < 1 ? 1 : page).toString(),
        'startIndex' => '1',
        _ => null,
      };

  /// Fills an OpenSearch (`{searchTerms}`, `{startPage?}`) or RFC 6570 (`{?query,page}`, `{&query}`) template. Known
  /// variables are `searchTerms` / `query` (percent-encoded) and `startPage` / `page`; `startIndex` is 1; any other
  /// variable is empty (and left out of a `{?...}` list).
  static String expandTemplate(String template, String terms, {int page = 1}) {
    final out = StringBuffer();
    var rest = template;
    while (true) {
      final open = rest.indexOf('{');
      if (open < 0) break;
      out.write(rest.substring(0, open));
      final close = rest.indexOf('}', open);
      if (close < 0) {
        out.write(rest.substring(open));
        return out.toString();
      }
      final body = rest.substring(open + 1, close);
      rest = rest.substring(close + 1);
      if (body.isNotEmpty && (body[0] == '?' || body[0] == '&')) {
        final pairs = <String>[];
        for (final raw in body.substring(1).split(',')) {
          if (raw.isEmpty) continue;
          var name = raw.trim();
          while (name.endsWith('*')) {
            name = name.substring(0, name.length - 1);
          }
          final value = _templateValue(name, terms, page);
          if (value != null) pairs.add('$name=$value');
        }
        if (pairs.isNotEmpty) {
          out.write(body[0]);
          out.write(pairs.join('&'));
        }
      } else {
        var name = body;
        while (name.endsWith('?')) {
          name = name.substring(0, name.length - 1);
        }
        final value = _templateValue(name.trim(), terms, page);
        if (value != null) out.write(value);
      }
    }
    out.write(rest);
    return out.toString();
  }

  /// `Basic base64(user:password)` (UTF-8); null when both are empty. Send it only to the server's own origin.
  static String? basicAuthHeader(String user, String password) {
    if (user.isEmpty && password.isEmpty) return null;
    return 'Basic ${base64.encode(utf8.encode('$user:$password'))}';
  }

  // MARK: Choosing a download

  /// The file to download: an EPUB first (`epub3.images`, then `epub.images`, then a plain one, then `noimages`), a
  /// PDF when there is no EPUB. Other types (kepub, mobi, azw3) are not read.
  static ({OpdsAcquisition acquisition, OpdsBookFormat format})? pickAcquisition(List<OpdsAcquisition> list) {
    ({int rank, OpdsAcquisition item, OpdsBookFormat format})? best;
    for (final item in list) {
      final kind = item.type.split(';').first.trim().toLowerCase();
      final int rank;
      final OpdsBookFormat format;
      switch (kind) {
        case 'application/epub+zip':
          format = OpdsBookFormat.epub;
          if (item.href.contains('epub3.images')) {
            rank = 0;
          } else if (item.href.contains('epub.images')) {
            rank = 1;
          } else if (item.href.contains('noimages')) {
            rank = 3;
          } else {
            rank = 2;
          }
        case 'application/pdf':
          format = OpdsBookFormat.pdf;
          rank = 5;
        default:
          continue;
      }
      if (best == null || rank < best.rank) best = (rank: rank, item: item, format: format);
    }
    return best == null ? null : (acquisition: best.item, format: best.format);
  }

  // MARK: Reading a catalog

  /// Reads an OPDS 1 (Atom) or OPDS 2 (JSON) page fetched from [base]. Throws [OpdsException].
  static OpdsFeed parseFeed(Uint8List body, String base) {
    final uri = Uri.tryParse(base);
    if (uri == null || uri.scheme.isEmpty) {
      throw OpdsException(OpdsFailureKind.invalid, 'not a URL: $base');
    }
    String decoded;
    try {
      decoded = utf8.decode(body);
    } catch (_) {
      decoded = latin1.decode(body);
    }
    var start = 0;
    while (start < decoded.length && decoded[start] == '﻿') {
      start++;
    }
    while (start < decoded.length && isSpaceRune(decoded.codeUnitAt(start))) {
      start++;
    }
    final text = decoded.substring(start);
    if (text.isEmpty) throw const OpdsException(OpdsFailureKind.notAFeed);
    switch (text[0]) {
      case '{':
        Object? value;
        try {
          value = jsonDecode(text);
        } catch (_) {
          value = null;
        }
        if (value is! Map<String, dynamic>) {
          throw const OpdsException(OpdsFailureKind.invalid, 'the JSON is not an object');
        }
        return _parseJson(value, base);
      case '<':
        return _parseAtom(text, base);
      default:
        throw const OpdsException(OpdsFailureKind.notAFeed);
    }
  }

  /// The Atom search template of an OpenSearch description fetched from [base]: the `Url` of type
  /// `application/atom+xml` (OPDS catalog first), else `application/opds+json`.
  static String parseOpenSearch(Uint8List body, String base) {
    String text;
    try {
      text = utf8.decode(body);
    } catch (_) {
      text = '';
    }
    final root = parseMarkup(text).root;
    if (root == null || root.localName != 'OpenSearchDescription') {
      throw const OpdsException(OpdsFailureKind.notAFeed);
    }
    final urls = <({String type, String template})>[];
    for (final url in root.childrenNamed('Url')) {
      final type = url.attrLocal('type');
      final template = url.attrLocal('template');
      if (url.hasAttr('type') && url.hasAttr('template')) urls.add((type: type, template: template));
    }
    String? pick(String wanted) {
      final matches = urls.where((u) => u.type.toLowerCase().startsWith(wanted)).toList();
      if (matches.isEmpty) return null;
      return (matches.where((u) => u.type.contains('opds-catalog')).firstOrNull ?? matches.first).template;
    }

    final template = pick('application/atom+xml') ?? pick('application/opds+json');
    final resolved = template == null ? null : resolve(base, template);
    if (resolved == null) throw const OpdsException(OpdsFailureKind.invalid, 'the description has no catalog search');
    return resolved;
  }

  static bool _relHas(String rel, String wanted) => rel.split(RegExp(r'\s+')).contains(wanted);

  static bool _isAcquisitionRel(String rel) => _relHas(rel, _acquisitionRel) || _relHas(rel, _openAccessRel);

  static bool _mediaIs(String type, String prefix) => type.trim().toLowerCase().startsWith(prefix);

  static String? _nonEmpty(String? text) => text == null || text.isEmpty ? null : text;

  // MARK: Atom

  static List<({String rel, String href, String type})> _atomLinks(MarkupElement element, String base) {
    final out = <({String rel, String href, String type})>[];
    for (final link in element.childrenNamed('link')) {
      if (!link.hasAttr('href')) continue;
      final resolved = resolve(base, link.attrLocal('href'));
      if (resolved == null) continue;
      out.add((rel: link.attrLocal('rel'), href: resolved, type: link.attrLocal('type')));
    }
    return out;
  }

  static OpdsFeed _parseAtom(String text, String base) {
    final lowered = text.toLowerCase();
    if (lowered.startsWith('<!doctype html') || lowered.startsWith('<html')) {
      throw const OpdsException(OpdsFailureKind.notAFeed);
    }
    final root = parseMarkup(text).root;
    if (root == null) throw const OpdsException(OpdsFailureKind.invalid, 'empty document');
    if (root.localName != 'feed') throw const OpdsException(OpdsFailureKind.notAFeed);
    final feed = OpdsFeed(title: root.firstChild('title')?.text ?? '');
    final search = _SearchParts();
    for (final link in _atomLinks(root, base)) {
      if (_relHas(link.rel, 'next')) {
        feed.next ??= link.href;
      } else if (_relHas(link.rel, 'previous') || _relHas(link.rel, 'prev')) {
        feed.previous ??= link.href;
      } else if (_relHas(link.rel, 'search')) {
        search.offer(link.href, link.type, base);
      }
    }
    feed.search = search.result;
    for (final entry in root.childrenNamed('entry')) {
      _addEntry(entry, feed, base);
    }
    return feed;
  }

  static const _skippedRels = {
    'self', 'alternate', 'start', 'up', 'next', 'previous', 'prev', 'first', 'last', 'search', //
  };

  /// An entry with a download is a publication; one with a link to another catalog page is navigation; the rest (a
  /// web page, a purchase) is dropped.
  static void _addEntry(MarkupElement entry, OpdsFeed feed, String base) {
    final links = _atomLinks(entry, base);
    final title = entry.firstChild('title')?.text ?? '';
    final summary = _nonEmpty(entry.firstChild('summary')?.text) ?? _nonEmpty(entry.firstChild('content')?.text);
    final acquisitions = [
      for (final l in links)
        if (_isAcquisitionRel(l.rel)) OpdsAcquisition(href: l.href, type: l.type),
    ];
    if (acquisitions.isNotEmpty) {
      String? image(List<String> names) {
        for (final l in links) {
          if (names.any((n) => _relHas(l.rel, n))) return l.href;
        }
        return null;
      }

      feed.publications.add(OpdsPublication(
        id: _nonEmpty(entry.firstChild('id')?.text),
        title: title.isEmpty ? 'Untitled' : title,
        authors: [
          for (final a in entry.childrenNamed('author'))
            if (_nonEmpty(a.firstChild('name')?.text) != null) a.firstChild('name')!.text,
        ],
        summary: summary,
        language: _nonEmpty(entry.firstChild('language')?.text),
        cover: image([_imageRel, _stanzaCover]),
        thumbnail: image([_thumbnailRel, _stanzaThumbnail]),
        acquisitions: acquisitions,
      ));
      return;
    }
    for (final link in links) {
      if (_mediaIs(link.type, 'application/atom+xml') &&
          !link.rel.split(RegExp(r'\s+')).any(_skippedRels.contains) &&
          !_relHas(link.rel, _imageRel) &&
          !_relHas(link.rel, _thumbnailRel)) {
        feed.navigation.add(OpdsNavLink(title: title, href: link.href, summary: summary));
        return;
      }
    }
  }

  // MARK: JSON

  static String? _string(Object? value) {
    if (value is! String) return null;
    final text = value.trim();
    return text.isEmpty ? null : text;
  }

  static List<Map<String, dynamic>> _maps(Object? value) =>
      value is List ? [for (final v in value) if (v is Map<String, dynamic>) v] : const [];

  static List<String> _rels(Map<String, dynamic> link) {
    final rel = link['rel'];
    if (rel is String) return rel.split(RegExp(r'\s+')).where((s) => s.isNotEmpty).toList();
    if (rel is List) return [for (final r in rel) if (r is String) r];
    return const [];
  }

  static String? _href(Map<String, dynamic> link, String base) {
    final href = link['href'];
    return href is String ? resolve(base, href) : null;
  }

  static List<OpdsNavLink> _navigation(Object? list, String base) {
    final out = <OpdsNavLink>[];
    for (final item in _maps(list)) {
      final target = _href(item, base);
      if (target == null) continue;
      out.add(OpdsNavLink(title: _string(item['title']) ?? '', href: target));
    }
    return out;
  }

  static List<String> _authors(Object? value) {
    String? one(Object? item) {
      if (item is String) return _string(item);
      if (item is Map<String, dynamic>) return _string(item['name']);
      return null;
    }

    if (value is List) return [for (final i in value) if (one(i) != null) one(i)!];
    final single = one(value);
    return single == null ? const [] : [single];
  }

  static OpdsPublication? _publication(Map<String, dynamic> item, String base) {
    final meta = item['metadata'];
    if (meta is! Map<String, dynamic>) return null;
    final links = _maps(item['links']);
    final acquisitions = <OpdsAcquisition>[];
    for (final link in links) {
      if (!_rels(link).any(_isAcquisitionRel)) continue;
      final target = _href(link, base);
      if (target == null) continue;
      final type = link['type'];
      acquisitions.add(OpdsAcquisition(href: target, type: type is String ? type : ''));
    }
    if (acquisitions.isEmpty) return null;
    String? byRel(String wanted) {
      for (final l in links) {
        if (_rels(l).contains(wanted)) return _href(l, base);
      }
      return null;
    }

    // The widest image is the cover and the narrowest the thumbnail (one image is only the cover).
    final images = <({int width, String href})>[];
    for (final image in _maps(item['images'])) {
      final target = _href(image, base);
      if (target == null) continue;
      final width = image['width'];
      images.add((width: width is num ? width.toInt() : 0, href: target));
    }
    String? cover;
    String? thumbnail;
    if (images.isNotEmpty) {
      var widest = 0;
      var narrowest = 0;
      for (var i = 0; i < images.length; i++) {
        if (images[i].width > images[widest].width) widest = i;
        if (images[i].width < images[narrowest].width) narrowest = i;
      }
      cover = images[widest].href;
      if (widest != narrowest && images[widest].width != images[narrowest].width) {
        thumbnail = images[narrowest].href;
      }
    }
    String? language;
    final lang = meta['language'];
    if (lang is List) {
      for (final l in lang) {
        final s = _string(l);
        if (s != null) {
          language = s;
          break;
        }
      }
    } else {
      language = _string(lang);
    }
    return OpdsPublication(
      id: _string(meta['identifier']) ?? byRel('self'),
      title: _string(meta['title']) ?? 'Untitled',
      authors: _authors(meta['author']),
      summary: _string(meta['description']),
      language: language,
      cover: cover ?? byRel(_imageRel),
      thumbnail: thumbnail ?? byRel(_thumbnailRel),
      acquisitions: acquisitions,
    );
  }

  static List<OpdsPublication> _publications(Object? list, String base) =>
      [for (final i in _maps(list)) ?_publication(i, base)];

  static OpdsFeed _parseJson(Map<String, dynamic> value, String base) {
    final meta = value['metadata'];
    final feed = OpdsFeed(
      title: _string(meta is Map<String, dynamic> ? meta['title'] : null) ?? '',
      navigation: _navigation(value['navigation'], base),
      publications: _publications(value['publications'], base),
    );
    final search = _SearchParts();
    for (final link in _maps(value['links'])) {
      final raw = link['href'];
      if (raw is! String) continue;
      final type = link['type'] is String ? link['type'] as String : '';
      for (final rel in _rels(link)) {
        switch (rel) {
          case 'next':
            feed.next ??= _href(link, base);
          case 'previous' || 'prev':
            feed.previous ??= _href(link, base);
          case 'search':
            search.offer(raw, type, base);
        }
      }
    }
    feed.search = search.result;
    for (final group in _maps(value['groups'])) {
      final links = _maps(group['links']);
      String? self;
      for (final l in links) {
        if (_rels(l).contains('self')) {
          self = _href(l, base);
          break;
        }
      }
      final gm = group['metadata'];
      feed.groups.add(OpdsGroup(
        title: _string(gm is Map<String, dynamic> ? gm['title'] : null) ?? '',
        href: self,
        navigation: _navigation(group['navigation'], base),
        publications: _publications(group['publications'], base),
      ));
    }
    return feed;
  }
}

class _SearchParts {
  String? description;
  String? template;

  void offer(String href, String type, String base) {
    final url = Opds.resolve(base, href);
    if (url == null) return;
    if (Opds._mediaIs(type, 'application/opensearchdescription+xml')) {
      description ??= url;
    } else if (url.contains('{')) {
      template ??= url;
    }
  }

  OpdsSearch? get result =>
      description != null || template != null ? OpdsSearch(description: description, template: template) : null;
}

class _UrlParts {
  _UrlParts();
  String? scheme;
  String? authority;
  String path = '';
  String? query;
  String? fragment;

  static _UrlParts? parse(String text, {bool allowScheme = true}) {
    final parts = _UrlParts();
    var rest = text;
    if (allowScheme) {
      final colon = rest.indexOf(':');
      if (colon >= 0 && Opds._isSchemeChars(rest.substring(0, colon))) {
        parts.scheme = rest.substring(0, colon).toLowerCase();
        rest = rest.substring(colon + 1);
      }
    }
    final hash = rest.indexOf('#');
    if (hash >= 0) {
      parts.fragment = rest.substring(hash + 1);
      rest = rest.substring(0, hash);
    }
    if (rest.startsWith('//')) {
      rest = rest.substring(2);
      var end = rest.length;
      for (var i = 0; i < rest.length; i++) {
        if (rest[i] == '/' || rest[i] == '?') {
          end = i;
          break;
        }
      }
      parts.authority = rest.substring(0, end);
      rest = rest.substring(end);
    }
    final question = rest.indexOf('?');
    if (question >= 0) {
      parts.query = rest.substring(question + 1);
      rest = rest.substring(0, question);
    }
    parts.path = rest;
    return parts;
  }

  String get string {
    final out = StringBuffer();
    if (scheme != null) out.write('$scheme:');
    if (authority != null) {
      out.write('//$authority');
      if (path.isEmpty) out.write('/');
    }
    out.write(path);
    if (query != null) out.write('?$query');
    if (fragment != null) out.write('#$fragment');
    return out.toString();
  }
}
