// The full From <source> list (docs/suggestions.md, "Full list"): further pages of each query, a query ending on an
// empty or repeated page, five pages at most.
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/suggestions/suggestions_service.dart';
import 'package:yorin/domain/manga.dart';
import 'package:yorin/domain/media/media_http.dart';
import 'package:yorin/domain/suggestions/suggestions.dart';
import 'package:yorin/sources/manga_source.dart';

class _Source implements MangaSource {
  _Source(this.answer);

  /// Urls for a query's page.
  final List<String> Function(String query, int page) answer;
  final List<(String, int)> asked = [];

  @override
  int get id => 7;

  @override
  Future<MangasPage> search(String query, int page) async {
    asked.add((query, page));
    return MangasPage([for (final url in answer(query, page)) SourceManga(url: url, title: 'Title $url')], hasNextPage: true);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

const _series = SourceManga(url: '/self', title: 'Lantern');

Future<FromSourcePager> _pager(_Source source) =>
    SuggestionsService(http: DioMediaHttp()).fromSourcePager(source: source, series: _series);

void main() {
  test('asks pages up to the fifth and keeps everything for the full list', () async {
    final source = _Source((q, page) => [for (var i = 0; i < 10; i++) '/$page/$i']);
    final pager = await _pager(source);
    expect(pager.items(suggestionsFullCap), hasLength(10));
    while (pager.hasMore) {
      await pager.loadMore();
    }
    expect([for (final (_, page) in source.asked) page], [1, 2, 3, 4, 5]);
    expect(pager.items(suggestionsFullCap), hasLength(50));
    expect(pager.items(suggestionsRowCap), hasLength(suggestionsRowCap));
  });

  test('a repeated page ends the query', () async {
    final source = _Source((q, page) => ['/a', '/b']);
    final pager = await _pager(source);
    await pager.loadMore();
    expect(pager.hasMore, isFalse);
    expect(source.asked, hasLength(2));
  });

  test('an empty page ends the query', () async {
    final source = _Source((q, page) => page == 1 ? ['/a'] : []);
    final pager = await _pager(source);
    await pager.loadMore();
    expect(pager.hasMore, isFalse);
    expect(source.asked, hasLength(2));
  });
}
