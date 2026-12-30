import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/social/core/league_zone.dart';

void main() {
  group('LeagueZone', () {
    test('Belgrade switches to summer time on the last Sunday of March at 01:00 UTC', () {
      final zone = LeagueZone.named('Europe/Belgrade');
      expect(zone.offsetAt(DateTime.utc(2026, 3, 29, 0, 59)), const Duration(hours: 1));
      expect(zone.offsetAt(DateTime.utc(2026, 3, 29, 1)), const Duration(hours: 2));
      expect(zone.offsetAt(DateTime.utc(2026, 10, 25, 0, 59)), const Duration(hours: 2));
      expect(zone.offsetAt(DateTime.utc(2026, 10, 25, 1)), const Duration(hours: 1));
    });

    test('days end at local midnight', () {
      final zone = LeagueZone.named('Europe/Belgrade');
      // 23:30 UTC on 1 July is 01:30 on 2 July in Belgrade.
      expect(zone.date(DateTime.utc(2026, 7, 1, 23, 30)).key, '2026-07-02');
      expect(zone.startOf(const LocalDate(2026, 7, 2)), DateTime.utc(2026, 7, 1, 22));
      expect(zone.startOf(const LocalDate(2026, 12, 2)), DateTime.utc(2026, 12, 1, 23));
    });

    test('an unknown zone is UTC', () {
      expect(LeagueZone.named('Mars/Olympus').offsetAt(DateTime.utc(2026, 7, 1)), Duration.zero);
    });

    test('LocalDate normalises, steps days and round-trips its key', () {
      expect(const LocalDate(2026, 1, 31).addDays(1).key, '2026-02-01');
      expect(LocalDate.parse('2026-11-11')?.key, '2026-11-11');
      expect(LocalDate.parse('nonsense'), isNull);
    });
  });
}
