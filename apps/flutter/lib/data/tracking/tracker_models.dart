/// What the trackers share: a search result, the errors, the rules that decide when progress goes up and how a
/// tracker's copy of an entry merges with the local one. Ported from iOS `TrackingManager`, `TrackingOptions`,
/// `TrackerReadPrompt` (`TrackMerge`, `TrackerReadDecision`) and `TrackerError`.
library;

import 'package:flutter/foundation.dart';

import '../db/records.dart';
import 'tracker_id.dart';
import '../../l10n/l10n.dart';

/// A search result from any tracker, J2K's `TrackSearch`.
@immutable
class TrackerMedia {
  const TrackerMedia({
    required this.tracker,
    required this.id,
    required this.title,
    this.cover,
    this.format,
    this.status,
    this.chapters,
    this.summary,
    required this.url,
    this.year,
    this.altTitles = const [],
    this.malId,
  });

  final TrackerId tracker;
  final int id;
  final String title;
  final String? cover;
  final String? format;
  final String? status;
  final int? chapters;
  final String? summary;
  final String url;
  final int? year;

  /// Other names the tracker knows it by, for matching.
  final List<String> altTitles;

  /// The MyAnimeList id an AniList result maps to.
  final int? malId;

  /// The subtitle line of a result row: "Manga · Finished · 120 chapters".
  String get detailLine =>
      [format, status, if (chapters != null) currentL10n().coreChapterCount(chapters!)]
          .whereType<String>()
          .where((s) => s.isNotEmpty)
          .join(' · ');
}

enum TrackerErrorKind { notLoggedIn, api, loginExpired, rateLimited }

/// A tracker call that failed; [message] is what the user reads.
class TrackerException implements Exception {
  const TrackerException(this.kind, this.message, {this.tracker, this.retryAfter});

  const TrackerException.api(String message, {TrackerId? tracker}) : this(TrackerErrorKind.api, message, tracker: tracker);

  factory TrackerException.notLoggedIn([TrackerId? tracker]) =>
      TrackerException(TrackerErrorKind.notLoggedIn, currentL10n().coreTrackerNotLoggedIn, tracker: tracker);

  factory TrackerException.loginExpired(TrackerId tracker) => TrackerException(
        TrackerErrorKind.loginExpired,
        currentL10n().coreTrackerLoginExpired(tracker.title),
        tracker: tracker,
      );

  factory TrackerException.rateLimited(TrackerId tracker, {double? retryAfter}) => TrackerException(
        TrackerErrorKind.rateLimited,
        currentL10n().coreTrackerRateLimited(tracker.title),
        tracker: tracker,
        retryAfter: retryAfter,
      );

  final TrackerErrorKind kind;
  final String message;
  final TrackerId? tracker;
  final double? retryAfter;

  @override
  String toString() => message;
}

/// Thrown inside a client when the tracker answers 401, so the caller can refresh the token or ask for a new login.
class TrackerUnauthorized implements Exception {
  const TrackerUnauthorized();
}

/// The outcome of sending reading progress to one tracker.
@immutable
class TrackSyncResult {
  const TrackSyncResult({required this.tracker, required this.chapter, this.error});
  final TrackerId tracker;
  final double chapter;

  /// Why it failed, or null when the tracker accepted it.
  final String? error;

  /// One line for the reader's toast, "Synced to AniList · ch 144", or null with nothing to say.
  static String? message(List<TrackSyncResult> results) {
    if (results.isEmpty) return null;
    final failed = [for (final r in results) if (r.error != null) r.tracker.title];
    final l10n = currentL10n();
    if (failed.isNotEmpty) return l10n.coreTrackSyncFailed(failed.join(', '));
    return l10n.coreTrackSynced(results.map((r) => r.tracker.title).join(', '), chapterLabel(results.first.chapter));
  }
}

String chapterLabel(double chapter) => chapter == chapter.roundToDouble() ? '${chapter.toInt()}' : '$chapter';

/// What happens when a tracker is further along than the chapters read here.
enum TrackerReadSyncMode {
  /// The manga page and tracking sheet offer it; library updates leave it for them.
  ask('ask'),

  /// Marked read right away, during library updates too.
  always('always'),

  /// Left alone.
  never('never');

  const TrackerReadSyncMode(this.raw);
  final String raw;

  /// The choice's name, in the device's language.
  String get title => switch (this) {
        ask => currentL10n().coreReadSyncAsk,
        always => currentL10n().coreReadSyncAlways,
        never => currentL10n().coreReadSyncNever,
      };

  static TrackerReadSyncMode? fromRaw(String? raw) {
    for (final mode in values) {
      if (mode.raw == raw) return mode;
    }
    return null;
  }
}

/// The pure rules of progress sync.
abstract final class TrackRules {
  /// The entry after reading [chapter], or null if nothing changes. J2K's `updateTrackChapterRead`: progress only goes
  /// up, planning or paused becomes reading, a start date is set, and the last chapter completes it.
  static TrackRecord? progressed(TrackRecord track, double chapter, {Millis? now}) {
    if (chapter <= track.lastChapterRead) return null;
    final tracker = TrackerId.fromId(track.syncId) ?? TrackerId.aniList;
    final at = now ?? nowMillis();
    var status = track.status;
    var start = track.startDate;
    var finish = track.finishDate;
    final read = chapter.floorToDouble();
    if (status == tracker.planningStatus || status == tracker.pausedStatus) status = tracker.readingStatus;
    if (start == 0) start = at;
    if (track.totalChapters > 0 && read.toInt() >= track.totalChapters) {
      status = tracker.completedStatus;
      if (finish == 0) finish = at;
    }
    return track.copyWith(lastChapterRead: read, status: status, startDate: start, finishDate: finish);
  }

  /// The highest chapter number among chapters just marked read, per manga: what J2K's
  /// `updateTrackChapterMarkedAsRead` sends. Chapters without a number are skipped.
  static Map<int, double> highestMarkedRead(Iterable<ChapterRecord> chapters) {
    final highest = <int, double>{};
    for (final c in chapters) {
      if (c.chapterNumber <= 0) continue;
      final current = highest[c.mangaId] ?? 0;
      if (c.chapterNumber > current) highest[c.mangaId] = c.chapterNumber;
    }
    return highest;
  }

  /// When trackers are further along than the local chapters: the furthest tracker progress and the unread chapters
  /// up to it. Null when there is nothing to mark.
  static ({double progress, List<int> chapterIds})? readBehind(
    List<ChapterRecord> chapters,
    List<TrackRecord> tracks,
  ) {
    var progress = 0.0;
    for (final t in tracks) {
      if (t.lastChapterRead > progress) progress = t.lastChapterRead;
    }
    if (progress <= 0) return null;
    final ids = [
      for (final c in chapters)
        if (!c.read && c.chapterNumber > 0 && c.chapterNumber <= progress && c.id != null) c.id!,
    ];
    return ids.isEmpty ? null : (progress: progress, chapterIds: ids);
  }
}

/// How a tracker's copy of an entry and the local copy combine on refresh: the tracker wins for status, score, dates
/// and the chapter count; progress is the further of the two, and local progress the tracker has not seen yet is sent.
class TrackMergeResult {
  const TrackMergeResult(this.merged, this.push);

  /// What to store locally.
  final TrackRecord merged;

  /// What to send because local progress is further along, or null when the tracker is up to date.
  final TrackRecord? push;

  bool changes(TrackRecord local) => !trackEquals(merged, local);
}

bool trackEquals(TrackRecord a, TrackRecord b) =>
    a.id == b.id &&
    a.mangaId == b.mangaId &&
    a.syncId == b.syncId &&
    a.mediaId == b.mediaId &&
    a.libraryId == b.libraryId &&
    a.title == b.title &&
    a.lastChapterRead == b.lastChapterRead &&
    a.totalChapters == b.totalChapters &&
    a.status == b.status &&
    a.score == b.score &&
    a.trackingUrl == b.trackingUrl &&
    a.startDate == b.startDate &&
    a.finishDate == b.finishDate &&
    a.isPrivate == b.isPrivate;

abstract final class TrackMerge {
  static TrackMergeResult merge({required TrackRecord local, required TrackRecord remote}) {
    var merged = remote.copyWith(id: local.id, mangaId: local.mangaId);
    if (merged.title.isEmpty) merged = merged.copyWith(title: local.title);
    if (merged.trackingUrl.isEmpty) merged = merged.copyWith(trackingUrl: local.trackingUrl);
    if (merged.libraryId == null) merged = merged.copyWith(libraryId: local.libraryId);
    if (merged.totalChapters <= 0) merged = merged.copyWith(totalChapters: local.totalChapters);
    if (merged.startDate == 0) merged = merged.copyWith(startDate: local.startDate);
    if (merged.finishDate == 0) merged = merged.copyWith(finishDate: local.finishDate);
    if (local.lastChapterRead > remote.lastChapterRead) {
      final push = TrackRules.progressed(merged, local.lastChapterRead);
      if (push != null) return TrackMergeResult(push, push);
    }
    return TrackMergeResult(merged, null);
  }
}

/// Whether to mark local chapters read because a tracker is further along.
sealed class TrackerReadDecision {
  const TrackerReadDecision();

  /// [interactive] is false during library updates, where Ask means "leave it for the manga page". [dismissedProgress]
  /// is the progress the user last said no to; they are asked again only once a tracker moves past it.
  static TrackerReadDecision decide({
    required TrackerReadSyncMode mode,
    required List<ChapterRecord> chapters,
    required List<TrackRecord> tracks,
    double? dismissedProgress,
    required bool interactive,
  }) {
    if (mode == TrackerReadSyncMode.never) return const ReadNothing();
    final behind = TrackRules.readBehind(chapters, tracks);
    if (behind == null) return const ReadNothing();
    switch (mode) {
      case TrackerReadSyncMode.always:
        return ReadMark(behind.progress, behind.chapterIds);
      case TrackerReadSyncMode.ask:
        if (!interactive || behind.progress <= (dismissedProgress ?? 0)) return const ReadNothing();
        return ReadAsk(behind.progress, behind.chapterIds.length);
      case TrackerReadSyncMode.never:
        return const ReadNothing();
    }
  }

  /// The tracker with the furthest progress, to name in the prompt.
  static TrackerId? leader(List<TrackRecord> tracks) {
    if (tracks.isEmpty) return null;
    var best = tracks.first;
    for (final t in tracks) {
      if (t.lastChapterRead > best.lastChapterRead) best = t;
    }
    return TrackerId.fromId(best.syncId);
  }
}

class ReadNothing extends TrackerReadDecision {
  const ReadNothing();
}

class ReadMark extends TrackerReadDecision {
  const ReadMark(this.progress, this.chapterIds);
  final double progress;
  final List<int> chapterIds;
}

class ReadAsk extends TrackerReadDecision {
  const ReadAsk(this.progress, this.count);
  final double progress;
  final int count;
}

String chapterCountLabel(int count) => currentL10n().coreChapterCount(count);

/// Strips the few HTML entities trackers put in titles and descriptions.
String htmlDecoded(String text) {
  var out = text;
  const entities = {
    '&quot;': '"',
    '&#039;': "'",
    '&#39;': "'",
    '&apos;': "'",
    '&lt;': '<',
    '&gt;': '>',
    '&nbsp;': ' ',
    '&amp;': '&',
  };
  entities.forEach((entity, character) => out = out.replaceAll(entity, character));
  return out;
}

/// Milliseconds for an ISO `yyyy-MM-dd` date; 0 for an unset or unreadable one.
Millis millisFromIsoDay(String? text) {
  if (text == null || text.length < 10) return 0;
  final date = DateTime.tryParse('${text.substring(0, 10)}T00:00:00');
  return date?.millisecondsSinceEpoch ?? 0;
}

/// `yyyy-MM-dd` for a stored date, or '' when unset.
String isoDayFromMillis(Millis millis) {
  if (millis <= 0) return '';
  final d = DateTime.fromMillisecondsSinceEpoch(millis);
  return '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
}

int? toInt(Object? value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value.trim());
  return null;
}

double? toDouble(Object? value) {
  if (value is num) return value.toDouble();
  if (value is String) return double.tryParse(value.trim());
  return null;
}
