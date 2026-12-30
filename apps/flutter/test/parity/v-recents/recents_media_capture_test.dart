// Parity captures of Recents in Anime mode, as `design-reference/ios-sim/recents-anime-light.png` (History: the
// Continue watching hero for Frieren E5 with 17 minutes left, then Today / Yesterday / an older day), plus the Updates
// page. Writes `recents-anime-*` and `recents-anime-updates-*` to `design-reference/flutter-ios/`.
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/db/media_records.dart';
import 'package:yorin/data/db/migrations.dart';
import 'package:yorin/data/db/providers.dart';
import 'package:yorin/data/db/yorin_database.dart';
import 'package:yorin/data/db/repositories/media_repository.dart';
import 'package:yorin/features/library/library_modes.dart';
import 'package:yorin/features/media_show/media_widgets.dart';
import 'package:yorin/features/recents/media_recents.dart';
import 'package:yorin/features/recents/recents_screen.dart';

import '../v-library/library_fixtures.dart' show fixedMode;
import '../v-search/harness.dart';

DateTime _at(int daysAgo, int hour, int minute) {
  final n = DateTime.now();
  return DateTime(n.year, n.month, n.day - daysAgo, hour, minute);
}

MediaRecord _media(int id, String title) =>
    MediaRecord(id: id, kind: MediaKind.anime, sourceId: 1, url: '/m/$id', title: title, favorite: true);

MediaHistoryItem _item(int id, String title, {required int episode, required DateTime at, int positionMs = 0, bool seen = false}) =>
    MediaHistoryItem(
      media: _media(id, title),
      episode: MediaEpisodeRecord(
        id: id * 100 + episode,
        mediaId: id,
        url: '/e/$id/$episode',
        name: 'Episode $episode',
        episodeNumber: episode.toDouble(),
        seen: seen,
        positionMs: positionMs,
        durationMs: seen ? 0 : 24 * 60000,
        dateFetch: at.millisecondsSinceEpoch,
      ),
      history: MediaHistoryRecord(id: id, episodeId: id * 100 + episode, lastSeen: at.millisecondsSinceEpoch),
    );

final _history = [
  _item(1, "Frieren: Beyond Journey's End", episode: 5, at: _at(0, 23, 36), positionMs: 7 * 60000),
  _item(2, 'The Apothecary Diaries', episode: 1, at: _at(1, 21, 35), seen: true),
  _item(3, 'Dandadan', episode: 3, at: _at(3, 20, 5), seen: true),
];

final _overrides = [
  databaseProvider.overrideWithValue(YorinDatabase.openInMemory(loadMigrationsFromDirectory(migrationAssetDir))),
  fixedMode(LibraryMode.anime),
  mediaRecentsHistoryProvider.overrideWith((ref, mode) => Stream.value(_history)),
  mediaRecentsUpdatesProvider.overrideWith(
    (ref, mode) => Stream.value([
      MediaUpdateItem(media: _media(1, "Frieren: Beyond Journey's End"), episode: _history[0].episode),
      MediaUpdateItem(media: _media(2, 'The Apothecary Diaries'), episode: _history[1].episode),
    ]),
  ),
  mediaRecentsUpcomingProvider.overrideWith(
    (ref, mode) async => [MediaAiring(media: _media(3, 'Dandadan'), episode: 4, airingAt: DateTime.now().add(const Duration(days: 2, hours: 4)))],
  ),
];

Widget _screen(BuildContext context) => MediaQuery(
      // The simulator's region shows a 24-hour clock.
      data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
      child: const RecentsScreen(),
    );

void main() {
  setUpAll(loadParityFonts);
  // The native capture's simulator writes dates day first ("MONDAY, 14 DEC"); Flutter reads the device region too.
  setUp(() => TestWidgetsFlutterBinding.instance.platformDispatcher.localeTestValue = const Locale('en', 'GB'));
  tearDown(() => TestWidgetsFlutterBinding.instance.platformDispatcher.clearLocaleTestValue());

  test('placeholder hue matches iOS (64-bit FNV mix mod 10007)', () {
    expect(MediaPlaceholderBox.hueOf("Frieren: Beyond Journey's End"), closeTo(0.58789, 1e-5));
    expect(MediaPlaceholderBox.hueOf('The Apothecary Diaries'), closeTo(0.75437, 1e-5));
  });

  parityCapture('recents-anime', tab: ParityTab.recents, overrides: _overrides, _screen);

  parityCapture('recents-anime-updates', tab: ParityTab.recents, overrides: _overrides, _screen,
      prepare: (tester) async {
    await tester.tap(find.text('Updates'));
    await tester.pump();
  });
}
