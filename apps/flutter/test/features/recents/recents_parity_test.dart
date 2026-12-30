import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/db/novel_records.dart';
import 'package:yorin/data/db/repositories/novel_repository.dart';
import 'package:yorin/features/recents/novel_recents.dart';
import 'package:yorin/features/recents/recents_logic.dart';
import 'package:yorin/features/recents/recents_model.dart';

NovelRecent _recent({required bool read, double progress = 0, required DateTime at}) => NovelRecent(
      novel: const NovelRecord(id: 1, sourceId: 1, url: '/n', title: 'Novel'),
      chapterId: 2,
      chapterName: 'Chapter 3',
      chapterProgress: progress,
      chapterRead: read,
      lastRead: at.millisecondsSinceEpoch,
    );

void main() {
  test('weeks start on the region first weekday (iOS Calendar.current)', () {
    expect(RecentsLogic.firstWeekdayForRegion('US'), DateTime.sunday);
    expect(RecentsLogic.firstWeekdayForRegion('jp'), DateTime.sunday);
    expect(RecentsLogic.firstWeekdayForRegion('DE'), DateTime.monday);
    expect(RecentsLogic.firstWeekdayForRegion('EG'), DateTime.saturday);
    expect(RecentsLogic.firstWeekdayForRegion(null), DateTime.monday);
  });

  test('marking one chapter read counts as finished now; a bulk mark does not (HabitStore.finishTime)', () {
    expect(RecentsNotifier.finishTime(markingRead: 1), isNotNull);
    expect(RecentsNotifier.finishTime(markingRead: 3), isNull);
  });

  test('a novel History row says the progress and when it was read', () {
    final now = DateTime(2026, 12, 16, 12);
    final at = now.subtract(const Duration(hours: 2));
    expect(novelRecentStatus(_recent(read: false, progress: 0.42, at: at), now: now), '42% · 2 hours ago');
    expect(novelRecentStatus(_recent(read: true, progress: 1, at: at), now: now), 'Finished · 2 hours ago');
    expect(novelRecentStatus(_recent(read: false, at: at), now: now), '2 hours ago');
  });
}
