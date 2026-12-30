// TorBoxClient: link cache, in-flight dedupe, torrent ids (`docs/streaming-reliability.md`, TorBox).
import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/domain/media/media_http.dart';
import 'package:yorin/features/media_providers/core/torbox.dart';

const _hash = '0123456789abcdef0123456789abcdef01234567';

/// Answers by URL path and counts every call.
class _FakeHttp extends MediaHttp {
  final calls = <String>[];
  Completer<void>? gate;
  int downloads = 0;
  bool filesListed = true;

  int count(String part) => calls.where((c) => c.contains(part)).length;

  @override
  Future<MediaHttpResponse> get(String url, {Map<String, String> headers = const {}}) => send(MediaHttpMethod.get, url, headers: headers);

  @override
  Future<MediaHttpResponse> send(MediaHttpMethod method, String url, {Map<String, String> headers = const {}, Uint8List? body}) async {
    calls.add(url);
    String ok(Object? data) => jsonEncode({'success': true, 'data': data});
    Map<String, Object?> torrent({bool files = true}) => {
      'id': 7,
      'hash': _hash,
      'files': files
          ? [
              {'id': 0, 'name': 'Show.S01E01.mkv', 'size': 100},
              {'id': 1, 'name': 'Show.S01E02.mkv', 'size': 100},
            ]
          : [],
    };
    if (url.contains('/requestdl')) {
      if (gate != null) await gate!.future;
      downloads++;
      return MediaHttpResponse.text(200, ok('https://example.org/dl/$downloads'));
    }
    if (url.contains('mylist?id=')) return MediaHttpResponse.text(200, ok(torrent(files: filesListed)));
    if (url.contains('/mylist')) return MediaHttpResponse.text(200, ok([torrent(files: filesListed)]));
    return MediaHttpResponse.text(404, '{}');
  }
}

void main() {
  late _FakeHttp http;
  late DateTime clock;
  late TorBoxClient client;

  setUp(() {
    http = _FakeHttp();
    clock = DateTime.utc(2027, 1, 1);
    client = TorBoxClient(http: http, key: 'k', now: () => clock, filesWait: Duration.zero);
  });

  test('a link is reused within 15 minutes and fetched again after', () async {
    final first = await client.link(hash: _hash, fileIdx: 0);
    clock = clock.add(const Duration(minutes: 14));
    expect(await client.link(hash: _hash.toUpperCase(), fileIdx: 0), first);
    expect(http.count('/requestdl'), 1);
    clock = clock.add(const Duration(minutes: 2));
    expect(await client.link(hash: _hash, fileIdx: 0), isNot(first));
    expect(http.count('/requestdl'), 2);
  });

  test('another file of the same torrent is its own link', () async {
    await client.link(hash: _hash, episode: (1, 1));
    await client.link(hash: _hash, episode: (1, 2));
    expect(http.count('/requestdl'), 2);
  });

  test('two links asked at once share one fetch, and a failure is not kept', () async {
    http.gate = Completer<void>();
    final a = client.link(hash: _hash, fileIdx: 0);
    final b = client.link(hash: _hash, fileIdx: 0);
    http.gate!.complete();
    expect(await a, await b);
    expect(http.count('/requestdl'), 1);
    expect(http.count('/mylist'), 1);

    final failing = TorBoxClient(http: _FailingHttp(), key: 'k', now: () => clock);
    await expectLater(failing.link(hash: _hash, fileIdx: 0), throwsA(isA<TorBoxNetwork>()));
    await expectLater(failing.link(hash: _hash, fileIdx: 0), throwsA(isA<TorBoxNetwork>()));
  });

  test('a torrent whose id is known is read by id, not by the list', () async {
    http.filesListed = false;
    await expectLater(client.ensure(_hash), throwsA(isA<TorBoxNoVideo>()));
    expect(http.count('/mylist?id='), 3);
    final lists = http.calls.where((c) => c.endsWith('/mylist')).length;
    expect(lists, 1);
    http.filesListed = true;
    final torrent = await client.ensure(_hash);
    expect(torrent.files, hasLength(2));
    expect(http.calls.where((c) => c.endsWith('/mylist')).length, 1);
  });

  test('a filename or episode that matches nothing is TorBoxNoVideo', () async {
    await expectLater(client.link(hash: _hash, filename: 'Other.Show.mkv'), throwsA(isA<TorBoxNoVideo>()));
    await expectLater(client.link(hash: _hash, episode: (3, 9)), throwsA(isA<TorBoxNoVideo>()));
    expect(http.count('/requestdl'), 0);
  });
}

class _FailingHttp extends MediaHttp {
  @override
  Future<MediaHttpResponse> get(String url, {Map<String, String> headers = const {}}) => throw const MediaHttpException('down');
}
