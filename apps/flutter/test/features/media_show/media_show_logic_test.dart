import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/features/media_show/detail/episode_display.dart';
import 'package:yorin/features/media_show/discover/discover_layout.dart';
import 'package:yorin/features/media_show/media_target.dart';
import 'package:yorin/features/media_show/show/anilist_show.dart';
import 'package:yorin/features/media_show/show/show_info.dart';

void main() {
  group('DiscoverLayout', () {
    test('drops rows that no longer exist and appends new ones', () {
      final result = DiscoverLayout.ordered(stored: ['b', 'gone', 'a'], available: ['a', 'b', 'c']);
      expect(result, ['b', 'a', 'c']);
    });

    test('move uses reorder semantics', () {
      expect(DiscoverLayout.move(['a', 'b', 'c'], 0, 3), ['b', 'c', 'a']);
      expect(DiscoverLayout.move(['a', 'b', 'c'], 2, 0), ['c', 'a', 'b']);
    });

    test('toggle hides and shows', () {
      final hidden = DiscoverLayout.toggle({}, 'a');
      expect(hidden, {'a'});
      expect(DiscoverLayout.toggle(hidden, 'a'), isEmpty);
    });

    test('source row ids round trip', () {
      expect(DiscoverLayout.sourceIdOf(DiscoverLayout.sourceRowId(7)), 7);
      expect(DiscoverLayout.sourceIdOf('trending'), isNull);
    });
  });

  group('EpisodeDisplay', () {
    test('encodes and decodes', () {
      const d = EpisodeDisplay(descending: true, hideFiller: true);
      final back = EpisodeDisplay.decode(d.encoded);
      expect(back?.descending, isTrue);
      expect(back?.hideFiller, isTrue);
      expect(back?.grid, isFalse);
    });

    test('an empty value decodes to nothing', () {
      expect(EpisodeDisplay.decode(''), isNull);
      expect(EpisodeDisplay.decode(null), isNull);
    });

    test('generic titles say nothing the number does not', () {
      expect(isGenericTitle('Episode 5'), isTrue);
      expect(isGenericTitle('EP.12'), isTrue);
      expect(isGenericTitle('The Beginning'), isFalse);
    });
  });

  group('media text', () {
    test('countdown reads naturally', () {
      expect(MediaCountdown.left(0), 'airing now');
      expect(MediaCountdown.left(90 * 60), 'in 1h 30m');
      expect(MediaCountdown.left(2 * 86400 + 3 * 3600), 'in 2d 3h');
    });

    test('time left in a title', () {
      expect(MediaCountdown.leftText(12 * 60000), '12m');
      expect(MediaCountdown.leftText(65 * 60000), '1h 05m');
    });

    test('target equality ignores the title', () {
      const a = MediaTarget(sourceId: 1, url: 'x', title: 'A');
      const b = MediaTarget(sourceId: 1, url: 'x', title: 'B');
      expect(a, b);
    });
  });

  group('show info', () {
    test('humanize turns enum names into words', () {
      expect(AniListShowClient.humanize('NOT_YET_RELEASED'), isNotNull);
      expect(AniListShowClient.humanize(null), isNull);
    });

    test('anime facts', () {
      final facts = ShowFacts.anime(year: '2023', format: 'TV', episodes: 12, status: 'Finished', studio: 'MAPPA');
      expect(facts.first.text, contains('2023'));
      expect(facts.first.text, contains('12 episodes'));
      expect(facts.last.text, 'MAPPA');
    });

    test('movie facts join year, runtime and certification', () {
      final text = ShowFacts.movie(year: '2019', runtimeMinutes: 125, certification: 'PG-13');
      expect(text, contains('2019'));
      expect(text, contains('PG-13'));
    });

    test('parses a runtime out of text', () {
      expect(ShowFacts.minutes('45 min'), 45);
      expect(ShowFacts.minutes(null), isNull);
    });
  });
}
