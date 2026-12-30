/// J2K's library update rules (`LibraryUpdateJob`), ported from iOS `LibraryUpdateRules.swift` and
/// `LibraryUpdater.swift` (`LibraryUpdateLogic`) and `LibraryUpdatePreview.swift`: which manga are checked, and why
/// the rest are skipped. Pure Dart.
library;

import '../../../data/db/records.dart';
import '../../../data/db/repositories/manga_repository.dart';
import '../../../l10n/l10n.dart';
import '../../../domain/manga.dart' show MangaStatus;
import '../../library/library_logic.dart' show TrackStatusBadge;
import '../../library/upcoming/release_rhythm.dart';

/// J2K's library update restrictions (`PreferenceValues.kt`), plus this app's tracker rule. [raw] is what
/// `library_update_manga_restriction` stores.
enum UpdateRestriction {
  completed('manga_ongoing'),
  hasUnread('manga_fully_read'),
  notStarted('manga_started'),

  /// Android's "Predict next release time" (`MANGA_OUTSIDE_RELEASE_PERIOD`): skip series not expected to have a
  /// new chapter yet.
  outsideReleasePeriod('manga_outside_release_period'),

  /// Not J2K's: series marked completed or dropped on a tracker.
  trackerFinished('manga_tracker_finished');

  const UpdateRestriction(this.raw);
  final String raw;

  /// The title shown in pickers and menus.
  String label(L10n l10n) => switch (this) {
        completed => l10n.recentsRestrictionCompleted,
        hasUnread => l10n.recentsRestrictionHasUnread,
        notStarted => l10n.recentsRestrictionNotStarted,
        outsideReleasePeriod => l10n.recentsRestrictionOutsideReleasePeriod,
        trackerFinished => l10n.recentsRestrictionTrackerFinished,
      };

  /// [label] in the device's language, for code without a [BuildContext]; widgets use `label(context.l10n)`.
  String get title => label(currentL10n());
}

/// Why a library update leaves a series alone. Cases are in precedence order: a series skipped for several reasons
/// is listed under the first.
enum LibraryUpdateSkipReason {
  /// Updating one category, and the series is not in it.
  outsideCategory,
  excludedCategory,
  notIncluded,
  completed,
  trackerFinished,
  hasUnread,
  notStarted,
  outsideReleasePeriod,
  onlyFetchOnce;

  /// The group's header.
  String label(L10n l10n) => switch (this) {
        outsideCategory => l10n.recentsSkipOutsideCategory,
        excludedCategory => l10n.recentsSkipExcludedCategory,
        notIncluded => l10n.recentsSkipNotIncluded,
        completed => l10n.recentsSkipCompleted,
        trackerFinished => l10n.recentsSkipTrackerFinished,
        hasUnread => l10n.recentsSkipHasUnread,
        notStarted => l10n.recentsSkipNotStarted,
        outsideReleasePeriod => l10n.recentsSkipOutsideReleasePeriod,
        onlyFetchOnce => l10n.recentsSkipOnlyFetchOnce,
      };

  /// Why the group is skipped, under its rows.
  String explanationIn(L10n l10n) => switch (this) {
        outsideCategory => l10n.recentsSkipOutsideCategoryDetail,
        excludedCategory => l10n.recentsSkipExcludedCategoryDetail,
        notIncluded => l10n.recentsSkipNotIncludedDetail,
        completed => l10n.recentsSkipCompletedDetail,
        trackerFinished => l10n.recentsSkipTrackerFinishedDetail,
        hasUnread => l10n.recentsSkipHasUnreadDetail,
        notStarted => l10n.recentsSkipNotStartedDetail,
        outsideReleasePeriod => l10n.recentsSkipOutsideReleasePeriodDetail,
        onlyFetchOnce => l10n.recentsSkipOnlyFetchOnceDetail,
      };

  /// [label] in the device's language, for code without a [BuildContext].
  String get title => label(currentL10n());

  /// [explanationIn] in the device's language, for code without a [BuildContext].
  String get explanation => explanationIn(currentL10n());

  /// The setting that causes this skip, as a page to open (iOS `settingsRoute`): its link title and whether it is
  /// the categories page (otherwise the Library settings).
  ({String title, bool categories})? get settingsLink => settingsLinkIn(currentL10n());

  /// [settingsLink] with its title in [l10n]'s language.
  ({String title, bool categories})? settingsLinkIn(L10n l10n) => switch (this) {
        LibraryUpdateSkipReason.excludedCategory ||
        LibraryUpdateSkipReason.notIncluded =>
          (title: l10n.recentsCategoriesToUpdate, categories: true),
        LibraryUpdateSkipReason.completed ||
        LibraryUpdateSkipReason.trackerFinished ||
        LibraryUpdateSkipReason.hasUnread ||
        LibraryUpdateSkipReason.outsideReleasePeriod ||
        LibraryUpdateSkipReason.notStarted =>
          (title: l10n.recentsLibraryUpdateSettings, categories: false),
        LibraryUpdateSkipReason.outsideCategory || LibraryUpdateSkipReason.onlyFetchOnce => null,
      };

  /// The restriction that causes this skip, if it is one of the switchable restrictions.
  UpdateRestriction? get restriction => switch (this) {
        LibraryUpdateSkipReason.completed => UpdateRestriction.completed,
        LibraryUpdateSkipReason.trackerFinished => UpdateRestriction.trackerFinished,
        LibraryUpdateSkipReason.hasUnread => UpdateRestriction.hasUnread,
        LibraryUpdateSkipReason.notStarted => UpdateRestriction.notStarted,
        LibraryUpdateSkipReason.outsideReleasePeriod => UpdateRestriction.outsideReleasePeriod,
        _ => null,
      };
}

/// What a library update does with one series: check it, or skip it for [skipReason].
class LibraryUpdateDecision {
  const LibraryUpdateDecision.willUpdate() : skipReason = null;
  const LibraryUpdateDecision.skipped(LibraryUpdateSkipReason this.skipReason);

  final LibraryUpdateSkipReason? skipReason;

  bool get willUpdateSeries => skipReason == null;
}

/// Everything that decides which series a library update checks, with categories as this device's row IDs (0 is the
/// default category).
class LibraryUpdateRules {
  const LibraryUpdateRules({
    this.restrictions = const {},
    this.includedCategories = const {},
    this.excludedCategories = const {},
    this.categoryId,
    this.nextRelease = const {},
    this.now,
  });

  final Set<String> restrictions;

  /// With any included, only series in them are checked.
  final Set<int> includedCategories;

  /// Series in any of these are never checked, even when also in an included one.
  final Set<int> excludedCategories;

  /// Updating one category (pull to refresh in it): only its series, ignoring include and exclude, as J2K does.
  final int? categoryId;

  /// When each series is next expected to have a chapter (manga id to the day), for the release-period rule. A series
  /// missing here has no expectation yet and is always checked (native: `nextUpdate` not set).
  final Map<int, DateTime> nextRelease;

  /// The time the rules are applied at; the clock when null.
  final DateTime? now;

  bool restricts(UpdateRestriction restriction) => restrictions.contains(restriction.raw);
}

/// A series' tracker status summary, for the tracker rule (iOS `TrackStatusBadge`).
enum TrackStatus { reading, completed, dropped, other }

/// J2K's `UpdateStrategy.ONLY_FETCH_ONCE`.
const updateStrategyOnlyFetchOnce = 1;

abstract final class LibraryUpdateLogic {
  /// Whether a library update checks [item], and if not, the first reason why. [trackStatus] is the series'
  /// tracker status summary.
  static LibraryUpdateDecision decision(LibraryManga item, LibraryUpdateRules rules, {TrackStatus? trackStatus}) {
    final categories = item.categoryIds.isEmpty ? [CategoryRecord.defaultId] : item.categoryIds;
    final categoryId = rules.categoryId;
    if (categoryId != null) {
      if (!categories.contains(categoryId)) return const LibraryUpdateDecision.skipped(LibraryUpdateSkipReason.outsideCategory);
    } else {
      if (categories.any(rules.excludedCategories.contains)) {
        return const LibraryUpdateDecision.skipped(LibraryUpdateSkipReason.excludedCategory);
      }
      if (rules.includedCategories.isNotEmpty && !categories.any(rules.includedCategories.contains)) {
        return const LibraryUpdateDecision.skipped(LibraryUpdateSkipReason.notIncluded);
      }
    }
    if (rules.restricts(UpdateRestriction.completed) && item.manga.status == 2) {
      return const LibraryUpdateDecision.skipped(LibraryUpdateSkipReason.completed);
    }
    if (rules.restricts(UpdateRestriction.trackerFinished) &&
        (trackStatus == TrackStatus.completed || trackStatus == TrackStatus.dropped)) {
      return const LibraryUpdateDecision.skipped(LibraryUpdateSkipReason.trackerFinished);
    }
    if (rules.restricts(UpdateRestriction.hasUnread) && item.unread > 0) {
      return const LibraryUpdateDecision.skipped(LibraryUpdateSkipReason.hasUnread);
    }
    if (rules.restricts(UpdateRestriction.notStarted) && item.totalChapters > 0 && item.read == 0) {
      return const LibraryUpdateDecision.skipped(LibraryUpdateSkipReason.notStarted);
    }
    if (rules.restricts(UpdateRestriction.outsideReleasePeriod) && _outsideReleasePeriod(item.id, rules)) {
      return const LibraryUpdateDecision.skipped(LibraryUpdateSkipReason.outsideReleasePeriod);
    }
    if (item.manga.updateStrategy == updateStrategyOnlyFetchOnce && item.manga.initialized) {
      return const LibraryUpdateDecision.skipped(LibraryUpdateSkipReason.onlyFetchOnce);
    }
    return const LibraryUpdateDecision.willUpdate();
  }

  /// Native's window: a series is checked when its next expected release is no later than tomorrow
  /// (`FetchInterval.getWindow`, one day of grace after the start of today).
  static bool _outsideReleasePeriod(int mangaId, LibraryUpdateRules rules) {
    final next = rules.nextRelease[mangaId];
    if (next == null) return false;
    final now = rules.now ?? DateTime.now();
    final upperBound = DateTime(now.year, now.month, now.day + 1);
    return next.isAfter(upperBound);
  }

  /// The day a series is next expected to have a chapter, from the days its chapters came out ([dates], Unix
  /// milliseconds), or null when that cannot be told. A weekly series is due on its weekday after the last release, a
  /// steady one one interval after it, an irregular one after its average gap; one on a break or with too few
  /// releases is always checked (null), so nothing is missed. A release that is overdue counts as due now.
  static DateTime? nextExpectedRelease(List<int> dates, {required DateTime now}) {
    final rhythm = ReleaseRhythmLogic.inferDates(dates, now: now.millisecondsSinceEpoch);
    if (dates.isEmpty) return null;
    final last = ReleaseRhythmLogic.startOfDay(ReleaseRhythmLogic.date(dates.reduce((a, b) => a > b ? a : b)));
    switch (rhythm) {
      case WeeklyRhythm(:final weekday):
        var day = ReleaseRhythmLogic.addDays(last, 1);
        while (ReleaseRhythmLogic.weekdayOf(day) != weekday) {
          day = ReleaseRhythmLogic.addDays(day, 1);
        }
        return day;
      case EveryNDaysRhythm(:final days):
        return ReleaseRhythmLogic.addDays(last, days < 1 ? 1 : days);
      case IrregularRhythm(:final averageDays):
        return ReleaseRhythmLogic.addDays(last, averageDays.round() < 1 ? 1 : averageDays.round());
      case HiatusRhythm() || UnknownRhythm():
        return null;
    }
  }

  /// Library entries to update under [rules]; [trackStatuses] are the library's tracker summaries by manga id.
  static List<LibraryManga> candidates(
    List<LibraryManga> items,
    LibraryUpdateRules rules, {
    Map<int, TrackStatus> trackStatuses = const {},
  }) =>
      [
        for (final item in items)
          if (decision(item, rules, trackStatus: trackStatuses[item.id]).willUpdateSeries) item,
      ];

  /// Never-checked manga first, then the ones checked longest ago; ties keep library order.
  static List<LibraryManga> oldestCheckedFirst(List<LibraryManga> items, Map<int, double> checked) {
    final indexed = items.indexed.toList()
      ..sort((a, b) {
        final left = checked[a.$2.id] ?? 0;
        final right = checked[b.$2.id] ?? 0;
        return left == right ? a.$1.compareTo(b.$1) : left.compareTo(right);
      });
    return [for (final e in indexed) e.$2];
  }

  /// The notification text J2K posts: how many new chapters, and for which series.
  static ({String title, String body})? summary(List<({String title, int newChapters})> results, {L10n? l10n}) {
    final s = l10n ?? currentL10n();
    final updated = [for (final r in results) if (r.newChapters > 0) r];
    if (updated.isEmpty) return null;
    final total = updated.fold(0, (sum, r) => sum + r.newChapters);
    final title = s.recentsNewChapterCount(total);
    final list = updated.take(5).map((r) => '${r.title} (${r.newChapters})').join(', ');
    final body = updated.length > 5 ? s.recentsListAndMore(list, updated.length - 5) : list;
    return (title: title, body: body);
  }
}

/// What a full library update would do: the series it checks, and the rest grouped by why they are skipped (iOS
/// `LibraryUpdatePreview`).
class LibraryUpdatePreview {
  const LibraryUpdatePreview({this.willUpdate = const [], this.skipped = const []});

  final List<PreviewEntry> willUpdate;

  /// In precedence order, empty groups left out.
  final List<PreviewGroup> skipped;

  int get skippedCount => skipped.fold(0, (sum, g) => sum + g.entries.length);

  /// "42 will be checked · 118 skipped".
  String get summary => summaryIn(currentL10n());

  /// [summary] in [l10n]'s language.
  String summaryIn(L10n l10n) => l10n.recentsPreviewSummary(willUpdate.length, skippedCount);

  static LibraryUpdatePreview build(
    List<LibraryManga> items,
    LibraryUpdateRules rules, {
    Map<int, TrackStatus> trackStatuses = const {},
    Map<int, String> sourceNames = const {},
    Map<int, TrackStatusBadge> trackBadges = const {},
  }) {
    final willUpdate = <PreviewEntry>[];
    final skipped = <LibraryUpdateSkipReason, List<PreviewEntry>>{};
    for (final item in items) {
      final status = trackStatuses[item.id];
      final decision = LibraryUpdateLogic.decision(item, rules, trackStatus: status);
      final entry = PreviewEntry(
        item: item,
        sourceName: sourceNames[item.manga.source] ?? '',
        trackStatus: status,
        trackBadge: trackBadges[item.id],
        decision: decision,
      );
      if (decision.skipReason case final reason?) {
        (skipped[reason] ??= []).add(entry);
      } else {
        willUpdate.add(entry);
      }
    }
    List<PreviewEntry> sorted(List<PreviewEntry> e) =>
        [...e]..sort((a, b) => a.item.manga.title.toLowerCase().compareTo(b.item.manga.title.toLowerCase()));
    return LibraryUpdatePreview(
      willUpdate: sorted(willUpdate),
      skipped: [
        for (final reason in LibraryUpdateSkipReason.values)
          if (skipped[reason] case final entries?) PreviewGroup(reason: reason, entries: sorted(entries)),
      ],
    );
  }

  /// Only entries whose title or source contains [query], and the groups that still have some.
  LibraryUpdatePreview matching(String query) {
    final q = query.trim();
    if (q.isEmpty) return this;
    return LibraryUpdatePreview(
      willUpdate: [for (final e in willUpdate) if (e.matches(q)) e],
      skipped: [
        for (final g in skipped)
          if ([for (final e in g.entries) if (e.matches(q)) e] case final kept when kept.isNotEmpty)
            PreviewGroup(reason: g.reason, entries: kept),
      ],
    );
  }
}

class PreviewEntry {
  const PreviewEntry({
    required this.item,
    required this.sourceName,
    required this.trackStatus,
    required this.decision,
    this.trackBadge,
  });

  final LibraryManga item;
  final String sourceName;
  final TrackStatus? trackStatus;
  final LibraryUpdateDecision decision;

  /// The series' tracker status as the row's chip shows it (iOS `Entry.trackStatus`, a `TrackStatusBadge`).
  final TrackStatusBadge? trackBadge;

  /// The source's publishing status, unless unknown (iOS `Entry.sourceStatus`).
  MangaStatus? get sourceStatus {
    final status = MangaStatus.fromCode(item.manga.status);
    return status == MangaStatus.unknown ? null : status;
  }

  int get id => item.id;

  /// Set to only fetch once ("never update this").
  bool get neverUpdates => item.manga.updateStrategy == updateStrategyOnlyFetchOnce;

  bool matches(String query) {
    final q = query.toLowerCase();
    return item.manga.title.toLowerCase().contains(q) || sourceName.toLowerCase().contains(q);
  }
}

class PreviewGroup {
  const PreviewGroup({required this.reason, required this.entries});
  final LibraryUpdateSkipReason reason;
  final List<PreviewEntry> entries;
}
