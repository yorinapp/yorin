import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/features/media_providers/core/stremio_streams.dart';
import 'package:yorin/features/media_sources/stream_lookup.dart';

StreamProviderJob job(String id, Future<StremioStreamResult> Function(Future<void>) run, {bool plugin = false}) =>
    StreamProviderJob(id: id, name: 'Name $id', isPlugin: plugin, run: run);

void main() {
  setUp(StreamLookup.forgetAnswers);

  test('every provider answers and the lookup finishes', () async {
    final lookup = StreamLookup(
      key: 'a',
      jobs: [job('1', (_) async => StremioStreamResult()), job('2', (_) async => StremioStreamResult())],
    );
    expect(lookup.isFinished, isFalse);
    lookup.start();
    await lookup.finished();
    expect(lookup.isFinished, isTrue);
    expect(lookup.pendingLine, isNull);
    expect(lookup.failures, isEmpty);
    lookup.dispose();
  });

  test('a provider that throws is a failure with its text, and Retry asks it again', () async {
    var calls = 0;
    final lookup = StreamLookup(
      key: 'b',
      jobs: [
        job('1', (_) async {
          calls++;
          if (calls == 1) throw Exception('boom');
          return StremioStreamResult();
        }),
      ],
    );
    lookup.start();
    await lookup.finished();
    expect(lookup.failures.single.state.phase, LookupPhase.failed);
    expect(lookup.failures.single.state.why, 'boom');
    lookup.retry('1');
    expect(lookup.rows.single.state.isSearching, isTrue);
    await lookup.finished();
    expect(lookup.failures, isEmpty);
    expect(calls, 2);
    lookup.dispose();
  });

  test('a provider past the timeout shows as timed out and is told to stop', () async {
    var stopped = false;
    final lookup = StreamLookup(
      key: 'c',
      timeout: const Duration(milliseconds: 50),
      jobs: [
        job('1', (cancelled) async {
          await cancelled;
          stopped = true;
          throw const StreamLookupCancelled();
        }),
      ],
    );
    lookup.start();
    await lookup.finished();
    expect(lookup.rows.single.state.phase, LookupPhase.timedOut);
    expect(stopped, isTrue);
    lookup.dispose();
  });

  test('answers are remembered under the key', () async {
    var calls = 0;
    StreamProviderJob counting() => job('1', (_) async {
      calls++;
      return StremioStreamResult();
    });
    final first = StreamLookup(key: 'd', jobs: [counting()]);
    first.start();
    await first.finished();
    final second = StreamLookup(key: 'd', jobs: [counting()]);
    second.start();
    expect(second.isFinished, isTrue);
    expect(calls, 1);
    first.dispose();
    second.dispose();
  });

  test('pendingLine names the first three and counts the rest', () async {
    final gate = Completer<StremioStreamResult>();
    final lookup = StreamLookup(
      key: 'e',
      jobs: [for (var i = 1; i <= 5; i++) job('$i', (_) => gate.future)],
    );
    lookup.start();
    expect(lookup.pendingLine, 'Still searching: Name 1, Name 2, Name 3 and 2 more');
    gate.complete(StremioStreamResult());
    await lookup.finished();
    lookup.dispose();
  });

  test('shared lookups are reused while fresh', () async {
    var made = 0;
    Future<List<StreamProviderJob>> jobs() async {
      made++;
      return [job('1', (_) async => StremioStreamResult())];
    }

    final a = await StreamLookup.shared(key: 'f', jobs: jobs);
    final b = await StreamLookup.shared(key: 'f', jobs: jobs);
    expect(identical(a, b), isTrue);
    expect(made, 1);
  });
}
