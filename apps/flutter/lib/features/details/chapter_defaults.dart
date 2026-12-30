/// Android's default chapter settings (Mihon `LibraryPreferences.setChapterSettingsDefault` and
/// `SetMangaDefaultChapterFlags`): the filter, sort and display a series starts with. "Set as default" in a series'
/// chapter options saves its current ones; "Reset" gives it the saved ones back; a series first stored starts with
/// them. iOS has no such default, so the saved values stay 0 (the plain defaults) unless Android's preferences were
/// brought over or "Set as default" was used.
library;

import '../../data/db/records.dart';
import '../../data/settings/setting_keys.dart' show IntKey;
import '../../data/settings/setting_value.dart' show SettingKind;
import '../../data/settings/settings_store.dart';

abstract final class ChapterDefaults {
  /// Android's own preference names, each holding the raw flag bits of Mihon's `Manga` (the same masks as
  /// [ChapterFlags]), so the values Android saved are read as they are.
  static const unread = IntKey('default_chapter_filter_by_read', SettingKind.int, 0, synced: false);
  static const downloaded = IntKey('default_chapter_filter_by_downloaded', SettingKind.int, 0, synced: false);
  static const bookmarked = IntKey('default_chapter_filter_by_bookmarked', SettingKind.int, 0, synced: false);
  static const sorting = IntKey('default_chapter_sort_by_source_or_number', SettingKind.int, 0, synced: false);
  static const display = IntKey('default_chapter_display_by_name_or_number', SettingKind.int, 0, synced: false);
  static const ascending = IntKey('default_chapter_sort_by_ascending_or_descending', SettingKind.int, 0, synced: false);

  /// The bits the defaults own: a series keeps its other flags (its own sort and filter marks).
  static const mask = ChapterFlags.readMask |
      ChapterFlags.downloadedMask |
      ChapterFlags.bookmarkedMask |
      ChapterFlags.sortingMask |
      ChapterFlags.displayMask |
      ChapterFlags.sortAscendingBit;

  /// The saved defaults as flag bits.
  static int read(SettingsStore store) =>
      (store.get(unread) & ChapterFlags.readMask) |
      (store.get(downloaded) & ChapterFlags.downloadedMask) |
      (store.get(bookmarked) & ChapterFlags.bookmarkedMask) |
      (store.get(sorting) & ChapterFlags.sortingMask) |
      (store.get(display) & ChapterFlags.displayMask) |
      (store.get(ascending) & ChapterFlags.sortAscendingBit);

  /// Saves [flags]' filter, sort and display as the defaults (Mihon `setChapterSettingsDefault`).
  static Future<void> write(SettingsStore store, ChapterFlags flags) async {
    final bits = flags.rawValue;
    await store.set(unread, bits & ChapterFlags.readMask);
    await store.set(downloaded, bits & ChapterFlags.downloadedMask);
    await store.set(bookmarked, bits & ChapterFlags.bookmarkedMask);
    await store.set(sorting, bits & ChapterFlags.sortingMask);
    await store.set(display, bits & ChapterFlags.displayMask);
    await store.set(ascending, bits & ChapterFlags.sortAscendingBit);
  }

  /// [current] with the defaults' bits replaced by [defaults].
  static int apply(int current, int defaults) => (current & ~mask) | (defaults & mask);
}
