/// Entry points into the habits screens, pushed on the current tab's navigator like the SwiftUI `Route`s
/// (`.stats`, `.recaps`, `.recap`, `.readingDay`, `.yearInReview`, `.bingeQueue`, `.topLists`, `.topList`). Settings
/// and the details page call these; no router entries are needed.
library;

import 'package:cupertino_ui/cupertino_ui.dart';

import 'binge_queue_screen.dart';
import 'day_chapters_screen.dart';
import 'reading_habits_settings.dart';
import 'recap_detail_screen.dart';
import 'recap_models.dart';
import 'recaps_screen.dart';
import 'stats_screen.dart';
import 'top_lists_screen.dart';
import 'year_in_review_screen.dart';
import '../../design/widgets/yorin_page_route.dart';

Future<T?> _push<T>(BuildContext context, Widget page) =>
    Navigator.of(context).push<T>(YorinPageRoute<T>(builder: (_) => page));

/// Statistics (iOS `Route.stats`; Settings opens it).
Future<void> openStats(BuildContext context) => _push(context, const StatsScreen());

/// Weekly and monthly recaps (`Route.recaps`).
Future<void> openRecaps(BuildContext context) => _push(context, const RecapsScreen());

/// One period's recap (`Route.recap`); [library] saves loading the history again when the caller has it, and
/// [recap] working the period out again.
Future<void> openRecap(BuildContext context, RecapPeriod period, {RecapLibrary? library, Recap? recap}) =>
    _push(context, RecapDetailScreen(period: period, library: library, recap: recap));

/// One day's finished chapters (`Route.readingDay`).
Future<void> openReadingDay(BuildContext context, DateTime day) => _push(context, DayChaptersScreen(day: day));

/// The year in review (`Route.yearInReview`).
Future<void> openYearInReview(BuildContext context, int year) => _push(context, YearInReviewScreen(year: year));

/// The Binge queue (`Route.bingeQueue`); [todayList] shows today's plan.
Future<void> openBingeQueue(BuildContext context, {bool todayList = false}) =>
    _push(context, BingeQueueScreen(todayList: todayList));

/// The top lists (`Route.topLists`).
Future<void> openTopLists(BuildContext context) => _push(context, const TopListsScreen());

/// One top list (`Route.topList`).
Future<void> openTopList(BuildContext context, String listId) => _push(context, TopListScreen(listId: listId));

/// Settings > Reading habits.
Future<void> openReadingHabitsSettings(BuildContext context) => _push(context, const ReadingHabitsSettingsScreen());
