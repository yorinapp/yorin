/// The media tables (anime, shows, movies): entries, episodes, watch progress, history, categories, tracks, sources
/// and catalog mappings. Ported from iOS `Media/AppDatabase+Media.swift`, `+MediaEpisodes`, `+MediaHistory`,
/// `+MediaUpdates`, `+MediaCategories`, `+MediaSources` and `+MediaMove`.
library;

import 'package:sqlite3/sqlite3.dart';

import '../media_records.dart';
import '../off_main_read.dart';
import '../../../domain/library_pins.dart';
import '../library_pin_store.dart';
import '../records.dart';
import '../yorin_database.dart';

int _i(Object? v) => v == null ? 0 : (v as num).toInt();

/// A media library entry with the counts the library shows. Mirrors iOS `LibraryMedia`.
class LibraryMedia {
  const LibraryMedia({
    required this.media,
    required this.unseen,
    required this.seen,
    required this.totalEpisodes,
    required this.lastSeen,
    required this.latestFetch,
    required this.categoryIds,
    required this.newEpisodes,
    this.pinnedAt = 0,
  });

  factory LibraryMedia.fromRow(Map<String, Object?> r) => LibraryMedia(
        media: MediaRecord.fromRow(r),
        unseen: _i(r['unseen']),
        seen: _i(r['seen_count']),
        totalEpisodes: _i(r['total']),
        lastSeen: _i(r['last_seen']),
        latestFetch: _i(r['latest_fetch']),
        newEpisodes: _i(r['new_episodes']),
        pinnedAt: LibraryPins.pinnedAt(_i(r['pinned_at'])),
        categoryIds: [for (final s in ((r['category_ids'] as String?) ?? '').split(',')) ?int.tryParse(s)],
      );

  final MediaRecord media;
  final int unseen;
  final int seen;
  final int totalEpisodes;

  /// When an episode of this entry was last watched, 0 if never.
  final Millis lastSeen;

  /// Newest `date_fetch` among its episodes.
  final Millis latestFetch;

  /// Categories it belongs to; empty means the default category.
  final List<int> categoryIds;

  /// Unseen episodes fetched after both the last watch and the day it was added: the "new" badge. A first sync stores
  /// `date_fetch` = 0, so it never counts.
  final int newEpisodes;

  /// When it was pinned to the top of the library, in ms; 0 = not pinned.
  final Millis pinnedAt;

  int get id => media.id ?? 0;
}

/// What one progress write says: where the player is, how long the episode is, and how long was watched since the
/// last write. Mirrors iOS `MediaProgress`.
class MediaProgress {
  const MediaProgress({required this.positionMs, required this.durationMs, this.watchedMs = 0, this.markSeen = false});

  final int positionMs;
  final int durationMs;

  /// Watch time since the previous write, added to the history's total.
  final int watchedMs;

  /// The watched threshold was reached.
  final bool markSeen;
}

/// A Recents row: the last-watched episode of one media entry. Mirrors iOS `MediaHistoryItem`.
class MediaHistoryItem {
  const MediaHistoryItem({required this.media, required this.episode, required this.history});

  final MediaRecord media;
  final MediaEpisodeRecord episode;
  final MediaHistoryRecord history;

  int get id => history.id ?? 0;

  /// Time left in the episode, 0 when seen or unknown.
  int get remainingMs {
    if (episode.seen || episode.durationMs <= 0) return 0;
    final left = episode.durationMs - episode.positionMs;
    return left < 0 ? 0 : left;
  }
}

/// An Updates row: an episode a library refresh found, with its entry.
class MediaUpdateItem {
  const MediaUpdateItem({required this.media, required this.episode});

  final MediaRecord media;
  final MediaEpisodeRecord episode;

  int get id => episode.id ?? 0;
}

/// "Watching from" (`docs/anilist-search.md`, `contracts/fixtures/episode-remap`): an anime moves to another source
/// and keeps its progress per episode. Mirrors iOS `MediaEpisodeRemap`.
abstract final class MediaEpisodeRemap {
  /// Each new episode takes over the stored row with its number (and season, when both have one); when the numbers
  /// hardly overlap (a source that counts on from the previous season) or one side counts from 0 and the other from 1
  /// they pair up in watching order instead.
  static MediaRemapPlan plan(List<MediaEpisodeRecord> stored, List<MediaEpisodeRecord> rawIncoming) {
    // A source may list one link twice (sub and dub, or the same link per season): the first one stays. Two rows with
    // one url would break the (media, url) key.
    final seenUrls = <String>{};
    final incoming = [
      for (final e in rawIncoming)
        if (seenUrls.add(e.url)) e,
    ];
    final paired = pairing([for (final e in stored) _key(e)], [for (final e in incoming) _key(e)]);
    final pairs = <(MediaEpisodeRecord, MediaEpisodeRecord?)>[
      for (var i = 0; i < incoming.length; i++) (incoming[i], paired[i] == null ? null : stored[paired[i]!]),
    ];
    final used = <int>{};
    final updates = <MediaEpisodeRecord>[];
    final inserts = <MediaEpisodeRecord>[];
    for (var i = 0; i < pairs.length; i++) {
      final (episode, own) = pairs[i];
      final ownId = own?.id;
      if (own != null && ownId != null && used.add(ownId)) {
        updates.add(MediaEpisodeRecord(
          id: own.id,
          mediaId: own.mediaId,
          url: episode.url,
          name: episode.name,
          scanlator: own.scanlator,
          episodeNumber: episode.episodeNumber,
          seasonNumber: episode.seasonNumber,
          sourceOrder: i,
          dateUpload: own.dateUpload,
          dateFetch: own.dateFetch,
          seen: own.seen,
          bookmark: own.bookmark,
          filler: episode.filler,
          positionMs: own.positionMs,
          durationMs: own.durationMs,
          summary: own.summary,
          previewUrl: episode.previewUrl ?? own.previewUrl,
        ));
      } else {
        inserts.add(MediaEpisodeRecord(
          mediaId: episode.mediaId,
          url: episode.url,
          name: episode.name,
          scanlator: episode.scanlator,
          episodeNumber: episode.episodeNumber,
          seasonNumber: episode.seasonNumber,
          sourceOrder: i,
          dateUpload: episode.dateUpload,
          dateFetch: episode.dateFetch,
          seen: episode.seen,
          bookmark: episode.bookmark,
          filler: episode.filler,
          positionMs: episode.positionMs,
          durationMs: episode.durationMs,
          summary: episode.summary,
          previewUrl: episode.previewUrl,
        ));
      }
    }
    final deletes = [
      for (final e in stored)
        if (e.id != null && !used.contains(e.id)) e.id!,
    ];
    return MediaRemapPlan(updates: updates, inserts: inserts, deletes: deletes);
  }

  static MediaRemapKey _key(MediaEpisodeRecord e) =>
      (number: e.episodeNumber, season: e.seasonNumber, seen: e.seen, positionMs: e.positionMs);

  /// The index of the stored row each incoming episode takes over (null: a new row), the rule of
  /// `contracts/fixtures/episode-remap` (iOS `MediaEpisodeRemap.pairing`, desktop `remap_episodes`).
  static List<int?> pairing(List<MediaRemapKey> stored, List<MediaRemapKey> incoming) {
    bool sameSeason(double a, double b) => a < 0 || b < 0 || a == b;
    bool matches(MediaRemapKey s, MediaRemapKey e) => s.number == e.number && sameSeason(s.season, e.season);
    int byKey(MediaRemapKey a, MediaRemapKey b) {
      final s = a.season.compareTo(b.season);
      return s != 0 ? s : a.number.compareTo(b.number);
    }

    final overlap = incoming.where((e) => stored.any((s) => matches(s, e))).length;
    final mine = [for (var i = 0; i < stored.length; i++) i]..sort((a, b) => byKey(stored[a], stored[b]));
    final order = [for (var i = 0; i < incoming.length; i++) i]..sort((a, b) => byKey(incoming[a], incoming[b]));
    // One side counts from 0, the other from 1 (in every season): the same episodes, one number apart. Any other
    // shift is a different window of episodes and pairs by number.
    var shifted = false;
    if (mine.length == order.length && mine.length >= 2) {
      final offset = incoming[order[0]].number - stored[mine[0]].number;
      shifted = offset == 1 || offset == -1;
      for (var k = 0; shifted && k < mine.length; k++) {
        final s = stored[mine[k]];
        final e = incoming[order[k]];
        final starts =
            k == 0 || s.season != stored[mine[k - 1]].season || e.season != incoming[order[k - 1]].season;
        final lower = offset > 0 ? s.number : e.number;
        shifted = sameSeason(s.season, e.season) && e.number - s.number == offset && (!starts || lower == 0);
      }
    }
    final pairs = List<int?>.filled(incoming.length, null);
    final minCount = stored.length < incoming.length ? stored.length : incoming.length;
    if (shifted || overlap * 2 < minCount) {
      for (var rank = 0; rank < order.length && rank < mine.length; rank++) {
        pairs[order[rank]] = mine[rank];
      }
      return pairs;
    }
    final used = <int>{};
    for (var i = 0; i < incoming.length; i++) {
      // The most progress (seen, then position); on a tie the earlier row.
      int? best;
      for (var row = 0; row < stored.length; row++) {
        final own = stored[row];
        if (!matches(own, incoming[i]) || used.contains(row)) continue;
        if (best != null) {
          final current = stored[best];
          final cs = current.seen ? 1 : 0;
          final rs = own.seen ? 1 : 0;
          if (cs > rs || (cs == rs && current.positionMs >= own.positionMs)) continue;
        }
        best = row;
      }
      if (best != null) {
        used.add(best);
        pairs[i] = best;
      }
    }
    return pairs;
  }
}

/// What the episode pairing looks at: number, season (below 0 = none) and progress.
typedef MediaRemapKey = ({double number, double season, bool seen, int positionMs});

class MediaRemapPlan {
  const MediaRemapPlan({required this.updates, required this.inserts, required this.deletes});

  /// Stored rows that take a new episode's address and details, keeping their progress.
  final List<MediaEpisodeRecord> updates;
  final List<MediaEpisodeRecord> inserts;

  /// Rows the new source doesn't have.
  final List<int> deletes;
}

class MediaRepository {
  MediaRepository(this.db);

  final YorinDatabase db;

  /// Tables the media library query reads.
  static const libraryTables = {'media', 'media_episode', 'media_history', 'media_categories'};

  static String _kindFilter(String alias, Set<MediaKind>? kinds, List<Object?> args) {
    if (kinds == null) return '';
    final values = [for (final k in kinds) k.code]..sort();
    args.addAll(values);
    return ' AND $alias.kind IN (${questionMarks(values.length)})';
  }

  /// Library media of [kinds] added since [since] (ms), newest first: the "Recently added" row.
  List<MediaRecord> recentlyAddedMedia({Set<MediaKind>? kinds, required Millis since, int limit = 20}) =>
      db.read((raw) {
        final args = <Object?>[since];
        final kindFilter = _kindFilter('m', kinds, args);
        args.add(limit);
        return [
          for (final r in raw.select(
            'SELECT m.* FROM media m WHERE m.favorite = 1 AND m.date_added > 0 AND m.date_added >= ?$kindFilter '
            'ORDER BY m.date_added DESC, m._id DESC LIMIT ?',
            args,
          ))
            MediaRecord.fromRow(r),
        ];
      });

  static MediaRecord? _fetch(Database raw, int id) {
    final rows = raw.select('SELECT * FROM media WHERE _id = ?', [id]);
    return rows.isEmpty ? null : MediaRecord.fromRow(rows.first);
  }

  static MediaRecord? _bySource(Database raw, int sourceId, String url) {
    final rows = raw.select('SELECT * FROM media WHERE source_id = ? AND url = ?', [sourceId, url]);
    return rows.isEmpty ? null : MediaRecord.fromRow(rows.first);
  }

  static MediaRecord _insert(Database raw, MediaRecord media) {
    final cols = MediaRecord.columns.skip(1).toList();
    raw.execute('INSERT INTO media (${cols.join(', ')}) VALUES (${questionMarks(cols.length)})', media.values);
    return media.copyWith(id: raw.lastInsertRowId);
  }

  static void _update(Database raw, MediaRecord media) {
    final cols = MediaRecord.columns.skip(1).toList();
    raw.execute('UPDATE media SET ${cols.map((c) => '$c = ?').join(', ')} WHERE _id = ?', [...media.values, media.id]);
  }

  static MediaEpisodeRecord _insertEpisode(Database raw, MediaEpisodeRecord e) {
    final cols = MediaEpisodeRecord.columns.skip(1).toList();
    raw.execute('INSERT INTO media_episode (${cols.join(', ')}) VALUES (${questionMarks(cols.length)})', e.values);
    return e.copyWith(id: raw.lastInsertRowId);
  }

  static void _updateEpisode(Database raw, MediaEpisodeRecord e) {
    final cols = MediaEpisodeRecord.columns.skip(1).toList();
    raw.execute(
      'UPDATE media_episode SET ${cols.map((c) => '$c = ?').join(', ')} WHERE _id = ?',
      [...e.values, e.id],
    );
  }

  static List<MediaEpisodeRecord> _episodesOf(Database raw, int mediaId) => [
        for (final r in raw.select('SELECT * FROM media_episode WHERE media_id = ?', [mediaId]))
          MediaEpisodeRecord.fromRow(r),
      ];

  // MARK: Entries

  MediaRecord? byId(int id) => db.read((raw) => _fetch(raw, id));

  MediaRecord? bySource(int sourceId, String url) => db.read((raw) => _bySource(raw, sourceId, url));

  /// The stored entry for a source listing entry, inserting it if new. A known entry keeps its data, except a missing
  /// thumbnail or backdrop is filled in.
  MediaRecord networkToLocal(MediaRecord media) => db.write({'media'}, (raw) {
        final stored = _bySource(raw, media.sourceId, media.url);
        if (stored != null) {
          if (stored.thumbnailUrl == null || stored.backgroundUrl == null) {
            final filled = stored.copyWith(
              thumbnailUrl: stored.thumbnailUrl ?? media.thumbnailUrl,
              backgroundUrl: stored.backgroundUrl ?? media.backgroundUrl,
            );
            _update(raw, filled);
            return filled;
          }
          return stored;
        }
        return _insert(raw, media);
      });

  /// Inserts a new row (null id) or updates the stored one.
  MediaRecord save(MediaRecord media) => db.write({'media'}, (raw) {
        if (media.id == null) return _insert(raw, media);
        _update(raw, media);
        return media;
      });

  /// Adds to or removes from the library. Adding stamps `date_added`; removing clears categories.
  void setFavorite(int mediaId, bool favorite, {List<int> categories = const [], Millis? now}) =>
      db.write({'media', 'media_categories'}, (raw) {
        final media = _fetch(raw, mediaId);
        if (media == null) return;
        _update(raw, media.copyWith(favorite: favorite, dateAdded: favorite ? (now ?? nowMillis()) : null));
        raw.execute('DELETE FROM media_categories WHERE media_id = ?', [mediaId]);
        if (favorite) {
          for (final c in categories) {
            raw.execute('INSERT OR IGNORE INTO media_categories (media_id, category_id) VALUES (?, ?)', [mediaId, c]);
          }
        }
      });

  /// The library for one mode ([kinds] null = every kind), with episode counts, by title.
  List<LibraryMedia> library({Set<MediaKind>? kinds}) => db.read((raw) {
        final args = <Object?>[];
        final sql = '''
          SELECT m.*,
              (SELECT COUNT(*) FROM media_episode e WHERE e.media_id = m._id AND e.seen = 0) AS unseen,
              (SELECT COUNT(*) FROM media_episode e WHERE e.media_id = m._id AND e.seen = 1) AS seen_count,
              (SELECT COUNT(*) FROM media_episode e WHERE e.media_id = m._id) AS total,
              (SELECT MAX(h.last_seen) FROM media_history h JOIN media_episode e ON e._id = h.episode_id
                  WHERE e.media_id = m._id) AS last_seen,
              (SELECT MAX(e.date_fetch) FROM media_episode e WHERE e.media_id = m._id) AS latest_fetch,
              (SELECT GROUP_CONCAT(c.category_id) FROM media_categories c WHERE c.media_id = m._id) AS category_ids,
              (SELECT COUNT(*) FROM media_episode e WHERE e.media_id = m._id AND e.seen = 0 AND e.date_fetch > 0
                  AND e.date_fetch > MAX(m.date_added, COALESCE((SELECT MAX(h.last_seen) FROM media_history h
                      JOIN media_episode x ON x._id = h.episode_id WHERE x.media_id = m._id), 0))
              ) AS new_episodes
          FROM media m WHERE m.favorite = 1${_kindFilter('m', kinds, args)}
          ORDER BY m.title COLLATE NOCASE
        ''';
        return [for (final r in raw.select(sql, args)) LibraryMedia.fromRow(r)];
      });

  /// The query runs on a background isolate ([watchOffMainIsolate]), as the manga library's does: with a big library
  /// its counts over every episode or chapter stalled the UI isolate, which on Android is the main thread, after every
  /// write (an account sync applying page after page).
  Stream<List<LibraryMedia>> watchLibrary({Set<MediaKind>? kinds}) =>
      watchOffMainIsolate(db, libraryTables, kinds, _readLibrary);

  // MARK: External ids

  /// Replaces the given providers' ids; providers not named are kept.
  void setExternalIds(int mediaId, Map<String, String> ids) => db.write({'media_external_id'}, (raw) {
        for (final e in ids.entries) {
          raw.execute(
            'INSERT OR REPLACE INTO media_external_id (media_id, provider, value) VALUES (?, ?, ?)',
            [mediaId, e.key, e.value],
          );
        }
      });

  Map<String, String> externalIds(int mediaId) => db.read((raw) {
        final result = <String, String>{};
        for (final r in raw.select('SELECT provider, value FROM media_external_id WHERE media_id = ?', [mediaId])) {
          result.putIfAbsent(r['provider']! as String, () => r['value']! as String);
        }
        return result;
      });

  /// One provider's id for every entry that has one, by media id (the library's season grouping).
  Map<int, String> externalIdsFor(String provider) => db.read((raw) {
        final result = <int, String>{};
        for (final r in raw.select('SELECT media_id, value FROM media_external_id WHERE provider = ?', [provider])) {
          result.putIfAbsent(_i(r['media_id']), () => r['value']! as String);
        }
        return result;
      });

  /// Entries carrying an external id, e.g. everything linked to AniList 21.
  List<MediaRecord> byExternalId(String provider, String externalId) => db.read((raw) => [
        for (final r in raw.select('''
          SELECT m.* FROM media m JOIN media_external_id x ON x.media_id = m._id
          WHERE x.provider = ? AND x.value = ? ORDER BY m._id
        ''', [provider, externalId]))
          MediaRecord.fromRow(r),
      ]);

  // MARK: Episodes

  /// Episodes in source order (the source's first item first).
  List<MediaEpisodeRecord> episodesOf(int mediaId) => db.read((raw) => [
        for (final r in raw.select('SELECT * FROM media_episode WHERE media_id = ? ORDER BY source_order', [mediaId]))
          MediaEpisodeRecord.fromRow(r),
      ]);

  Stream<List<MediaEpisodeRecord>> watchEpisodesOf(int mediaId) =>
      db.watch({'media_episode'}, () => episodesOf(mediaId));

  MediaEpisodeRecord? episode(int id) => db.read((raw) {
        final rows = raw.select('SELECT * FROM media_episode WHERE _id = ?', [id]);
        return rows.isEmpty ? null : MediaEpisodeRecord.fromRow(rows.first);
      });

  /// The list without a repeated link: the first of each url is kept, as Mihon does (the episode table is unique on
  /// `(media_id, url)`).
  static List<MediaEpisodeRecord> uniqueEpisodesByUrl(List<MediaEpisodeRecord> list) {
    final seen = <String>{};
    return [for (final e in list) if (seen.add(e.url)) e];
  }

  /// Stores the episode list a source returned, in its order. New episodes get `date_fetch` = [now]; known ones (same
  /// url) keep their watch state and take the source's details; episodes the source dropped are removed unless they
  /// carry state or history. The first sync of an entry is never "new": its episodes get `date_fetch` = 0.
  ///
  /// Returns how many episodes were new (0 on a first sync).
  int syncEpisodes(List<MediaEpisodeRecord> list, int mediaId, {Millis? now}) =>
      db.write({'media_episode'}, (raw) {
        final at = now ?? nowMillis();
        final stored = _episodesOf(raw, mediaId);
        final byUrl = <String, MediaEpisodeRecord>{};
        for (final e in stored) {
          byUrl.putIfAbsent(e.url, () => e);
        }
        final firstSync = stored.isEmpty;
        var added = 0;
        // A source may list the same link twice (a movie's video repeated): keep the first, as Mihon does.
        final unique = uniqueEpisodesByUrl(list);
        for (var order = 0; order < unique.length; order++) {
          final incoming = unique[order];
          final known = byUrl.remove(incoming.url);
          if (known != null) {
            _updateEpisode(raw, known.withSourceDetails(incoming, order));
          } else {
            _insertEpisode(
              raw,
              MediaEpisodeRecord(
                mediaId: mediaId,
                url: incoming.url,
                name: incoming.name,
                scanlator: incoming.scanlator,
                episodeNumber: incoming.episodeNumber,
                seasonNumber: incoming.seasonNumber,
                sourceOrder: order,
                dateUpload: incoming.dateUpload,
                dateFetch: firstSync ? 0 : at,
                seen: incoming.seen,
                bookmark: incoming.bookmark,
                filler: incoming.filler,
                positionMs: incoming.positionMs,
                durationMs: incoming.durationMs,
                summary: incoming.summary,
                previewUrl: incoming.previewUrl,
              ),
            );
            if (!firstSync) added += 1;
          }
        }
        final watched = {
          for (final r in raw.select('''
            SELECT h.episode_id FROM media_history h JOIN media_episode e ON e._id = h.episode_id
            WHERE e.media_id = ?
          ''', [mediaId]))
            _i(r['episode_id']),
        };
        for (final gone in byUrl.values) {
          final id = gone.id;
          if (gone.hasState || id == null || watched.contains(id)) continue;
          raw.execute('DELETE FROM media_episode WHERE _id = ?', [id]);
        }
        return added;
      });

  /// One progress write from the player: position and duration, the seen mark at the watched threshold (which never
  /// clears it), and history. Incognito callers skip this entirely.
  void saveProgress(int episodeId, MediaProgress progress, {Millis? at}) =>
      db.write({'media_episode', 'media_history'}, (raw) {
        final rows = raw.select('SELECT * FROM media_episode WHERE _id = ?', [episodeId]);
        if (rows.isEmpty) return;
        final episode = MediaEpisodeRecord.fromRow(rows.first);
        _updateEpisode(
          raw,
          episode.copyWith(
            positionMs: progress.positionMs < 0 ? 0 : progress.positionMs,
            durationMs: progress.durationMs > 0 ? progress.durationMs : null,
            seen: episode.seen || progress.markSeen,
          ),
        );
        raw.execute('''
          INSERT INTO media_history (episode_id, last_seen, watch_duration_ms) VALUES (?, ?, ?)
          ON CONFLICT(episode_id) DO UPDATE SET
              last_seen = MAX(last_seen, excluded.last_seen),
              watch_duration_ms = watch_duration_ms + excluded.watch_duration_ms
        ''', [episodeId, at ?? nowMillis(), progress.watchedMs < 0 ? 0 : progress.watchedMs]);
      });

  /// Marks episodes seen or unseen. Unseen also resets the position, so it starts over.
  void setSeen(List<int> episodeIds, bool seen) {
    if (episodeIds.isEmpty) return;
    db.write({'media_episode'}, (raw) {
      final reset = seen ? '' : ', position_ms = 0';
      raw.execute(
        'UPDATE media_episode SET seen = ?$reset WHERE _id IN (${questionMarks(episodeIds.length)})',
        [seen ? 1 : 0, ...episodeIds],
      );
    });
  }

  /// Sets an episode's watch state as a media server reports it (no history row: nothing was played here). A seen
  /// episode keeps no position.
  void setWatchState(int episodeId, {required bool seen, required int positionMs, int? durationMs}) =>
      db.write({'media_episode'}, (raw) {
        final rows = raw.select('SELECT * FROM media_episode WHERE _id = ?', [episodeId]);
        if (rows.isEmpty) return;
        final episode = MediaEpisodeRecord.fromRow(rows.first);
        _updateEpisode(
          raw,
          episode.copyWith(
            seen: seen,
            positionMs: seen ? 0 : (positionMs < 0 ? 0 : positionMs),
            durationMs: durationMs != null && durationMs > 0 ? durationMs : null,
          ),
        );
      });

  void setBookmark(List<int> episodeIds, bool bookmark) {
    if (episodeIds.isEmpty) return;
    db.write({'media_episode'}, (raw) {
      raw.execute(
        'UPDATE media_episode SET bookmark = ? WHERE _id IN (${questionMarks(episodeIds.length)})',
        [bookmark ? 1 : 0, ...episodeIds],
      );
    });
  }

  // MARK: History

  static final _historyColumns = [
    aliasedColumns('m', MediaRecord.columns, 'm_'),
    aliasedColumns('e', MediaEpisodeRecord.columns, 'e_'),
    aliasedColumns('h', MediaHistoryRecord.columns, 'h_'),
  ].join(', ');

  List<MediaHistoryItem> _history(Database raw, Set<MediaKind>? kinds, String extraWhere, int limit, int offset) {
    final args = <Object?>[];
    final kindFilter = _kindFilter('m', kinds, args);
    args.addAll([limit, offset]);
    return [
      for (final r in raw.select('''
        SELECT $_historyColumns FROM media_history h
        JOIN media_episode e ON e._id = h.episode_id
        JOIN media m ON m._id = e.media_id
        WHERE h.last_seen = (
            SELECT MAX(h2.last_seen) FROM media_history h2 JOIN media_episode e2 ON e2._id = h2.episode_id
            WHERE e2.media_id = m._id
        )$kindFilter $extraWhere
        GROUP BY m._id
        ORDER BY h.last_seen DESC
        LIMIT ? OFFSET ?
      ''', args))
        MediaHistoryItem(
          media: MediaRecord.fromRow(r, 'm_'),
          episode: MediaEpisodeRecord.fromRow(r, 'e_'),
          history: MediaHistoryRecord.fromRow(r, 'h_'),
        ),
    ];
  }

  /// Watch history, newest first, one row per media entry (its latest episode).
  List<MediaHistoryItem> recentHistory({int limit = 50, int offset = 0, Set<MediaKind>? kinds}) =>
      db.read((raw) => _history(raw, kinds, '', limit, offset));

  Stream<List<MediaHistoryItem>> watchRecentHistory({int limit = 50, Set<MediaKind>? kinds}) => db.watch(
        {'media', 'media_episode', 'media_history'},
        () => recentHistory(limit: limit, kinds: kinds),
      );

  /// "Continue watching": entries whose latest watched episode is started but not seen.
  List<MediaHistoryItem> continueWatching({int limit = 20, Set<MediaKind>? kinds}) =>
      db.read((raw) => _history(raw, kinds, 'AND e.seen = 0 AND e.position_ms > 0', limit, 0));

  Stream<List<MediaHistoryItem>> watchContinueWatching({int limit = 20, Set<MediaKind>? kinds}) => db.watch(
        {'media', 'media_episode', 'media_history'},
        () => continueWatching(limit: limit, kinds: kinds),
      );

  /// When each of these episodes was last watched (episodes without history are left out).
  Map<int, Millis> lastSeen(List<int> episodeIds) {
    if (episodeIds.isEmpty) return {};
    return db.read((raw) => {
          for (final r in raw.select(
            'SELECT episode_id, last_seen FROM media_history WHERE episode_id IN (${questionMarks(episodeIds.length)})',
            episodeIds,
          ))
            _i(r['episode_id']): _i(r['last_seen']),
        });
  }

  /// Forgets the watch history of one entry (episodes keep their seen marks).
  void removeHistoryOf(int mediaId) => db.write({'media_history'}, (raw) {
        raw.execute(
          'DELETE FROM media_history WHERE episode_id IN (SELECT _id FROM media_episode WHERE media_id = ?)',
          [mediaId],
        );
      });

  void removeHistoryOfEpisode(int episodeId) => db.write(
        {'media_history'},
        (raw) => raw.execute('DELETE FROM media_history WHERE episode_id = ?', [episodeId]),
      );

  /// Episodes of library entries that a refresh found (`date_fetch` > 0, so never a first sync) at or after the entry
  /// was added, since [since], newest first.
  List<MediaUpdateItem> episodeUpdates({required Millis since, Set<MediaKind>? kinds, int limit = 200}) =>
      db.read((raw) {
        final args = <Object?>[since];
        final kindFilter = _kindFilter('m', kinds, args);
        args.add(limit);
        final cols = [
          aliasedColumns('m', MediaRecord.columns, 'm_'),
          aliasedColumns('e', MediaEpisodeRecord.columns, 'e_'),
        ].join(', ');
        return [
          for (final r in raw.select('''
            SELECT $cols FROM media_episode e
            JOIN media m ON m._id = e.media_id
            WHERE m.favorite = 1 AND e.date_fetch > 0 AND e.date_fetch >= m.date_added AND e.date_fetch >= ?
            $kindFilter
            ORDER BY e.date_fetch DESC, m.title COLLATE NOCASE, e.episode_number DESC
            LIMIT ?
          ''', args))
            MediaUpdateItem(media: MediaRecord.fromRow(r, 'm_'), episode: MediaEpisodeRecord.fromRow(r, 'e_')),
        ];
      });

  // MARK: Categories

  List<MediaCategoryRecord> categories() => db.read((raw) => [
        for (final r in raw.select('SELECT * FROM media_category ORDER BY sort')) MediaCategoryRecord.fromRow(r),
      ]);

  Stream<List<MediaCategoryRecord>> watchCategories() => db.watch({'media_category'}, categories);

  /// A new category at the end, in one library ([section]) or shared by both (null).
  MediaCategoryRecord createCategory(String name, {MediaCategorySection? section}) =>
      db.write({'media_category'}, (raw) {
        final last = (raw.select('SELECT MAX(sort) AS m FROM media_category').first['m'] as num?)?.toInt() ?? -1;
        final uuid = newSyncUuid();
        raw.execute(
          'INSERT INTO media_category (name, sort, flags, sync_uuid, section) VALUES (?, ?, 0, ?, ?)',
          [name, last + 1, uuid, MediaCategorySection.stored(section)],
        );
        return MediaCategoryRecord(
          id: raw.lastInsertRowId,
          name: name,
          order: last + 1,
          syncUuid: uuid,
          section: section,
        );
      });

  /// The categories one library shows (its own and the shared ones), in order.
  List<MediaCategoryRecord> categoriesIn(MediaCategorySection library) =>
      MediaCategorySection.categoriesIn(categories(), library, (c) => MediaCategorySection.stored(c.section));

  /// Moves a category to one library, or makes it shared by both (null).
  void setCategorySection(int id, MediaCategorySection? section) => db.write(
        {'media_category'},
        (raw) => raw.execute(
          'UPDATE media_category SET section = ? WHERE _id = ? AND section IS NOT ?',
          [MediaCategorySection.stored(section), id, MediaCategorySection.stored(section)],
        ),
      );

  /// Pins (at [at], default now; the sync clock when signed in) or unpins library titles.
  void setPinned(Iterable<int> ids, bool pinned, {Millis? at}) => db.write(
        {'media'},
        (raw) => LibraryPinStore.setPinned(raw, LibraryPinKind.media, ids, pinned, at ?? nowMillis()),
      );

  void renameCategory(int id, String name) => db.write(
        {'media_category'},
        (raw) => raw.execute('UPDATE media_category SET name = ? WHERE _id = ?', [name, id]),
      );

  void deleteCategory(int id) => db.write(
        {'media_category', 'media_categories'},
        (raw) => raw.execute('DELETE FROM media_category WHERE _id = ?', [id]),
      );

  /// Sets the order of all categories to the given id order.
  void reorderCategories(List<int> ids) => db.write({'media_category'}, (raw) {
        for (var i = 0; i < ids.length; i++) {
          raw.execute('UPDATE media_category SET sort = ? WHERE _id = ?', [i, ids[i]]);
        }
      });

  /// Replaces an entry's categories.
  void setCategories(int mediaId, List<int> categoryIds) => db.write({'media_categories'}, (raw) {
        raw.execute('DELETE FROM media_categories WHERE media_id = ?', [mediaId]);
        for (final c in categoryIds.toSet()) {
          raw.execute('INSERT INTO media_categories (media_id, category_id) VALUES (?, ?)', [mediaId, c]);
        }
      });

  List<int> categoryIdsOf(int mediaId) => db.read((raw) => [
        for (final r in raw.select(
          'SELECT category_id FROM media_categories WHERE media_id = ? ORDER BY category_id',
          [mediaId],
        ))
          _i(r['category_id']),
      ]);

  // MARK: Tracks

  List<MediaTrackRecord> tracksOf(int mediaId) => db.read((raw) => [
        for (final r in raw.select('SELECT * FROM media_track WHERE media_id = ? ORDER BY tracker_id', [mediaId]))
          MediaTrackRecord.fromRow(r),
      ]);

  /// Inserts or replaces the entry's record for that tracker (one per tracker, the table's `ON CONFLICT REPLACE`).
  MediaTrackRecord saveTrack(MediaTrackRecord track) => db.write({'media_track'}, (raw) {
        final cols = MediaTrackRecord.columns.skip(1).toList();
        raw.execute('INSERT INTO media_track (${cols.join(', ')}) VALUES (${questionMarks(cols.length)})', track.values);
        return MediaTrackRecord.fromRow(
          raw.select('SELECT * FROM media_track WHERE _id = ?', [raw.lastInsertRowId]).first,
        );
      });

  void deleteTrack(int mediaId, int trackerId) => db.write(
        {'media_track'},
        (raw) => raw.execute('DELETE FROM media_track WHERE media_id = ? AND tracker_id = ?', [mediaId, trackerId]),
      );

  /// Every library entry linked to a tracker, for refresh jobs.
  List<MediaTrackRecord> tracksOn(int trackerId) => db.read((raw) => [
        for (final r in raw.select('''
          SELECT t.* FROM media_track t JOIN media m ON m._id = t.media_id
          WHERE t.tracker_id = ? AND m.favorite = 1 ORDER BY t._id
        ''', [trackerId]))
          MediaTrackRecord.fromRow(r),
      ]);

  // MARK: Stremio add-ons, source repos, catalog mappings

  List<StremioAddonRecord> stremioAddons() => db.read((raw) => [
        for (final r in raw.select('SELECT * FROM stremio_addon ORDER BY position, added_at'))
          StremioAddonRecord.fromRow(r),
      ]);

  /// Adds or replaces an add-on by its transport url.
  void saveStremioAddon(StremioAddonRecord addon) => db.write({'stremio_addon'}, (raw) {
        raw.execute(
          'INSERT OR REPLACE INTO stremio_addon (transport_url, manifest_json, position, enabled, added_at) '
          'VALUES (?, ?, ?, ?, ?)',
          [addon.transportUrl, addon.manifestJson, addon.position, addon.enabled ? 1 : 0, addon.addedAt],
        );
      });

  void removeStremioAddon(String transportUrl) => db.write(
        {'stremio_addon'},
        (raw) => raw.execute('DELETE FROM stremio_addon WHERE transport_url = ?', [transportUrl]),
      );

  List<MediaSourceRepoRecord> sourceRepos() => db.read((raw) => [
        for (final r in raw.select('SELECT * FROM media_source_repo ORDER BY url')) MediaSourceRepoRecord.fromRow(r),
      ]);

  void saveSourceRepo(MediaSourceRepoRecord repo) => db.write({'media_source_repo'}, (raw) {
        raw.execute(
          'INSERT OR REPLACE INTO media_source_repo (url, name, kind, signing_key) VALUES (?, ?, ?, ?)',
          [repo.url, repo.name, repo.kind, repo.signingKey],
        );
      });

  void removeSourceRepo(String url) => db.write(
        {'media_source_repo'},
        (raw) => raw.execute('DELETE FROM media_source_repo WHERE url = ?', [url]),
      );

  /// Where a catalog entry lives on each source it was matched on, newest first.
  List<MediaMappingRecord> mappings(String catalogProvider, String catalogId) => db.read((raw) => [
        for (final r in raw.select(
          'SELECT * FROM media_mapping WHERE catalog_provider = ? AND catalog_id = ? ORDER BY updated_at DESC',
          [catalogProvider, catalogId],
        ))
          MediaMappingRecord.fromRow(r),
      ]);

  /// Saves a match. An automatic match never replaces one the user picked.
  void saveMapping(MediaMappingRecord mapping) => db.write({'media_mapping'}, (raw) {
        if (!mapping.manual) {
          final existing = raw.select(
            'SELECT manual FROM media_mapping WHERE catalog_provider = ? AND catalog_id = ? AND source_id = ?',
            [mapping.catalogProvider, mapping.catalogId, mapping.sourceId],
          );
          if (existing.isNotEmpty && _i(existing.first['manual']) != 0) return;
        }
        raw.execute(
          'INSERT INTO media_mapping (catalog_provider, catalog_id, source_id, url, manual, updated_at) '
          'VALUES (?, ?, ?, ?, ?, ?)',
          [
            mapping.catalogProvider, mapping.catalogId, mapping.sourceId, mapping.url, //
            mapping.manual ? 1 : 0, mapping.updatedAt,
          ],
        );
      });

  // MARK: Move ("Watching from")

  /// Moves the entry to [url] on [sourceId] with that source's [incoming] episodes ([MediaEpisodeRemap]). An entry
  /// already stored there (a browsed one) hands over its progress by number and makes way.
  MediaRecord? moveMedia(int mediaId, {required int sourceId, required String url, required List<MediaEpisodeRecord> incoming}) =>
      db.write({'media', 'media_episode', 'media_history', 'media_categories', 'media_track'}, (raw) {
        final media = _fetch(raw, mediaId);
        if (media == null) return null;
        final other = _bySource(raw, sourceId, url);
        final otherId = other?.id;
        if (otherId != null && otherId != mediaId) {
          final theirs = _episodesOf(raw, otherId);
          final mine = <double, MediaEpisodeRecord>{};
          for (final e in _episodesOf(raw, mediaId)) {
            mine.putIfAbsent(e.episodeNumber, () => e);
          }
          for (final episode in theirs.where((e) => e.seen || e.positionMs > 0)) {
            final own = mine[episode.episodeNumber];
            if (own == null || own.seen || !(episode.seen || episode.positionMs > own.positionMs)) continue;
            _updateEpisode(
              raw,
              own.copyWith(seen: episode.seen, positionMs: episode.positionMs, durationMs: episode.durationMs),
            );
          }
          raw.execute('DELETE FROM media WHERE _id = ?', [otherId]);
        }
        final moved = media.copyWith(sourceId: sourceId, url: url);
        _update(raw, moved);
        final plan = MediaEpisodeRemap.plan(_episodesOf(raw, mediaId), uniqueEpisodesByUrl(incoming));
        for (final id in plan.deletes) {
          raw.execute('DELETE FROM media_episode WHERE _id = ?', [id]);
        }
        // Rows take each other's addresses (a source whose urls overlap the stored ones): park them first, so the
        // (media, url) key is never held twice while the updates run.
        for (final row in plan.updates) {
          raw.execute('UPDATE media_episode SET url = ? WHERE _id = ?', ['\u0001move:${row.id}', row.id]);
        }
        for (final row in plan.updates) {
          _updateEpisode(raw, row);
        }
        for (final row in plan.inserts) {
          _insertEpisode(raw, row.copyWith(mediaId: mediaId, dateFetch: 0));
        }
        return moved;
      });
}

List<LibraryMedia> _readLibrary(YorinDatabase db, Set<MediaKind>? kinds) => MediaRepository(db).library(kinds: kinds);
