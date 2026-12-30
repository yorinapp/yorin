/// The pure rules of the TV pages (no widgets): which menu sections show, where Search opens, what Continue watching
/// lists, the text under a card, the hero's rotation and the player's remote keys.
library;

import 'package:flutter/services.dart';

import '../../app/tv/tv_section.dart';
import '../../data/db/media_records.dart';
import '../../data/db/repositories/media_repository.dart';
import '../../domain/media/player_policies.dart';
import '../../l10n/l10n.dart';
import '../library/library_modes.dart';
import '../search/search_logic.dart';
import 'tv_models.dart';

abstract final class TvRules {
  /// The menu sections that show: a section whose mode is off (Settings > Modes) leaves the menu.
  static List<TvSection> visibleSections(bool Function(LibraryMode mode) isOn) => [
        for (final section in TvSection.values)
          if (section.mode == null || isOn(section.mode!)) section,
      ];

  /// The search scope of a mode.
  static SearchScope scopeOf(LibraryMode mode) => switch (mode) {
        LibraryMode.manga => SearchScope.manga,
        LibraryMode.anime => SearchScope.anime,
        LibraryMode.moviesTV => SearchScope.moviesTV,
        LibraryMode.novels => SearchScope.novels,
      };

  /// Where Search opens when entered from [from]: that section's scope (Anime, Movies & TV, Manga), else the app's
  /// mode. Never All, which stays a manual pick. A scope whose mode is off falls to the first one on.
  static SearchScope searchScopeOnEnter({
    required TvSection from,
    required LibraryMode appMode,
    required Iterable<SearchScope> modesOn,
  }) {
    final wanted = scopeOf(from.mode ?? appMode);
    final on = modesOn.toSet();
    if (on.contains(wanted)) return wanted;
    for (final scope in SearchScope.values) {
      if (scope != SearchScope.all && on.contains(scope)) return scope;
    }
    return SearchScope.all;
  }

  /// The chosen scope while it is still offered, else [fallback].
  static SearchScope validScope(SearchScope chosen, Iterable<SearchScope> offered, SearchScope fallback) =>
      offered.contains(chosen) ? chosen : fallback;

  /// The scope chips show when there is a choice beyond All and one mode.
  static bool showsScopeChips(List<SearchScope> offered) => offered.length > 2;

  /// What a press on the section already selected does: a page the menu is on re-enters (and starts at its top).
  static bool reselects({required TvSection current, required TvSection pressed}) => current == pressed;

  /// "Continue watching" for [kinds] (all when null): started, not finished, not removed from the row with a hide
  /// that is newer than the last watch. Most recently watched first.
  static List<MediaHistoryItem> continuing(
    Iterable<MediaHistoryItem> history, {
    Set<MediaKind>? kinds,
    ContinueWatchingHides? hides,
    Set<MediaKind> excluded = const {},
  }) {
    final seenMedia = <int>{};
    final out = <MediaHistoryItem>[];
    final sorted = history.toList()..sort((a, b) => b.history.lastSeen.compareTo(a.history.lastSeen));
    for (final item in sorted) {
      final kind = item.media.kind;
      if (kinds != null && !kinds.contains(kind)) continue;
      if (excluded.contains(kind)) continue;
      if (item.episode.seen || item.episode.positionMs <= 0) continue;
      final id = item.media.id;
      if (id == null || !seenMedia.add(id)) continue;
      if (hides != null && hides.isHidden(id, lastWatched: item.history.lastSeen)) continue;
      out.add(item);
    }
    return out;
  }

  /// A row of the library's most recent titles: last watched or added, newest first, at most [limit].
  static List<LibraryMedia> recent(Iterable<LibraryMedia> entries, {int limit = 30}) {
    final sorted = entries.toList()
      ..sort((a, b) {
        final left = a.lastSeen > a.media.dateAdded ? a.lastSeen : a.media.dateAdded;
        final right = b.lastSeen > b.media.dateAdded ? b.lastSeen : b.media.dateAdded;
        return right.compareTo(left);
      });
    return sorted.take(limit).toList();
  }

  /// One row per category of the library (Watching, Plan to watch, ...) in the user's order, most recently watched
  /// first; titles in no category sit in [defaultName]. Empty categories are left out.
  static List<({String key, String name, List<LibraryMedia> entries})> categoryRows(
    Iterable<LibraryMedia> entries,
    List<MediaCategoryRecord> categories, {
    String defaultName = 'Library',
  }) {
    int recency(LibraryMedia e) => e.lastSeen > e.media.dateAdded ? e.lastSeen : e.media.dateAdded;
    List<LibraryMedia> newestFirst(Iterable<LibraryMedia> list) => list.toList()..sort((a, b) => recency(b).compareTo(recency(a)));
    final known = {for (final c in categories) ?c.id};
    final rows = <({String key, String name, List<LibraryMedia> entries})>[];
    final loose = newestFirst([
      for (final e in entries)
        if (e.categoryIds.isEmpty || !e.categoryIds.any(known.contains)) e,
    ]);
    if (loose.isNotEmpty) rows.add((key: 'category:default', name: defaultName, entries: loose));
    for (final category in [...categories]..sort((a, b) => a.order.compareTo(b.order))) {
      final id = category.id;
      if (id == null) continue;
      final inCategory = newestFirst([
        for (final e in entries)
          if (e.categoryIds.contains(id)) e,
      ]);
      if (inCategory.isNotEmpty) rows.add((key: 'category:$id', name: category.name, entries: inCategory));
    }
    return rows;
  }

  /// The library entries of a mode's kinds.
  static List<LibraryMedia> ofKinds(Iterable<LibraryMedia> entries, Set<MediaKind> kinds) => [
        for (final e in entries)
          if (kinds.contains(e.media.kind)) e,
      ];

  /// The parts that are not blank, joined with "  ·  " (null when none).
  static String? meta(Iterable<String?> parts) {
    final kept = [
      for (final p in parts)
        if (p != null && p.trim().isNotEmpty) p.trim(),
    ];
    return kept.isEmpty ? null : kept.join('  ·  ');
  }

  /// One list from two, alternating, so the hero mixes movies and anime.
  static List<T> interleave<T>(List<T> a, List<T> b) {
    final out = <T>[];
    for (var i = 0; i < (a.length > b.length ? a.length : b.length); i++) {
      if (i < a.length) out.add(a[i]);
      if (i < b.length) out.add(b[i]);
    }
    return out;
  }

  /// AniList descriptions come with HTML.
  static String plainText(String html) => html
      .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), ' ')
      .replaceAll(RegExp(r'<[^>]*>'), '')
      .replaceAll('&amp;', '&')
      .replaceAll('&quot;', '"')
      .replaceAll('&#039;', "'")
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();

  /// Rows that show: those loading or with cards, and in order.
  static List<TvRowData> visibleRows(Iterable<TvRowData?> rows) => [
        for (final row in rows)
          if (row != null && row.visible) row,
      ];

  /// The hero's next item (wraps), or null with fewer than two.
  static int? heroNext(int index, int count) => count < 2 ? null : (index + 1) % count;

  /// The hero's previous item; null at the first (Left there leaves to the menu).
  static int? heroPrevious(int index, int count) => index > 0 ? index - 1 : null;

  /// "S2 E5 · 12m left" under a Continue watching still.
  static String remaining(int positionMs, int durationMs, [L10n? l10n]) {
    l10n ??= currentL10n();
    final left = durationMs - positionMs;
    if (durationMs <= 0 || left <= 0) return '';
    final minutes = (left / 60000).ceil();
    if (minutes >= 60) return l10n.tvHoursMinutesLeft(minutes ~/ 60, (minutes % 60).toString().padLeft(2, '0'));
    return l10n.tvMinutesLeft(minutes < 1 ? 1 : minutes);
  }

  /// The accent of a kind: Anime and Movies & TV keep their colour; Manga and the rest the section's.
  static int? accentValue(MediaKind kind) => switch (kind) {
        MediaKind.anime => 0xFFFF375F,
        MediaKind.tv || MediaKind.movie => 0xFFBF5AF2,
        _ => null,
      };
}

/// What the remote's keys do while the player shows: the controls are hidden until a key wakes them.
enum TvPlayerCommand { togglePlay, play, pause, seekBack, seekForward, showControls, hideControls, next, previous, none }

abstract final class TvPlayerKeys {
  /// The seek step of a press, growing while the key is held: 10 s, then 30 s after 8 repeats, 60 s after 24.
  static int stepMs(int repeats) => repeats > 24 ? 60000 : (repeats > 8 ? 30000 : 10000);

  /// Where a held Left/Right scrub lands, clamped to the video.
  static int scrubTarget({required int from, required int direction, required int repeats, required int durationMs}) {
    final target = from + direction * stepMs(repeats);
    return target.clamp(0, durationMs <= 0 ? 0 : durationMs);
  }

  /// The command for a key. With the controls hidden Left and Right seek by one step, Up and Down show them and OK
  /// pauses; with them shown the controls take the arrows (Up past the top row hides them) and only the media keys
  /// act here.
  static TvPlayerCommand command(LogicalKeyboardKey key, {required bool controlsVisible}) {
    if (key == LogicalKeyboardKey.mediaPlayPause) return TvPlayerCommand.togglePlay;
    if (key == LogicalKeyboardKey.mediaPlay) return TvPlayerCommand.play;
    if (key == LogicalKeyboardKey.mediaPause) return TvPlayerCommand.pause;
    if (key == LogicalKeyboardKey.mediaFastForward) return TvPlayerCommand.seekForward;
    if (key == LogicalKeyboardKey.mediaRewind) return TvPlayerCommand.seekBack;
    if (key == LogicalKeyboardKey.mediaTrackNext) return TvPlayerCommand.next;
    if (key == LogicalKeyboardKey.mediaTrackPrevious) return TvPlayerCommand.previous;
    if (controlsVisible) return TvPlayerCommand.none;
    if (key == LogicalKeyboardKey.arrowLeft) return TvPlayerCommand.seekBack;
    if (key == LogicalKeyboardKey.arrowRight) return TvPlayerCommand.seekForward;
    if (key == LogicalKeyboardKey.arrowUp || key == LogicalKeyboardKey.arrowDown) return TvPlayerCommand.showControls;
    if (key == LogicalKeyboardKey.select ||
        key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter ||
        key == LogicalKeyboardKey.gameButtonA) {
      return TvPlayerCommand.togglePlay;
    }
    return TvPlayerCommand.none;
  }
}
