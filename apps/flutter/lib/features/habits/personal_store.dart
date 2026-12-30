/// Ratings, notes, the binge queue and top lists (iOS `PersonalStore`). Kept as JSON strings in the settings store
/// like iOS keeps them in the defaults, keyed by series key, so sync and backups carry them with the other settings.
library;

import 'dart:convert';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/backup/backup_service.dart';
import '../../data/backup/backup_merge.dart';
import '../../data/backup/models/yorin.dart';
import '../../data/db/records.dart';
import '../../data/settings/setting_keys.dart';
import '../../data/settings/setting_value.dart';
import '../../data/settings/settings_providers.dart';
import '../../data/settings/settings_store.dart';
import 'reading_plan.dart';

/// A series as personal data names it: its source and URL (`source \n url`, as sync keys manga), which mean the
/// same on every device where row ids don't.
class SeriesKey {
  const SeriesKey(this.rawValue);

  SeriesKey.of(int source, String url) : rawValue = '$source\n$url';

  factory SeriesKey.manga(MangaRecord manga) => SeriesKey.of(manga.source, manga.url);

  final String rawValue;

  int? get source {
    final split = rawValue.indexOf('\n');
    return split < 0 ? null : int.tryParse(rawValue.substring(0, split));
  }

  String? get url {
    final split = rawValue.indexOf('\n');
    return split < 0 || source == null ? null : rawValue.substring(split + 1);
  }

  @override
  bool operator ==(Object other) => other is SeriesKey && other.rawValue == rawValue;

  @override
  int get hashCode => rawValue.hashCode;

  @override
  String toString() => 'SeriesKey($rawValue)';
}

/// The reader's own view of a series: a 1-10 score and a short private note.
class PersonalRating {
  const PersonalRating({this.score, this.note = ''});

  static const scores = [1, 2, 3, 4, 5, 6, 7, 8, 9, 10];
  static const noteLimit = 500;

  final int? score;
  final String note;

  bool get isEmpty => score == null && note.trim().isEmpty;

  PersonalRating copyWith({int? score, bool clearScore = false, String? note}) =>
      PersonalRating(score: clearScore ? null : (score ?? this.score), note: note ?? this.note);

  Map<String, Object?> toJson() => {if (score != null) 'score': score, 'note': note};

  factory PersonalRating.fromJson(Map<String, Object?> json) =>
      PersonalRating(score: (json['score'] as num?)?.toInt(), note: (json['note'] as String?) ?? '');

  @override
  bool operator ==(Object other) => other is PersonalRating && other.score == score && other.note == note;

  @override
  int get hashCode => Object.hash(score, note);
}

/// A user-named, ordered list of series ("Top 10 isekai").
class TopList {
  const TopList({required this.id, required this.name, this.series = const []});

  /// A new, empty list with a fresh id.
  factory TopList.create({String name = '', List<SeriesKey> series = const []}) =>
      TopList(id: newUuid(), name: name, series: series);

  final String id;
  final String name;
  final List<SeriesKey> series;

  TopList copyWith({String? name, List<SeriesKey>? series}) =>
      TopList(id: id, name: name ?? this.name, series: series ?? this.series);

  Map<String, Object?> toJson() => {'id': id, 'name': name, 'series': [for (final s in series) s.rawValue]};

  factory TopList.fromJson(Map<String, Object?> json) => TopList(
        id: (json['id'] as String?) ?? newUuid(),
        name: (json['name'] as String?) ?? '',
        series: [for (final s in (json['series'] as List? ?? const [])) if (s is String) SeriesKey(s)],
      );
}

/// An uppercase version 4 UUID, as Swift writes them.
String newUuid([Random? random]) {
  final r = random ?? Random.secure();
  final bytes = List<int>.generate(16, (_) => r.nextInt(256));
  bytes[6] = (bytes[6] & 0x0f) | 0x40;
  bytes[8] = (bytes[8] & 0x3f) | 0x80;
  final hex = [for (final b in bytes) b.toRadixString(16).padLeft(2, '0')].join().toUpperCase();
  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
}

/// The binge queue's order: series in the order the reader put them, each once (iOS `BingeQueueLogic`).
abstract final class BingeQueueLogic {
  static List<K> adding<K>(K key, List<K> queue) => queue.contains(key) ? queue : [...queue, key];

  static List<K> removing<K>(K key, List<K> queue) => [for (final k in queue) if (k != key) k];

  /// Moves the item at [from] to index [to] of the list without it (Flutter's `ReorderableList.onReorderItem`).
  static List<K> moving<K>(List<K> queue, int from, int to) {
    final moved = [...queue];
    if (from < 0 || from >= moved.length) return moved;
    final item = moved.removeAt(from);
    moved.insert(to.clamp(0, moved.length), item);
    return moved;
  }

  /// The series to offer after finishing [current]: the first one after it in the queue with chapters left,
  /// wrapping around to the start; the first with chapters left when [current] isn't queued. Never [current].
  static K? next<K>(K current, List<K> queue, {required bool Function(K) hasChaptersLeft}) {
    final index = queue.indexOf(current);
    final start = index < 0 ? 0 : index + 1;
    final ordered = [...queue.sublist(start), ...queue.sublist(0, start)];
    for (final k in ordered) {
      if (k != current && hasChaptersLeft(k)) return k;
    }
    return null;
  }
}

abstract final class PersonalKeys {
  static const ratings = StringKey('personal_ratings', SettingKind.string, '');
  static const queue = StringKey('personal_binge_queue', SettingKind.string, '');
  static const lists = StringKey('personal_top_lists', SettingKind.string, '');

  /// Chapters a day per queued series: a JSON object from series key to count, beside the queue so an older app
  /// keeps its queue (`contracts/fixtures/reading-plan/README.md`).
  static const dailyCounts = StringKey('personal_binge_daily_counts', SettingKind.string, '');

  /// Page bookmarks (iOS `PersonalStore.Keys.bookmarks`), held by the reader's `page_bookmarks.dart`.
  static const bookmarks = StringKey('personal_page_bookmarks', SettingKind.string, '');

  static const synced = <SettingKey<Object>>[ratings, queue, lists, bookmarks, dailyCounts];
}

class PersonalState {
  const PersonalState({
    this.ratings = const {},
    this.queue = const [],
    this.lists = const [],
    this.dailyCounts = const {},
  });

  final Map<String, PersonalRating> ratings;
  final List<SeriesKey> queue;
  final List<TopList> lists;

  /// Series key to chapters a day (1...20); a series without an entry isn't in today's plan.
  final Map<String, int> dailyCounts;

  PersonalRating rating(SeriesKey series) => ratings[series.rawValue] ?? const PersonalRating();

  bool isQueued(SeriesKey series) => queue.contains(series);

  TopList? list(String id) {
    for (final l in lists) {
      if (l.id == id) return l;
    }
    return null;
  }

  /// The series' count as the plan reads it; null when it isn't in today's plan.
  int? dailyCount(SeriesKey series) => ReadingPlan.dailyCount(dailyCounts[series.rawValue]);

  /// The queue as a backup holds it (7704).
  List<BackupQueueEntry> backupQueue() => [
        for (final key in queue)
          if (key.source != null && key.url != null)
            BackupQueueEntry(source: key.source!, url: key.url!, dailyCount: dailyCount(key) ?? 0),
      ];

  static PersonalState load(SettingsStore store) {
    Object? decode(StringKey key) {
      final text = store.get(key);
      if (text.isEmpty) return null;
      try {
        return jsonDecode(text);
      } catch (_) {
        return null;
      }
    }

    final ratings = decode(PersonalKeys.ratings);
    final queue = decode(PersonalKeys.queue);
    final lists = decode(PersonalKeys.lists);
    final counts = decode(PersonalKeys.dailyCounts);
    return PersonalState(
      ratings: ratings is Map
          ? {
              for (final e in ratings.entries)
                if (e.value is Map) '${e.key}': PersonalRating.fromJson((e.value as Map).cast<String, Object?>()),
            }
          : const {},
      queue: queue is List ? [for (final s in queue) if (s is String) SeriesKey(s)] : const [],
      lists: lists is List ? [for (final l in lists) if (l is Map) TopList.fromJson(l.cast<String, Object?>())] : const [],
      dailyCounts: counts is Map ? {for (final e in counts.entries) if (e.value is num) '${e.key}': (e.value as num).toInt()} : const {},
    );
  }
}

/// The personal store, live: follows the settings store, so sync and restores show up.
class PersonalNotifier extends Notifier<PersonalState> implements BingeQueueStore {
  static final _names = {for (final k in PersonalKeys.synced) k.name};

  SettingsStore? get _store => ref.read(settingsStoreProvider).value;

  @override
  PersonalState build() {
    final store = ref.watch(settingsStoreProvider).value;
    if (store == null) return const PersonalState();
    final sub = store.changes.where(_names.contains).listen((_) => state = PersonalState.load(store));
    ref.onDispose(sub.cancel);
    return PersonalState.load(store);
  }

  Future<void> _save(StringKey key, Object value) async => _store?.set(key, jsonEncode(value));

  // MARK: Ratings

  Future<void> setRating(SeriesKey series, PersonalRating rating) async {
    final trimmed = rating.note.length > PersonalRating.noteLimit
        ? rating.copyWith(note: rating.note.substring(0, PersonalRating.noteLimit))
        : rating;
    final updated = {...state.ratings};
    if (trimmed.isEmpty) {
      updated.remove(series.rawValue);
    } else {
      updated[series.rawValue] = trimmed;
    }
    state = PersonalState(ratings: updated, queue: state.queue, lists: state.lists, dailyCounts: state.dailyCounts);
    await _save(PersonalKeys.ratings, {for (final k in updated.keys.toList()..sort()) k: updated[k]!.toJson()});
  }

  // MARK: Binge queue

  bool isQueued(SeriesKey series) => state.isQueued(series);

  Future<void> toggleQueued(SeriesKey series) => _setQueue(
        isQueued(series) ? BingeQueueLogic.removing(series, state.queue) : BingeQueueLogic.adding(series, state.queue),
      );

  Future<void> removeFromQueue(SeriesKey series) => _setQueue(BingeQueueLogic.removing(series, state.queue));

  Future<void> moveQueue(int from, int to) => _setQueue(BingeQueueLogic.moving(state.queue, from, to));

  Future<void> _setQueue(List<SeriesKey> updated) async {
    // A series that leaves the queue takes its count with it.
    final kept = {
      for (final e in state.dailyCounts.entries)
        if (updated.any((k) => k.rawValue == e.key)) e.key: e.value,
    };
    state = PersonalState(ratings: state.ratings, queue: updated, lists: state.lists, dailyCounts: kept);
    await _save(PersonalKeys.queue, [for (final k in updated) k.rawValue]);
    await _saveCounts(kept);
  }

  Future<void> _saveCounts(Map<String, int> counts) =>
      _save(PersonalKeys.dailyCounts, {for (final k in counts.keys.toList()..sort()) k: counts[k]!});

  /// Sets (1...20) or clears (null) the series' count; only queued series have one.
  Future<void> setDailyCount(SeriesKey series, int? count) async {
    final updated = {...state.dailyCounts};
    final valid = ReadingPlan.dailyCount(count);
    if (state.isQueued(series) && valid != null) {
      updated[series.rawValue] = valid;
    } else {
      updated.remove(series.rawValue);
    }
    state = PersonalState(ratings: state.ratings, queue: state.queue, lists: state.lists, dailyCounts: updated);
    await _saveCounts(updated);
  }

  @override
  List<BackupQueueEntry> backupQueue() => state.backupQueue();

  /// A restore keeps the union of both queues; a count fills in only where this device has none.
  @override
  Future<void> saveQueue(List<BackupQueueEntry> queue) async {
    final keys = [for (final e in queue) SeriesKey.of(e.source, e.url)];
    final counts = <String, int>{};
    for (var i = 0; i < queue.length; i++) {
      final count = ReadingPlan.dailyCount(queue[i].dailyCount);
      if (count != null) counts[keys[i].rawValue] = count;
    }
    state = PersonalState(ratings: state.ratings, queue: keys, lists: state.lists, dailyCounts: counts);
    await _save(PersonalKeys.queue, [for (final k in keys) k.rawValue]);
    await _saveCounts(counts);
  }

  /// Merges a backup's queue into this device's (union, counts fill gaps).
  Future<void> mergeBackupQueue(List<BackupQueueEntry> incoming) async {
    if (incoming.isEmpty) return;
    await saveQueue(mergeBingeQueue(local: state.backupQueue(), backup: incoming));
  }

  // MARK: Top lists

  /// Adds [list], or replaces the one with its id.
  Future<void> saveList(TopList list) {
    final updated = [...state.lists];
    final index = updated.indexWhere((l) => l.id == list.id);
    if (index >= 0) {
      updated[index] = list;
    } else {
      updated.add(list);
    }
    return _setLists(updated);
  }

  Future<void> deleteList(String id) => _setLists([for (final l in state.lists) if (l.id != id) l]);

  Future<void> moveLists(int from, int to) => _setLists(BingeQueueLogic.moving(state.lists, from, to));

  /// Adds or removes [series] in the list [listId].
  Future<void> toggleInList(SeriesKey series, String listId) {
    final list = state.list(listId);
    if (list == null) return Future.value();
    final has = list.series.contains(series);
    return saveList(list.copyWith(
      series: has ? BingeQueueLogic.removing(series, list.series) : BingeQueueLogic.adding(series, list.series),
    ));
  }

  Future<void> _setLists(List<TopList> updated) async {
    state = PersonalState(ratings: state.ratings, queue: state.queue, lists: updated, dailyCounts: state.dailyCounts);
    await _save(PersonalKeys.lists, [for (final l in updated) l.toJson()]);
  }
}

final personalProvider = NotifierProvider<PersonalNotifier, PersonalState>(PersonalNotifier.new);
