import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/app/services/webview_service.dart';
import 'package:yorin/data/db/records.dart';
import 'package:yorin/features/search/global_search_model.dart';
import 'package:yorin/features/search/search_hit.dart';
import 'package:yorin/features/search/search_logic.dart';
import 'package:yorin/features/search/unified_search_model.dart';
import 'package:yorin/sources/media/media_errors.dart';
import 'package:yorin/sources/runtime/http_models.dart';

MangaRecord _manga(int id, String title, {int source = 1, bool favorite = true}) =>
    MangaRecord(id: id, source: source, url: '/$id', title: title, favorite: favorite);

SearchHit _hit(String id, SearchSection kind) => SearchHit(id: id, title: id, key: '${kind.name}|$id', kind: kind);

void main() {
  group('normalizeTitle (iOS TitleNormalizer)', () {
    test('ignores case, accents, width, punctuation and spacing', () {
      expect(normalizeTitle('Kaguya-sama: Love Is War'), normalizeTitle('kaguya sama love is war'));
      expect(normalizeTitle('Re:Zero'), normalizeTitle('Re Zero'));
      expect(normalizeTitle('Pokémon'), normalizeTitle('pokemon'));
      expect(normalizeTitle('ＡＢＣ'), 'abc');
      expect(normalizeTitle('進撃の巨人'), '進撃の巨人');
    });
  });

  group('duplicateManga (iOS DuplicateFinder)', () {
    test('finds library entries with the same normalised title, other sources first', () {
      final adding = _manga(1, 'One Piece', source: 5, favorite: false);
      final library = [
        _manga(2, 'one-piece', source: 5),
        _manga(3, 'ONE PIECE', source: 9),
        _manga(4, 'Naruto', source: 9),
        _manga(5, 'One Piece', source: 7, favorite: false),
      ];
      expect([for (final m in duplicateManga(adding, library)) m.id], [3, 2]);
    });

    test('the entry itself is no duplicate', () {
      final adding = _manga(1, 'Berserk');
      expect(duplicateManga(adding, [adding]), isEmpty);
    });
  });

  group('challengePageIn (iOS WebPage.challenge(in:))', () {
    test('a Cloudflare check opens the root of its host', () {
      final page = challengePageIn(HttpChallengeException(Uri.parse('https://api.example.com/v1/search?q=a')));
      expect(page, WebPage(Uri.parse('https://api.example.com/')));
      expect(challengePageIn(ChallengeRequired('site.org'))?.url.host, 'site.org');
    });

    test('other failures have no page', () {
      expect(challengePageIn(Exception('boom')), isNull);
    });
  });

  group('moveDetectedAnime (iOS UnifiedSearchView.moveDetectedAnime)', () {
    test('moves detected cards from Movies and TV shows under Anime once', () {
      final state = UnifiedSearchState(
        searched: 'q',
        movies: [_hit('m1', SearchSection.movies), _hit('m2', SearchSection.movies)],
        shows: [_hit('s1', SearchSection.shows)],
        anime: [_hit('m2', SearchSection.anime)],
      );
      final moved = UnifiedSearchLogic.moveDetectedAnime(
        state,
        [_hit('m2', SearchSection.anime), _hit('s1', SearchSection.anime)],
        toAnime: true,
      );
      expect([for (final h in moved.movies) h.id], ['m1']);
      expect(moved.shows, isEmpty);
      // The ones not under Anime yet join the catalogs' anime, after AniList's (iOS `animeCatalog`).
      expect([for (final h in moved.anime!) h.id], ['m2']);
      expect([for (final h in moved.animeCatalog) h.id], ['s1']);
    });

    test('without Anime in the scope the cards only leave Movies and TV shows', () {
      final state = UnifiedSearchState(searched: 'q', movies: [_hit('m1', SearchSection.movies)], shows: const []);
      final moved = UnifiedSearchLogic.moveDetectedAnime(state, [_hit('m1', SearchSection.anime)], toAnime: false);
      expect(moved.movies, isEmpty);
      expect(moved.anime, isNull);
      expect(moved.animeCatalog, isEmpty);
    });
  });
}
