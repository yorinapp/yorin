/// Project Gutenberg as a built-in source (`md5("novel/gutenberg")`, library url = the ebook number). The site's OPDS 2
/// feed is for testing and on request only, so this reads the public OPDS 1 catalog at `/ebooks/search.opds/`. Robot
/// policy: requests go one at a time, two seconds apart ([GentleRequestPacer]).
///
/// A list page (popular, search) has one navigation entry per book (`/ebooks/<n>.opds`, its author as the summary); a
/// book's own page has the acquisition links.
library;

import 'dart:async';

import 'opds.dart';

class GutenbergEntry {
  const GutenbergEntry({required this.number, required this.title, this.author});
  final int number;
  final String title;
  final String? author;

  @override
  bool operator ==(Object other) =>
      other is GutenbergEntry && other.number == number && other.title == title && other.author == author;

  @override
  int get hashCode => Object.hash(number, title, author);
}

abstract final class Gutenberg {
  static const host = 'www.gutenberg.org';
  static const catalog = 'https://www.gutenberg.org/ebooks/search.opds/';

  /// The pause between two requests to the site.
  static const gap = Duration(seconds: 2);

  static String get popularUrl => '$catalog?sort_order=downloads';

  static String searchUrl(String query) => '$catalog?query=${Opds.encodeComponent(query.trim())}';

  static String detailUrl(int number) => 'https://$host/ebooks/$number.opds';

  /// A book's cover (its own file under `/cache/epub/`).
  static String coverUrl(int number) => 'https://$host/cache/epub/$number/pg$number.cover.medium.jpg';

  static String thumbnailUrl(int number) => 'https://$host/cache/epub/$number/pg$number.cover.small.jpg';

  /// Whether [url] is a page of the site (the only place a cursor may point to).
  static bool isSiteUrl(String url) {
    final uri = Uri.tryParse(url);
    return uri != null && uri.scheme == 'https' && uri.host == host;
  }

  static bool _isDigit(int c) => c >= 0x30 && c <= 0x39;

  /// The ebook number in `https://www.gutenberg.org/ebooks/345`, `/ebooks/345.opds`, `/ebooks/345.epub3.images` or
  /// an id like `urn:gutenberg:345:2`. Subject, author and search pages have none.
  static int? ebookNumber(String text) {
    const urn = 'urn:gutenberg:';
    if (text.startsWith(urn)) {
      final first = text.substring(urn.length).split(':').first;
      return int.tryParse(first);
    }
    final uri = Uri.tryParse(text);
    final String path;
    if (uri != null && uri.scheme.isNotEmpty) {
      path = uri.path;
    } else {
      var end = text.length;
      for (var i = 0; i < text.length; i++) {
        if (text[i] == '?' || text[i] == '#') {
          end = i;
          break;
        }
      }
      path = text.substring(0, end);
    }
    const prefix = '/ebooks/';
    if (!path.startsWith(prefix)) return null;
    final rest = path.substring(prefix.length);
    var n = 0;
    while (n < rest.length && _isDigit(rest.codeUnitAt(n))) {
      n++;
    }
    if (n == 0) return null;
    final tail = rest.substring(n);
    if (!(tail.isEmpty || tail.startsWith('.'))) return null;
    return int.tryParse(rest.substring(0, n));
  }

  /// The books of a list page, in order (its navigation entries that point at one book).
  static List<GutenbergEntry> entries(OpdsFeed feed) {
    final out = <GutenbergEntry>[];
    for (final link in feed.navigation) {
      if (Uri.tryParse(link.href)?.host != host) continue;
      final number = ebookNumber(link.href);
      if (number == null) continue;
      final author = link.summary == null ? '' : displayName(link.summary!);
      out.add(GutenbergEntry(number: number, title: link.title, author: author.isEmpty ? null : author));
    }
    return out;
  }

  /// "Stoker, Bram" as "Bram Stoker" (one comma only; anything else as it is).
  static String displayName(String name) {
    final trimmed = name.trim();
    final parts = trimmed.split(',');
    if (parts.length != 2) return trimmed;
    final first = parts[1].trim();
    if (first.isEmpty) return trimmed;
    return '$first ${parts[0].trim()}';
  }

  /// The blurb of a book page: the text after "Summary:" up to the next field. The page's `content` is the whole
  /// catalog record, flattened; null when it has no summary.
  static String? summary(String content) {
    final at = content.indexOf('Summary:');
    if (at < 0) return null;
    final after = content.substring(at + 'Summary:'.length);
    var end = after.length;
    for (final marker in const ['Reading Level:', 'Author:', 'EBook No.:', 'Credits:']) {
      final i = after.indexOf(marker);
      if (i >= 0 && i < end) end = i;
    }
    final text = after.substring(0, end).trim();
    return text.isEmpty ? null : text;
  }
}

/// Runs requests one at a time with `gap` between the end of one and the start of the next.
class GentleRequestPacer {
  GentleRequestPacer({this.gap = Gutenberg.gap});

  final Duration gap;
  DateTime? _lastEnd;
  bool _busy = false;
  final List<Completer<void>> _waiters = [];

  Future<T> run<T>(Future<T> Function() request) async {
    await _acquire();
    try {
      final last = _lastEnd;
      if (last != null) {
        final wait = last.add(gap).difference(DateTime.now());
        if (!wait.isNegative && wait > Duration.zero) await Future<void>.delayed(wait);
      }
      try {
        return await request();
      } finally {
        _lastEnd = DateTime.now();
      }
    } finally {
      _release();
    }
  }

  Future<void> _acquire() {
    if (_busy) {
      final c = Completer<void>();
      _waiters.add(c);
      return c.future;
    }
    _busy = true;
    return Future.value();
  }

  void _release() {
    if (_waiters.isEmpty) {
      _busy = false;
    } else {
      _waiters.removeAt(0).complete();
    }
  }
}
