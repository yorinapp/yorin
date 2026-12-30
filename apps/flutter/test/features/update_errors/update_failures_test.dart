import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/features/update_errors/update_failures.dart';

UpdateFailure failure(UpdateFailureKind kind, int id, {UpdateFailureReason reason = UpdateFailureReason.other}) =>
    UpdateFailure(kind: kind, titleId: id, title: 'T$id', sourceId: 7, sourceName: 'Src', reason: reason);

void main() {
  group('reasons (iOS UpdateFailuresTests)', () {
    test('by error type', () {
      expect(UpdateFailureReason.classify(TimeoutException('slow')), UpdateFailureReason.sourceNoResponse);
      expect(UpdateFailureReason.classify(const SocketException('no route')), UpdateFailureReason.network);
      expect(UpdateFailureReason.classify(const UpdateSourceMissing()), UpdateFailureReason.sourceMissing);
    });

    test('by the status or phrase in the message', () {
      UpdateFailureReason of(String m) => UpdateFailureReason.classifyMessage(m);
      expect(of('HTTP 404 from example.org'), UpdateFailureReason.notFound);
      expect(of('http 410'), UpdateFailureReason.notFound);
      expect(of('HTTP 503 from host'), UpdateFailureReason.sourceNoResponse);
      expect(of('HTTP 429'), UpdateFailureReason.sourceNoResponse);
      expect(of('HTTP 403 forbidden'), UpdateFailureReason.other);
      expect(of('The request timed out'), UpdateFailureReason.sourceNoResponse);
      expect(of('You appear to be offline'), UpdateFailureReason.network);
      expect(of('extension not installed'), UpdateFailureReason.sourceMissing);
      expect(of('Series no longer available'), UpdateFailureReason.notFound);
      expect(of('something odd'), UpdateFailureReason.other);
    });

    test('only a title the source no longer has offers Migrate', () {
      expect([for (final r in UpdateFailureReason.values) if (r.offersMigrate) r], [UpdateFailureReason.notFound]);
    });

    test('the message is kept only for other', () {
      final other = UpdateFailure.fromError(
        kind: UpdateFailureKind.manga,
        titleId: 1,
        title: 'A',
        sourceId: 2,
        sourceName: 'S',
        error: Exception('Bad chapter list'),
      );
      expect(other.reason, UpdateFailureReason.other);
      expect(other.message, 'Bad chapter list');
      final timeout = UpdateFailure.fromError(
        kind: UpdateFailureKind.manga,
        titleId: 1,
        title: 'A',
        sourceId: 2,
        sourceName: 'S',
        error: TimeoutException('x'),
      );
      expect(timeout.message, isNull);
    });
  });

  group('the log', () {
    const manga = UpdateFailureKind.manga;
    const media = UpdateFailureKind.media;
    const novel = UpdateFailureKind.novel;

    test('a finished run replaces its libraries only, a title listed twice keeps its last entry', () {
      final log = UpdateFailureLog(finishedAt: 1, failures: [failure(manga, 1), failure(media, 2)]);
      final next = log.finished(
        {manga},
        [failure(manga, 3), failure(manga, 3, reason: UpdateFailureReason.network)],
        at: 9,
      );
      expect(next.finishedAt, 9);
      expect(next.failures.map((f) => f.id), ['media-2', 'manga-3']);
      expect(next.failures.last.reason, UpdateFailureReason.network);
    });

    test('starting clears the libraries, resolving removes titles, replacing swaps or appends', () {
      final log = UpdateFailureLog(finishedAt: 5, failures: [failure(manga, 1), failure(novel, 2), failure(media, 3)]);
      expect(log.starting({manga, novel}).failures.map((f) => f.id), ['media-3']);
      expect(log.starting({manga}).finishedAt, 5);
      expect(log.resolving({'novel-2'}).failures.map((f) => f.id), ['manga-1', 'media-3']);
      final swapped = log.replacing(failure(novel, 2, reason: UpdateFailureReason.notFound));
      expect(swapped.failures.map((f) => f.reason).toList()[1], UpdateFailureReason.notFound);
      expect(log.replacing(failure(novel, 9)).count, 4);
      expect(log.failuresOf(media), hasLength(1));
    });

    test('JSON round trip, and a broken text is an empty log', () {
      final log = UpdateFailureLog(
        finishedAt: 42,
        failures: [
          UpdateFailure(
            kind: media,
            titleId: 4,
            title: 'Frieren',
            coverUrl: 'https://x/c.jpg',
            sourceId: 8,
            sourceName: 'AniList',
            reason: UpdateFailureReason.other,
            message: 'boom',
          ),
        ],
      );
      expect(UpdateFailureLog.decode(log.encode()), log);
      expect(UpdateFailureLog.decode('not json'), const UpdateFailureLog());
      expect(UpdateFailureLog.decode(''), const UpdateFailureLog());
    });
  });
}
