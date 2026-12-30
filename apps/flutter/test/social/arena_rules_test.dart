import 'package:flutter/widgets.dart' show Locale;
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/l10n/l10n.dart';
import 'package:yorin/social/core/arena_memory.dart';
import 'package:yorin/social/core/arena_rules.dart';
import 'package:yorin/social/core/cards.dart';
import 'package:yorin/social/core/friends_models.dart';

void main() {
  final l10n = lookupL10n(const Locale('en'));

  group('levels and tiers', () {
    test('levels need 50 × n × (n + 1) XP', () {
      expect(ArenaLevel(0).level, 0);
      expect(ArenaLevel(99).level, 0);
      expect(ArenaLevel(100).level, 1);
      expect(ArenaLevel(300).level, 2);
      expect(ArenaLevel(100).toNext, 200);
    });

    test('tiers by season XP', () {
      expect(ArenaTier.forXP(0), ArenaTier.bronze);
      expect(ArenaTier.forXP(1500), ArenaTier.gold);
      expect(ArenaTier.forXP(9999), ArenaTier.legend);
      expect(ArenaTier.legend.next, isNull);
    });

    test('countdown text', () {
      expect(ArenaChallenges.countdown(l10n, const Duration(days: 2, hours: 4)), '2d 4h');
      expect(ArenaChallenges.countdown(l10n, const Duration(hours: 3, minutes: 12)), '3h 12m');
      expect(ArenaChallenges.countdown(l10n, Duration.zero), '<1m');
    });
  });

  group('quests', () {
    test('three quests a day, the same for everyone', () {
      final today = ArenaQuests.on('2026-12-15');
      expect(today, hasLength(ArenaQuests.perDay));
      expect(ArenaQuests.on('2026-12-15'), today);
    });
  });

  group('bets', () {
    test('stakes run 10 to 100 in tens', () {
      expect(ArenaBets.stakes.first, 10);
      expect(ArenaBets.stakes.last, 100);
      expect(ArenaBets.stakes, hasLength(10));
    });
  });

  group('alerts', () {
    test('several overtakes become one notification', () {
      expect(ArenaOvertake.capped(['a', 'b', 'c']), ['a (+2 more)']);
      expect(ArenaOvertake.capped(['a']), ['a']);
      expect(ArenaOvertake.capped([]), isEmpty);
    });

    test('names of reactors, newest first', () {
      final now = DateTime.utc(2026, 12, 15);
      final names = {'a': 'Riku', 'b': 'Anna', 'c': 'Milo'};
      expect(SocialAlerts.people([('a', now)], names), 'Riku');
      expect(SocialAlerts.people([('a', now), ('b', now.add(const Duration(minutes: 1)))], names), 'Anna and Riku');
      expect(SocialAlerts.people([('a', now), ('b', now), ('c', now)], names), endsWith('and 2 others'));
    });

    test('a single reaction names the read', () {
      final reaction = FeedReaction(
        ownerId: 'me',
        clientId: 'x',
        reactorId: 'a',
        emoji: '🔥',
        createdAt: DateTime.utc(2026, 12, 15),
        read: const EmbeddedRead(seriesTitle: 'Vagabond', chapterNumber: 41),
      );
      final messages = SocialAlerts.messages([reaction], const [], {'a': 'Riku'});
      expect(messages.single, startsWith('Riku reacted 🔥 to Vagabond'));
    });
  });

  group('cards', () {
    test('serial numbers pad to four digits', () {
      expect(CardSpec.cardNumber(l10n, 3), 'No. 0003');
      expect(CardSpec.cardNumber(l10n, 12345), 'No. 12345');
    });

    test('art fill sides round and clamp', () {
      expect(CardArtFill.normalized(0.004), 0);
      expect(CardArtFill.normalized(0.12345), 0.123);
      expect(CardArtFill.normalized(0.9), 0.5);
    });

    test('the panel inside the bars leaves a pixel on barred sides', () {
      const fill = CardArtFill(top: 0.1, bottom: 0.1);
      final rect = fill.innerRect(100, 200);
      expect(rect, (left: 0, top: 21, right: 100, bottom: 179));
      expect(CardArtFill.none.innerRect(100, 200), (left: 0, top: 0, right: 100, bottom: 200));
    });

    test('grades', () {
      expect(CardGrade.parse('L').rank, 'A');
      expect(CardGrade.parse('?'), CardGrade.common);
      expect(CardGrade.rare.isFeedWorthy, isTrue);
      expect(CardGrade.uncommon.isFeedWorthy, isFalse);
    });
  });
}
