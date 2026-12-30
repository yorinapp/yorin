import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/domain/media/anime_seasons.dart';
import 'package:yorin/data/db/media_records.dart' show MediaKind;
import 'package:yorin/domain/media/title_alias_rules.dart';
import 'package:yorin/features/media_show/detail/anime_season_row.dart';
import 'package:yorin/features/media_show/detail/media_continue_hint.dart';
import 'package:yorin/features/media_show/detail/media_source_switcher.dart';
import 'package:yorin/sources/media/media_models.dart';

AnimeSeason _season(int id, String title, {int? number, int? year}) => AnimeSeason(
      id: id,
      kind: AnimeSeasonKind.main,
      label: 'S${number ?? 1}',
      number: number,
      title: title,
      year: year,
    );

MediaItem _item(String title, {String? year}) =>
    MediaItem.fromJson({'url': '/$title', 'title': title, 'year': ?year});

void main() {
  group('TitleAliasRules', () {
    test('shows the English title only while on, for anime, when different', () {
      expect(TitleAliasRules.display(title: 'Sousou no Frieren', hasKind: true, englishOn: true, english: 'Frieren'),
          'Frieren');
      expect(TitleAliasRules.display(title: 'Sousou no Frieren', hasKind: true, englishOn: false, english: 'Frieren'),
          'Sousou no Frieren');
      expect(TitleAliasRules.display(title: 'Dune', hasKind: false, englishOn: true, english: 'Other'), 'Dune');
      expect(TitleAliasRules.display(title: 'One Piece', hasKind: true, englishOn: true, english: 'ONE PIECE!'),
          'One Piece');
    });

    test('other name is the original while English shows, else the English', () {
      expect(TitleAliasRules.otherName(title: 'Sousou no Frieren', hasKind: true, englishOn: true, english: 'Frieren'),
          'Sousou no Frieren');
      expect(TitleAliasRules.otherName(title: 'Sousou no Frieren', hasKind: true, englishOn: false, english: 'Frieren'),
          'Frieren');
      expect(TitleAliasRules.otherName(title: 'X', hasKind: true, englishOn: false, english: '  '), isNull);
    });
  });

  test('continue hint clock and text', () {
    expect(WatchContinueHint.clock(751000), '12:31');
    expect(WatchContinueHint.clock(3725000), '1:02:05');
    const hint = WatchContinueHint(episodeId: 1, episodeNumber: 3, positionMs: 751000, deviceName: 'iPad', updatedAt: 0);
    expect(hint.text, 'Continue at 12:31 · iPad');
  });

  group('MediaSourceSwitcher', () {
    test('only anime from a source switch', () {
      expect(MediaSourceSwitcher.supports(sourceId: 5, kind: MediaKind.anime), isTrue);
      expect(MediaSourceSwitcher.supports(sourceId: 5, kind: MediaKind.tv), isFalse);
    });

    test('names the current choice, else All sources', () {
      const choices = [WatchChoice(key: 'source:5', name: 'TestMedia')];
      expect(MediaSourceSwitcher.name('source:5', choices), 'TestMedia');
      expect(MediaSourceSwitcher.name('source:9', choices), 'All sources');
      expect(WatchChoice.sourceIdOf('source:5'), 5);
    });

    test('not found reads like iOS', () {
      expect(const WatchSourceNotFound(tried: 'B', current: 'A').toString(),
          "B doesn't have this title. Still watching from A.");
    });
  });

  group('AnimeSeasonFinder.best', () {
    final s1 = _season(1, 'Kaguya-sama wa Kokurasetai', number: 1, year: 2019);
    final s2 = _season(2, 'Kaguya-sama wa Kokurasetai Season 2', number: 2, year: 2020);

    test('takes the strong match within a year', () {
      final best = AnimeSeasonFinder.best(s2, siblings: [s1, s2], candidates: [
        _item('Kaguya-sama wa Kokurasetai', year: '2019'),
        _item('Kaguya-sama wa Kokurasetai Season 2', year: '2020'),
      ]);
      expect(best?.title, 'Kaguya-sama wa Kokurasetai Season 2');
    });

    test('skips a candidate years apart', () {
      final best = AnimeSeasonFinder.best(s2, siblings: [s1, s2], candidates: [
        _item('Kaguya-sama wa Kokurasetai Season 2', year: '2015'),
      ]);
      expect(best, isNull);
    });
  });
}
