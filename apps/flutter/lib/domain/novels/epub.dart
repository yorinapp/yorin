/// A parsed EPUB: metadata, spine, table of contents, chapter list, cover and resource lookup. The rules and the
/// expected output are `contracts/fixtures/novels/epub/*.expected.json`; every href here is a zip path (resolved
/// against the file that holds it, `..` folded, percent-decoded).
library;

import 'dart:convert';
import 'dart:typed_data';

import 'book_zip.dart';
import 'markup.dart';
import 'novel_ids.dart';
import '../../l10n/l10n.dart';

class EpubMetadata {
  const EpubMetadata({this.title, this.author, this.language, this.identifier});

  /// The `title-type` main `dc:title`, else the first.
  final String? title;

  /// The first `dc:creator` whose role is `aut` or that has no role.
  final String? author;
  final String? language;

  /// The `dc:identifier` the package's `unique-identifier` names.
  final String? identifier;
}

class EpubSpineItem {
  const EpubSpineItem({required this.idref, required this.href, required this.linear});
  final String idref;
  final String href;
  final bool linear;
}

class EpubTocEntry {
  const EpubTocEntry({required this.title, required this.href, required this.level, this.children = const []});
  final String title;

  /// A zip path, with its `#fragment` when it had one; empty for a heading without a link.
  final String href;

  /// Starts at 1.
  final int level;
  final List<EpubTocEntry> children;
}

/// What the apps show and store as `novel_chapter` rows.
class EpubChapter {
  const EpubChapter({required this.number, required this.name, required this.href, this.volume});

  /// 1-based position among the linear spine items.
  final int number;
  final String name;

  /// The spine item's zip path, also the chapter's url.
  final String href;
  final String? volume;
}

enum EpubTocSource { nav, ncx, none }

enum EpubFailureKind { notAnEpub, missing, invalid }

class EpubException implements Exception {
  const EpubException(this.kind, [this.detail = '']);
  final EpubFailureKind kind;
  final String detail;

  String get message => switch (kind) {
        EpubFailureKind.notAnEpub => currentL10n().coreEpubNotEpub,
        EpubFailureKind.missing => currentL10n().coreEpubMissing(detail),
        EpubFailureKind.invalid => currentL10n().coreEpubDamaged(detail),
      };

  @override
  String toString() => message;
}

/// One stylesheet source of a chapter: a linked file ([file]) or an inline block ([inline]).
class EpubStyleSource {
  const EpubStyleSource.file(String this.file) : inline = null;
  const EpubStyleSource.inline(String this.inline) : file = null;
  final String? file;
  final String? inline;

  @override
  bool operator ==(Object other) => other is EpubStyleSource && other.file == file && other.inline == inline;

  @override
  int get hashCode => Object.hash(file, inline);
}

class EpubBook {
  EpubBook._({
    required this.metadata,
    required this.packagePath,
    required this.packageVersion,
    required this.tocSource,
    required this.spine,
    required this.toc,
    required this.chapters,
    required this.coverHref,
    required this.fileUrl,
    required this._archive,
  });

  final EpubMetadata metadata;
  final String packagePath;
  final String packageVersion;
  final EpubTocSource tocSource;
  final List<EpubSpineItem> spine;
  final List<EpubTocEntry> toc;
  final List<EpubChapter> chapters;

  /// The cover image's zip path.
  final String? coverHref;

  /// `sha256:<hex>` of the whole file.
  final String fileUrl;

  final BookZip _archive;

  /// Reads an EPUB from its bytes. Throws [EpubException].
  factory EpubBook.parse(Uint8List data) {
    final BookZip archive;
    try {
      archive = BookZip(data);
    } on FormatException {
      throw const EpubException(EpubFailureKind.notAnEpub);
    }
    final fileUrl = NovelIds.localBookUrl(data);

    final container = archive.contents('META-INF/container.xml');
    if (container == null) throw const EpubException(EpubFailureKind.missing, 'META-INF/container.xml');
    final containerDoc = _xml(container);
    MarkupElement? rootfile;
    for (final e in containerDoc.descendantsNamed('rootfile')) {
      if (e.hasAttr('full-path') && e.attr('full-path').isNotEmpty) {
        rootfile = e;
        break;
      }
    }
    if (rootfile == null) throw const EpubException(EpubFailureKind.invalid, 'container.xml names no package');
    final packagePath = fold(percentDecode(rootfile.attr('full-path')));
    final opfData = archive.contents(packagePath);
    if (opfData == null) throw EpubException(EpubFailureKind.missing, packagePath);
    final opf = _xml(opfData);

    final packages = opf.descendantsNamed('package');
    if (packages.isEmpty) throw const EpubException(EpubFailureKind.invalid, 'no package element');
    final package = packages.first;
    final version = package.attr('version');
    final metadata = _readMetadata(package);

    final manifest = _readManifest(package, packagePath);
    final spineElements = package.descendantsNamed('spine');
    final spineElement = spineElements.isEmpty ? null : spineElements.first;
    final spine = <EpubSpineItem>[];
    if (spineElement != null) {
      for (final ref in spineElement.descendantsNamed('itemref')) {
        final item = manifest[ref.attr('idref')];
        if (item == null) continue;
        spine.add(EpubSpineItem(idref: item.id, href: item.href, linear: ref.attr('linear').toLowerCase() != 'no'));
      }
    }
    final coverHref = _coverHref(package, manifest);
    final (toc, tocSource) = _readToc(archive, manifest, spineElement?.attr('toc') ?? '');
    final chapters = _buildChapters(spine, toc, archive);
    return EpubBook._(
      metadata: metadata,
      packagePath: packagePath,
      packageVersion: version,
      tocSource: tocSource,
      spine: spine,
      toc: toc,
      chapters: chapters,
      coverHref: coverHref,
      fileUrl: fileUrl,
      archive: archive,
    );
  }

  // MARK: Resources

  /// The bytes of the file at the zip path [href] (a `#fragment` is ignored), or null when the book has none.
  Uint8List? resource(String href) => _archive.contents(fileOnly(href));

  Uint8List? coverData() => coverHref == null ? null : resource(coverHref!);

  // MARK: Styles

  /// The stylesheets of an EPUB chapter, in document order: the files its `<link rel="stylesheet">` tags name and
  /// its `<style>` blocks.
  static List<EpubStyleSource> styleSources(String html) {
    final out = <EpubStyleSource>[];
    final regex = RegExp(r'<link\b[^>]*>|<style\b[^>]*>(.*?)</style\s*>', caseSensitive: false, dotAll: true);
    for (final match in regex.allMatches(html)) {
      final tag = match.group(0)!;
      if (tag.toLowerCase().startsWith('<link')) {
        final rel = _tagAttribute('rel', tag)?.toLowerCase().split(RegExp(r'\s+')) ?? const [];
        final href = _tagAttribute('href', tag);
        if (!rel.contains('stylesheet') || href == null || href.isEmpty) continue;
        out.add(EpubStyleSource.file(href));
      } else if (match.group(1) != null) {
        out.add(EpubStyleSource.inline(match.group(1)!));
      }
    }
    return out;
  }

  static String? _tagAttribute(String name, String tag) {
    final regex = RegExp('\\b$name\\s*=\\s*(?:"([^"]*)"|\'([^\']*)\'|([^\\s>]+))', caseSensitive: false);
    final match = regex.firstMatch(tag);
    if (match == null) return null;
    for (var g = 1; g <= 3; g++) {
      final v = match.group(g);
      if (v != null) return v;
    }
    return null;
  }

  /// The book's CSS that applies to the chapter at zip path [chapterHref] with source [html].
  String cssForChapter(String chapterHref, String html) {
    final parts = <String>[];
    for (final source in styleSources(html)) {
      if (source.inline != null) {
        parts.add(source.inline!);
      } else {
        final path = resolve(source.file!, chapterHref, keepFragment: false);
        final data = resource(path);
        if (data != null) {
          try {
            parts.add(utf8.decode(data));
          } catch (_) {}
        }
      }
    }
    return parts.join('\n');
  }

  // MARK: Manifest and cover

  static Map<String, _ManifestItem> _readManifest(MarkupElement package, String packagePath) {
    final manifest = <String, _ManifestItem>{};
    for (final item in package.descendantsNamed('item')) {
      if (item.parent?.localName != 'manifest') continue;
      final id = item.attr('id');
      if (id.isEmpty || !item.hasAttr('href')) continue;
      manifest[id] = _ManifestItem(
        id: id,
        href: resolve(item.attr('href'), packagePath, keepFragment: false),
        mediaType: item.attr('media-type'),
        properties: item.attr('properties').split(RegExp(r'\s+')).where((s) => s.isNotEmpty).toSet(),
      );
    }
    return manifest;
  }

  static List<_ManifestItem> _sorted(Map<String, _ManifestItem> manifest) =>
      manifest.values.toList()..sort((a, b) => a.id.compareTo(b.id));

  /// EPUB 3 `cover-image`, else EPUB 2 `<meta name="cover">`.
  static String? _coverHref(MarkupElement package, Map<String, _ManifestItem> manifest) {
    for (final item in _sorted(manifest)) {
      if (item.properties.contains('cover-image')) return item.href;
    }
    for (final meta in package.descendantsNamed('meta')) {
      if (meta.attr('name') == 'cover') return manifest[meta.attr('content')]?.href;
    }
    return null;
  }

  /// The EPUB 3 nav, else the NCX.
  static (List<EpubTocEntry>, EpubTocSource) _readToc(
    BookZip archive,
    Map<String, _ManifestItem> manifest,
    String ncxId,
  ) {
    final items = _sorted(manifest);
    for (final nav in items) {
      if (!nav.properties.contains('nav')) continue;
      final data = archive.contents(nav.href);
      if (data == null) break;
      final parsed = _parseNav(data, nav.href);
      if (parsed != null) return (parsed, EpubTocSource.nav);
      break;
    }
    _ManifestItem? ncx = manifest[ncxId];
    ncx ??= items.where((i) => i.mediaType == 'application/x-dtbncx+xml').firstOrNull;
    if (ncx != null) {
      final data = archive.contents(ncx.href);
      if (data != null) {
        try {
          return (_parseNcx(data, ncx.href), EpubTocSource.ncx);
        } on EpubException {
          // fall through
        }
      }
    }
    return (const [], EpubTocSource.none);
  }

  // MARK: Package

  static EpubMetadata _readMetadata(MarkupElement package) {
    final metas = package.descendantsNamed('metadata');
    final metadata = metas.isEmpty ? null : metas.first;
    final all = metadata == null ? const <MarkupElement>[] : metadata.descendants.toList();
    List<MarkupElement> named(String n) => all.where((e) => e.localName == n).toList();

    // EPUB 3 refinements: `<meta refines="#id" property="...">value</meta>`.
    final refinements = <String, Map<String, String>>{};
    for (final meta in named('meta')) {
      final refines = meta.attr('refines');
      if (!refines.startsWith('#')) continue;
      final id = refines.substring(1);
      final property = meta.attr('property');
      final map = refinements.putIfAbsent(id, () => {});
      map.putIfAbsent(property, () => meta.text);
    }
    final titles = named('title').where((e) => e.name.startsWith('dc:') || e.name == 'title').toList();
    MarkupElement? main;
    for (final t in titles) {
      if (refinements[t.attr('id')]?['title-type'] == 'main') {
        main = t;
        break;
      }
    }
    main ??= titles.firstOrNull;
    MarkupElement? author;
    for (final creator in named('creator')) {
      final role = (refinements[creator.attr('id')]?['role'] ?? creator.attrLocal('role')).toLowerCase();
      if (role.isEmpty || role == 'aut') {
        author = creator;
        break;
      }
    }
    final identifiers = named('identifier');
    final uniqueId = package.attr('unique-identifier');
    MarkupElement? identifier;
    if (uniqueId.isNotEmpty) {
      identifier = identifiers.where((e) => e.attr('id') == uniqueId).firstOrNull;
    }
    identifier ??= identifiers.firstOrNull;
    String? text(MarkupElement? e) {
      final v = e?.text;
      return v == null || v.isEmpty ? null : v;
    }

    return EpubMetadata(
      title: text(main),
      author: text(author),
      language: text(named('language').firstOrNull),
      identifier: text(identifier),
    );
  }

  // MARK: Table of contents

  static List<EpubTocEntry>? _parseNav(Uint8List data, String path) {
    final String html;
    try {
      html = utf8.decode(data);
    } catch (_) {
      return null;
    }
    final doc = parseMarkup(html, html: true);
    MarkupElement? toc;
    for (final nav in doc.descendantsNamed('nav')) {
      if (nav.attr('epub:type').split(RegExp(r'\s+')).contains('toc')) {
        toc = nav;
        break;
      }
    }
    if (toc == null) return null;
    final list = toc.elements.where((e) => e.name == 'ol').firstOrNull;
    if (list == null) return null;
    return _navList(list, path, 1);
  }

  static List<EpubTocEntry> _navList(MarkupElement list, String path, int level) {
    return [
      for (final item in list.elements.where((e) => e.name == 'li'))
        () {
          final label = item.elements.where((e) => e.name == 'a' || e.name == 'span').firstOrNull;
          final href = label != null && label.name == 'a' ? label.attr('href') : '';
          final nested = item.elements.where((e) => e.name == 'ol').firstOrNull;
          return EpubTocEntry(
            title: label?.text ?? '',
            href: href.isEmpty ? '' : resolve(href, path, keepFragment: true),
            level: level,
            children: nested == null ? const [] : _navList(nested, path, level + 1),
          );
        }(),
    ];
  }

  static List<EpubTocEntry> _parseNcx(Uint8List data, String path) {
    final doc = _xml(data);
    final maps = doc.descendantsNamed('navMap');
    if (maps.isEmpty) return const [];
    return _ncxPoints(maps.first, path, 1);
  }

  static List<EpubTocEntry> _ncxPoints(MarkupElement parent, String path, int level) {
    return [
      for (final point in parent.elements.where((e) => e.localName == 'navPoint'))
        () {
          final label = point.elements.where((e) => e.localName == 'navLabel').firstOrNull;
          final text = label?.descendantsNamed('text').firstOrNull;
          final src = point.elements.where((e) => e.localName == 'content').firstOrNull?.attr('src') ?? '';
          return EpubTocEntry(
            title: text?.text ?? '',
            href: src.isEmpty ? '' : resolve(src, path, keepFragment: true),
            level: level,
            children: _ncxPoints(point, path, level + 1),
          );
        }(),
    ];
  }

  // MARK: Chapters

  static List<EpubChapter> _buildChapters(List<EpubSpineItem> spine, List<EpubTocEntry> toc, BookZip archive) {
    // Depth first, the first entry for each file.
    final names = <String, ({String title, String? volume})>{};
    void walk(List<EpubTocEntry> entries, EpubTocEntry? parent) {
      for (final entry in entries) {
        final file = fileOnly(entry.href);
        if (file.isNotEmpty && !names.containsKey(file)) {
          final String? volume = entry.level > 1
              ? parent?.title
              : (entry.children.isEmpty ? null : entry.title);
          names[file] = (title: entry.title, volume: volume);
        }
        walk(entry.children, entry.level == 1 ? entry : parent);
      }
    }

    walk(toc, null);

    final out = <EpubChapter>[];
    var index = 0;
    for (final item in spine.where((s) => s.linear)) {
      final known = names[item.href];
      final knownTitle = known?.title;
      final name = (knownTitle != null && knownTitle.isNotEmpty ? knownTitle : null) ??
          _htmlTitle(item.href, archive) ??
          _baseNameWithoutExtension(item.href);
      out.add(EpubChapter(number: ++index, name: name, href: item.href, volume: known?.volume));
    }
    return out;
  }

  static String? _htmlTitle(String path, BookZip archive) {
    final data = archive.contents(path);
    if (data == null) return null;
    try {
      final title = parseMarkup(utf8.decode(data), html: true).title;
      return title.isEmpty ? null : title;
    } catch (_) {
      return null;
    }
  }

  static String _baseNameWithoutExtension(String path) {
    final name = path.substring(path.lastIndexOf('/') + 1);
    final dot = name.lastIndexOf('.');
    return dot <= 0 ? name : name.substring(0, dot);
  }

  // MARK: Paths and XML

  static MarkupDocument _xml(Uint8List data) {
    String text;
    try {
      text = utf8.decode(data);
    } catch (_) {
      text = latin1.decode(data);
    }
    return parseMarkup(text);
  }

  /// Resolves [href] against the zip path of the file holding it: percent-decoded, `..` folded.
  static String resolve(String href, String base, {required bool keepFragment}) {
    var path = href;
    var fragment = '';
    final hash = href.indexOf('#');
    if (hash >= 0) {
      path = href.substring(0, hash);
      fragment = href.substring(hash);
    }
    path = percentDecode(path);
    if (path.startsWith('/')) {
      path = path.substring(1);
    } else {
      final slash = base.lastIndexOf('/');
      final directory = slash < 0 ? '' : base.substring(0, slash);
      path = directory.isEmpty ? path : '$directory/$path';
    }
    return fold(path) + (keepFragment ? fragment : '');
  }

  static String fold(String path) {
    final parts = <String>[];
    for (final part in path.split('/')) {
      if (part.isEmpty || part == '.') continue;
      if (part == '..') {
        if (parts.isNotEmpty) parts.removeLast();
      } else {
        parts.add(part);
      }
    }
    return parts.join('/');
  }

  static String percentDecode(String text) {
    try {
      return Uri.decodeComponent(text);
    } catch (_) {
      return text;
    }
  }

  static String fileOnly(String href) {
    final hash = href.indexOf('#');
    return hash < 0 ? href : href.substring(0, hash);
  }
}

class _ManifestItem {
  const _ManifestItem({required this.id, required this.href, required this.mediaType, required this.properties});
  final String id;
  final String href;
  final String mediaType;
  final Set<String> properties;
}
