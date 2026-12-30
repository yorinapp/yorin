import 'manga.dart';

/// When a stored series can't be found at its source any more, and how to find it again from the source's own list
/// (Android `SeriesRelink`, 0.23.3).
abstract final class SeriesRelink {
  static final _staleStatus = RegExp(r'\b(?:HTTP|status)\D{0,12}\b(404|410)\b', caseSensitive: false);

  /// Whether [error] looks like the source not finding the series from what is stored: the site answering 404 or 410
  /// for it, or the extension missing a value it keeps for the series (a null pointer). A site that is down or
  /// refusing us says nothing about the stored series.
  static bool isStaleLink(Object error) => _staleStatus.hasMatch('$error') || '$error'.contains('NullPointerException');

  /// The one result titled like [title] (ignoring case and spacing); null for none or several. When [author] is
  /// known, a result that names a different author isn't it, and it settles several results of the same title.
  static SourceManga? match(String title, List<SourceManga> results, {String? author}) {
    final wanted = _normalized(title);
    if (wanted.isEmpty) return null;
    final seen = <String>{};
    final titled = [
      for (final r in results)
        if (_normalized(r.title) == wanted && seen.add(r.url)) r,
    ];
    final wantedAuthor = _normalized(author ?? '');
    final candidates = wantedAuthor.isEmpty
        ? titled
        : [
            for (final r in titled)
              if (_normalized(r.author ?? '').isEmpty || _normalized(r.author ?? '') == wantedAuthor) r,
          ];
    return candidates.length == 1 ? candidates.single : null;
  }

  static String _normalized(String text) => text.trim().replaceAll(RegExp(r'\s+'), ' ').toLowerCase();
}
