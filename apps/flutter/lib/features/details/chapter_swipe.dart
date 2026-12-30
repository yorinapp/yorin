/// What swiping a chapter row does (Android's `LibraryPreferences.ChapterSwipeAction`, Settings > Library >
/// Behavior). The defaults are the iPhone app's fixed swipes: right marks read, left bookmarks.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../settings/settings_keys.dart';
import '../settings/settings_providers.dart' show stringSettingProvider;

enum ChapterSwipeAction {
  toggleRead('ToggleRead'),
  toggleBookmark('ToggleBookmark'),
  download('Download'),
  disabled('Disabled');

  const ChapterSwipeAction(this.raw);

  /// The enum name Android stores.
  final String raw;

  static ChapterSwipeAction parse(String raw, ChapterSwipeAction fallback) {
    for (final action in values) {
      if (action.raw == raw) return action;
    }
    return fallback;
  }
}

/// The action of a swipe to the right (Android's `pref_chapter_swipe_start_action`, default mark as read).
final chapterSwipeRightProvider = Provider<ChapterSwipeAction>((ref) {
  return ChapterSwipeAction.parse(
    ref.watch(stringSettingProvider(AppSettingKeys.chapterSwipeRight)),
    ChapterSwipeAction.toggleRead,
  );
});

/// The action of a swipe to the left (Android's `pref_chapter_swipe_end_action`, default bookmark).
final chapterSwipeLeftProvider = Provider<ChapterSwipeAction>((ref) {
  return ChapterSwipeAction.parse(
    ref.watch(stringSettingProvider(AppSettingKeys.chapterSwipeLeft)),
    ChapterSwipeAction.toggleBookmark,
  );
});
