/// Extension points the Library reads from features that are built elsewhere (the library updater, downloads,
/// tracking, the Anime / Movies / Books libraries). Each has a working default, so the Library runs on its own;
/// the owning feature overrides the provider when it lands.
library;

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/db/repositories/manga_repository.dart';
import 'library_modes.dart';

/// Progress of a running library update, for the banner.
class LibraryUpdateProgress {
  const LibraryUpdateProgress({required this.done, required this.total, this.current = ''});
  final int done;
  final int total;

  /// The series being checked.
  final String current;
}

/// What the Library asks of the library updater and the rest of the app. The defaults do nothing.
class LibraryHooks {
  const LibraryHooks({
    this.updateLibrary,
    this.updateCategory,
    this.updateManga,
    this.cancelUpdate,
    this.openDownloads,
    this.openUpcoming,
    this.openTrackLibrary,
  });

  /// Pull to refresh and the update button: starts a library update and returns at once.
  final Future<void> Function()? updateLibrary;
  final void Function(int categoryId)? updateCategory;
  final Future<void> Function(LibraryManga item)? updateManga;
  final VoidCallback? cancelUpdate;

  /// Shown as a button in the bar while non-null (downloads in the queue).
  final VoidCallback? openDownloads;

  /// The update menu's "Upcoming" and "Track your library" (iOS `Route.upcoming`, `Route.trackLibrary`); each row
  /// shows once its page is supplied.
  final void Function(BuildContext context)? openUpcoming;
  final void Function(BuildContext context)? openTrackLibrary;
}

final libraryHooksProvider = Provider<LibraryHooks>((ref) => const LibraryHooks());

/// The running update, or null.
final libraryUpdateProgressProvider = Provider<LibraryUpdateProgress?>((ref) => null);

/// Whether a manga tracker is logged in; J2K only offers the tracked filter then.
final libraryHasTrackingProvider = Provider<bool>((ref) => false);

/// The body of a non-manga mode as slivers, under the Library's bar and title. Anime, Movies & TV and Books supply
/// theirs here; a mode without one shows a placeholder.
typedef LibraryModeSlivers = List<Widget> Function(BuildContext context, WidgetRef ref);

final libraryModeSliversProvider = Provider<Map<LibraryMode, LibraryModeSlivers>>((ref) => const {});

/// Pull to refresh of a non-manga mode (iOS `.refreshable`: the media updates, or reloading Books), by mode.
final libraryModeRefreshProvider = Provider<Map<LibraryMode, Future<void> Function(WidgetRef ref)>>((ref) => const {});

/// When a mode's pull to refresh is there (watched while building), by mode; a mode not listed can always refresh.
/// Books: iOS puts `.refreshable` on the loaded library only, not on the skeleton or the empty view.
final libraryModeCanRefreshProvider = Provider<Map<LibraryMode, bool Function(WidgetRef ref)>>((ref) => const {});

/// A non-manga mode's bottom status over its body (iOS `.safeAreaInset(edge: .bottom)`: the Books update's
/// "Updating 3 of 12 · Title" capsule), by mode.
final libraryModeBottomProvider = Provider<Map<LibraryMode, WidgetBuilder>>((ref) => const {});

/// The trailing bar buttons of a non-manga mode (its options button), by mode.
typedef LibraryModeActions = List<Widget> Function(BuildContext context, WidgetRef ref);

final libraryModeActionsProvider = Provider<Map<LibraryMode, LibraryModeActions>>((ref) => const {});

/// Rows other features put above the manga library's categories, as iOS `LibraryView` lays them out: friends'
/// recommendations first, then the reading habits header, then the overview, whose league section and cards row
/// the Friends build supplies. A builder may return null for nothing.
class LibraryTopRows {
  const LibraryTopRows({this.fromFriends, this.habits, this.league, this.cardsRow});

  /// Recommendations friends sent for [mode] (iOS `FromFriendsRow(mode:)`); null when there are none, so the row
  /// takes no room. The media libraries show it too.
  final Widget? Function(BuildContext context, WidgetRef ref, LibraryMode mode)? fromFriends;

  /// The reading habits header (iOS `HabitsHeader()`), shown while the library has series.
  final Widget? Function(BuildContext context, WidgetRef ref)? habits;

  /// The overview's league section (the Friends build's Arena card), while it is switched on.
  final Widget? Function(BuildContext context, WidgetRef ref)? league;

  /// The cards row after the overview's sections; null when the build has none or it is switched off. While
  /// [narrowed] (searching or filtering) it shows less.
  final Widget? Function(BuildContext context, WidgetRef ref, {required bool narrowed})? cardsRow;
}

final libraryTopRowsProvider = Provider<LibraryTopRows>((ref) => const LibraryTopRows());

/// Runs when the manga library appears (iOS `Social.features?.libraryDidAppear(navigate:)`).
final libraryDidAppearProvider = Provider<void Function(BuildContext context)?>((ref) => null);

/// Extra widgets a feature puts in the Library's bar.
typedef LibraryExtraWidgets = List<Widget> Function(BuildContext context, WidgetRef ref);

/// Extra buttons at the start of the manga library's trailing bar capsule (the Friends build's Arena and Cards).
final libraryBarButtonsProvider = Provider<LibraryExtraWidgets?>((ref) => null);
