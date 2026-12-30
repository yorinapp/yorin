import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/db/providers.dart' show chapterRepositoryProvider;
import '../../features/habits/habit_logic.dart' show HabitSummary;
import '../../features/habits/habit_plan.dart' show finishTimesProvider;
import '../../features/habits/habit_settings.dart' show habitSettingsProvider;
import '../../features/library/library_hooks.dart' show libraryHooksProvider;
import '../../features/recents/library_update/library_updater.dart' show libraryUpdaterProvider;
import '../../features/recents/library_update/update_notifications.dart';
import 'continue_reading.dart';
import 'deep_links.dart';
import '../../l10n/l10n.dart';

/// What Siri, Shortcuts and Google Assistant act on (iOS `AppIntents.swift`, `Habits/HabitIntents.swift`). The
/// intent names, phrases and replies are the iOS ones; the system registration (App Shortcuts on iOS, Android
/// shortcuts.xml / App Actions) is native glue on top of [AppIntentHandler] (see followUps).
enum AppIntentKind {
  continueReading('Continue Reading', 'Opens the reader on the chapter you were last reading.', 'book', [
    'Continue reading in Yorin',
    'Resume my manga in Yorin',
  ]),
  chaptersToday('Chapters Read Today', "Tells you how many chapters you've finished today.", 'book.pages', [
    'How many chapters did I read today in Yorin',
    'My Yorin reading today',
  ]),
  openToday("Open Today's Reading", "Shows the chapters you've finished today.", 'calendar', [
    'Open today in Yorin',
    "Show today's reading in Yorin",
  ]),
  openRecap('Open Latest Recap', 'Opens your weekly and monthly reading recaps.', 'sparkles', [
    'Open my latest recap in Yorin',
    'Show my Yorin recap',
  ]),
  whatsNew('What\'s New in My Library', 'Tells you which new chapters from the last library update are unread.',
      'bell.badge', ["What's new in my Yorin library", "What's new in Yorin"]),
  updateLibrary('Update Library', 'Checks your library for new chapters.', 'arrow.clockwise', [
    'Update my Yorin library',
    'Check Yorin for new chapters',
  ]);

  const AppIntentKind(this.title, this.description, this.symbol, this.phrases);
  final String title;
  final String description;
  final String symbol;
  final List<String> phrases;

  /// Whether running it brings the app to the front (`openAppWhenRun`).
  bool get opensApp => this != chaptersToday;
}

/// The answers the intents need from the data layer; Phase 2 repositories override these.
class AppIntentDependencies {
  const AppIntentDependencies({
    required this.continueTarget,
    this.chaptersTodaySpoken,
    this.whatsNewSpoken,
    this.startLibraryUpdate,
    this.libraryUpdateRunning,
  });

  final Future<ContinueReadingTarget?> Function() continueTarget;

  /// `HabitSummary.spokenAnswer(today:goal:streak:)`.
  final Future<String> Function()? chaptersTodaySpoken;

  /// `UpdateNotificationText.whatsNew(unread)`.
  final Future<String> Function()? whatsNewSpoken;

  /// Starts the library update; null while the updater does not exist (the intent then says it is not ready).
  final Future<void> Function()? startLibraryUpdate;
  final bool Function()? libraryUpdateRunning;
}

/// Runs an intent in the app's own process and returns what the assistant says.
class AppIntentHandler {
  AppIntentHandler({required this.dependencies, required this.openLink});

  /// The reply while the library can't answer yet, in the device's language.
  static String get notReady => currentL10n().coreIntentNotReady;

  final AppIntentDependencies dependencies;
  final void Function(AppLink link) openLink;

  Future<String> perform(AppIntentKind kind) async {
    switch (kind) {
      case AppIntentKind.continueReading:
        final target = await dependencies.continueTarget();
        if (target == null) return currentL10n().coreIntentNothingToContinue;
        openLink(AppLink.reader(mangaId: target.mangaId, chapterId: target.chapterId));
        return currentL10n().coreIntentOpening(target.title);
      case AppIntentKind.chaptersToday:
        return await dependencies.chaptersTodaySpoken?.call() ?? notReady;
      case AppIntentKind.openToday:
        openLink(AppLink.today);
        return '';
      case AppIntentKind.openRecap:
        openLink(AppLink.recaps);
        return '';
      case AppIntentKind.whatsNew:
        final spoken = await dependencies.whatsNewSpoken?.call();
        if (spoken == null) return notReady;
        openLink(AppLink.updates);
        return spoken;
      case AppIntentKind.updateLibrary:
        final start = dependencies.startLibraryUpdate;
        if (start == null) return notReady;
        if (dependencies.libraryUpdateRunning?.call() ?? false) return currentL10n().coreIntentAlreadyUpdating;
        await start();
        openLink(AppLink.updates);
        return currentL10n().coreIntentCheckingLibrary;
    }
  }
}

final appIntentDependenciesProvider = Provider<AppIntentDependencies>((ref) {
  final update = ref.watch(libraryHooksProvider).updateLibrary;
  return AppIntentDependencies(
    continueTarget: () => ref.read(continueReadingTargetProvider)(),
    // `ChaptersTodayIntent`: today's finished chapters, with the goal and its streak.
    chaptersTodaySpoken: () async {
      final times = await ref.read(finishTimesProvider.future);
      final summary = HabitSummary(
        finishTimes: times,
        now: DateTime.now(),
        goal: ref.read(habitSettingsProvider).activeGoal,
      );
      return HabitSummary.spokenAnswer(today: summary.today, goal: summary.goal, streak: summary.goalStreak);
    },
    // `UpdateNotifier.lastUpdateUnread`: the last update's chapters that are still unread.
    whatsNewSpoken: () async {
      final chapters = ref.read(chapterRepositoryProvider);
      final unread = <UpdatedSeries>[];
      for (final series in ref.read(lastUpdateStoreProvider).lastUpdate()) {
        final ids = {for (final c in chapters.chaptersOf(series.mangaId)) if (!c.read && c.id != null) c.id!};
        final kept = series.withChapters([for (final c in series.chapters) if (ids.contains(c.id)) c]);
        if (kept.chapters.isNotEmpty) unread.add(kept);
      }
      return UpdateNotificationText.whatsNew(unread);
    },
    startLibraryUpdate: update,
    libraryUpdateRunning: () => ref.read(libraryUpdaterProvider).isRunning,
  );
});

final appIntentHandlerProvider = Provider<AppIntentHandler>(
  (ref) => AppIntentHandler(
    dependencies: ref.watch(appIntentDependenciesProvider),
    openLink: ref.read(deepLinkCenterProvider.notifier).open,
  ),
);
