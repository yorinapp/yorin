import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/data/db/records.dart';
import 'package:yorin/data/settings/settings_backend.dart';
import 'package:yorin/data/settings/settings_store.dart';
import 'package:yorin/data/tracking/pending_track_updates.dart';
import 'package:yorin/data/tracking/track_storage.dart';
import 'package:yorin/data/tracking/tracker_id.dart';

class _Storage implements TrackStorage {
  _Storage(this.tracks);
  final List<TrackRecord> tracks;
  @override
  List<TrackRecord> tracksOf(int ownerId) => [for (final t in tracks) if (t.mangaId == ownerId) t];
  @override
  TrackRecord save(TrackRecord track) => track;
  @override
  void delete(int ownerId, int syncId) {}
}

TrackRecord _track(int owner, double read, {TrackerId tracker = TrackerId.aniList}) =>
    TrackRecord(id: owner, mangaId: owner, syncId: tracker.id, mediaId: 1, title: 'T', lastChapterRead: read, totalChapters: 0);

void main() {
  late SettingsStore store;
  late PendingTrackUpdates queue;

  setUp(() {
    store = SettingsStore(MemorySettingsBackend());
    queue = PendingTrackUpdates(store);
  });

  Future<PendingTrackRun> run({
    required List<TrackRecord> local,
    required Map<int, TrackRecord?> theirs,
    required List<(TrackKind, TrackRecord)> sent,
    bool loggedIn = true,
    bool failSend = false,
  }) {
    return queue.run(
      storage: (_) => _Storage(local),
      isLoggedIn: (_) => loggedIn,
      remote: (t) async => theirs[t.mangaId],
      send: (kind, track) async {
        if (failSend) throw StateError('offline');
        sent.add((kind, track));
      },
    );
  }

  test('a queued chapter is kept on disk and only a higher one replaces it', () async {
    await queue.add(TrackKind.manga, 1, TrackerId.aniList.id, 12);
    await queue.add(TrackKind.manga, 1, TrackerId.aniList.id, 8);
    expect(queue.items.single.chapter, 12);
    await queue.add(TrackKind.manga, 1, TrackerId.aniList.id, 14);
    // A new queue object over the same store sees it: it is persisted, not in memory.
    expect(PendingTrackUpdates(store).items.single.chapter, 14);
  });

  test('a retry sends the queued chapter and empties the queue', () async {
    await queue.add(TrackKind.manga, 1, TrackerId.aniList.id, 12);
    final sent = <(TrackKind, TrackRecord)>[];
    final result = await run(local: [_track(1, 12)], theirs: {1: _track(1, 10)}, sent: sent);
    expect(result.sent, 1);
    expect(sent.single.$2.lastChapterRead, 12);
    expect(queue.isEmpty, isTrue);
  });

  test('never sends a progress lower than the tracker already has', () async {
    await queue.add(TrackKind.manga, 1, TrackerId.aniList.id, 9);
    final sent = <(TrackKind, TrackRecord)>[];
    final result = await run(local: [_track(1, 9)], theirs: {1: _track(1, 20)}, sent: sent);
    expect(sent, isEmpty);
    expect(result.dropped, 1);
    expect(queue.isEmpty, isTrue);
  });

  test('a failed send stays queued and counts a failed run; four failed runs give up', () async {
    await queue.add(TrackKind.manga, 1, TrackerId.aniList.id, 12);
    for (var i = 1; i <= PendingTrackUpdates.maxAttempts; i++) {
      expect(queue.exhausted, isFalse);
      final result = await run(local: [_track(1, 12)], theirs: {1: _track(1, 10)}, sent: [], failSend: true);
      expect(result.failed, 1);
      expect(queue.attempts, i);
    }
    expect(queue.exhausted, isTrue);
    expect(queue.items, hasLength(1));
    // The next failed send starts the count again.
    await queue.add(TrackKind.manga, 1, TrackerId.aniList.id, 13);
    expect(queue.exhausted, isFalse);
  });

  test('a title that is no longer linked is dropped; a logged-out tracker waits', () async {
    await queue.add(TrackKind.manga, 1, TrackerId.aniList.id, 5);
    await queue.add(TrackKind.manga, 2, TrackerId.aniList.id, 5);
    final result = await run(local: [_track(2, 1)], theirs: {2: _track(2, 1)}, sent: [], loggedIn: false);
    expect(result.dropped, 1);
    expect(result.waiting, 1);
    expect(queue.items.single.ownerId, 2);
  });

  test('an entry gone from the tracker\'s list is dropped, not recreated', () async {
    await queue.add(TrackKind.manga, 1, TrackerId.aniList.id, 5);
    final sent = <(TrackKind, TrackRecord)>[];
    final result = await run(local: [_track(1, 1)], theirs: {1: null}, sent: sent);
    expect(result.dropped, 1);
    expect(sent, isEmpty);
  });
}
