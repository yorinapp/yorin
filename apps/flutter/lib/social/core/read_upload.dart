/// Turning local history into `reads` rows, the read rule and reconciling with the server (iOS `ReadUpload.swift`,
/// `ReadReconcile.swift`). No Flutter imports.
library;

import 'dart:math' as math;

import '../../data/db/repositories/stats_repository.dart' show ReadChapterEntry;
import 'friends_json.dart';
import 'friends_models.dart';

/// What has been uploaded for one player: the newest history time sent (milliseconds).
class ReadUploadState {
  const ReadUploadState({this.cursor = 0, this.backfilled = false, this.arena = false});

  final int cursor;

  /// v1's 400-day backfill was done (kept only to read old files).
  final bool backfilled;

  /// The cursor was moved to the Arena start.
  final bool arena;

  Json toJson() => {'cursor': cursor, 'backfilled': backfilled, 'arena': arena};

  static ReadUploadState fromJson(Object? value) {
    final json = J.object(value) ?? const {};
    return ReadUploadState(
      cursor: J.integer(json['cursor']) ?? 0,
      backfilled: J.boolean(json['backfilled']) ?? false,
      arena: J.boolean(json['arena']) ?? false,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is ReadUploadState && other.cursor == cursor && other.backfilled == backfilled && other.arena == arena;

  @override
  int get hashCode => Object.hash(cursor, backfilled, arena);
}

/// Which chapters count as read for the Arena: finished, with a history entry, read for at least 15 seconds.
abstract final class ReadRule {
  static const minimumMillis = 15000;

  static bool qualifies(ReadChapterEntry entry) => entry.read && entry.lastRead > 0 && entry.timeRead >= minimumMillis;
}

/// A series in an upload, for publishing its cover.
class CoverSeries {
  const CoverSeries({required this.key, required this.sourceId, required this.mangaUrl, this.thumbnailUrl});
  final String key;
  final int sourceId;
  final String mangaUrl;
  final String? thumbnailUrl;
}

abstract final class ReadUploadBuilder {
  static const batchSize = 500;
  static const maxGenres = 12;
  static const maxDuration = 86400;

  static String clientIdOf(ReadChapterEntry e) =>
      FriendsHash.clientId(sourceId: e.sourceId, mangaUrl: e.mangaUrl, chapterUrl: e.chapterUrl);

  /// The row for a chapter read at its history time, or null unless it qualifies.
  static ReadRow? row(ReadChapterEntry entry, {String? fallbackSourceName}) {
    if (!ReadRule.qualifies(entry)) return null;
    return ReadRow(
      clientId: clientIdOf(entry),
      readAt: DateTime.fromMillisecondsSinceEpoch(entry.lastRead, isUtc: true),
      seriesKey: FriendsHash.seriesKey(sourceId: entry.sourceId, mangaUrl: entry.mangaUrl),
      seriesTitle: entry.mangaTitle,
      coverUrl: cover(entry.thumbnailUrl),
      sourceName: entry.sourceName ?? fallbackSourceName,
      chapterName: entry.chapterName,
      chapterNumber: entry.chapterNumber < 0 ? null : entry.chapterNumber,
      genres: genres(entry.genre),
      durationS: duration(entry.timeRead),
    );
  }

  /// Comma-separated genres, trimmed, without empty ones, at most 12 (or [limit]; null: all).
  static List<String> genres(String? raw, {int? limit = maxGenres}) {
    final all = (raw ?? '').split(',').map((g) => g.trim()).where((g) => g.isNotEmpty).toList();
    return limit == null ? all : all.take(limit).toList();
  }

  /// Only web covers; local files and data URLs mean nothing to the other phone.
  static String? cover(String? url) {
    if (url == null) return null;
    final scheme = Uri.tryParse(url)?.scheme.toLowerCase();
    return scheme == 'http' || scheme == 'https' ? url : null;
  }

  static int duration(int millis) => math.min(math.max(millis ~/ 1000, 0), maxDuration);

  static List<List<T>> batches<T>(List<T> items, [int size = batchSize]) {
    final step = math.max(size, 1);
    return [for (var i = 0; i < items.length; i += step) items.sublist(i, math.min(i + step, items.length))];
  }

  /// The distinct series of the rows, for publishing their covers.
  static List<CoverSeries> coverSeries(List<ReadChapterEntry> entries, List<ReadRow> rows) {
    final keys = rows.map((r) => r.seriesKey).toSet();
    final seen = <String>{};
    return [
      for (final e in entries)
        if (FriendsHash.seriesKey(sourceId: e.sourceId, mangaUrl: e.mangaUrl) case final key)
          if (keys.contains(key) && seen.add(key))
            CoverSeries(key: key, sourceId: e.sourceId, mangaUrl: e.mangaUrl, thumbnailUrl: e.thumbnailUrl),
    ];
  }

  static List<ReadRow> withCovers(List<ReadRow> rows, Map<String, String> published) =>
      [for (final r in rows) r.withCover(published[r.seriesKey] ?? r.coverUrl)];

  static int millis(DateTime date) => date.millisecondsSinceEpoch;

  /// Moves a state that predates the Arena to its start.
  static ReadUploadState started(ReadUploadState state, DateTime start) {
    if (state.arena) return state;
    return ReadUploadState(cursor: math.max(state.cursor, millis(start)), backfilled: state.backfilled, arena: true);
  }

  /// The rows to send (history at or after the cursor) and the state to keep once they are all sent.
  static ({List<ReadRow> rows, ReadUploadState state}) plan(List<ReadChapterEntry> entries, ReadUploadState state,
      {String? fallbackSourceName}) {
    var cursor = state.cursor;
    final rows = <ReadRow>[];
    for (final entry in entries) {
      if (entry.lastRead < state.cursor) continue;
      final r = row(entry, fallbackSourceName: fallbackSourceName);
      if (r == null) continue;
      rows.add(r);
      cursor = math.max(cursor, entry.lastRead);
    }
    return (rows: rows, state: ReadUploadState(cursor: cursor, backfilled: state.backfilled, arena: state.arena));
  }
}

/// What an upload pass changes beyond the new reads.
abstract final class ReadReconcile {
  /// [entries] is the whole local history. [start] is when the player joined (null: nothing is re-sent). With no
  /// local history at all nothing is deleted.
  static ({List<String> stale, List<ReadChapterEntry> missing}) diff(
      List<ReadChapterEntry> entries, List<ServerRead> server, int? start) {
    final qualifying = <String, ReadChapterEntry>{};
    for (final e in entries) {
      if (ReadRule.qualifies(e)) qualifying[ReadUploadBuilder.clientIdOf(e)] = e;
    }
    final onServer = server.map((s) => s.clientId).toSet();
    final stale = entries.isEmpty ? <String>[] : (onServer.where((id) => !qualifying.containsKey(id)).toList()..sort());
    final missing = start == null
        ? <ReadChapterEntry>[]
        : (qualifying.entries.where((e) => !onServer.contains(e.key) && e.value.lastRead >= start).map((e) => e.value).toList()
          ..sort((a, b) => a.lastRead.compareTo(b.lastRead)));
    return (stale: stale, missing: missing);
  }
}

/// What one upload run changed on the server.
class ReadSyncResult {
  const ReadSyncResult({this.sent = 0, this.deleted = 0});
  final int sent;
  final int deleted;
  bool get changed => sent > 0 || deleted > 0;
}
