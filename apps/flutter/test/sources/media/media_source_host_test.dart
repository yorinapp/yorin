import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/domain/media/media_models.dart';
import 'package:yorin/sources/js/js_engine.dart';
import 'package:yorin/sources/media/media_errors.dart';
import 'package:yorin/sources/media/media_json.dart';

import 'media_test_support.dart';

const _rewrite = {'https://old.media.example.test': 'https://media.example.test'};

List<Object?> _arguments(String call, List<Object?> given) {
  Object? arg(int i, Object? fallback) => i < given.length ? given[i] : fallback;
  return switch (call) {
    'search' => [arg(0, ''), arg(1, 1), arg(2, <String, Object?>{})],
    'getHome' => [arg(0, <String, Object?>{})],
    'getHomePage' => [arg(0, ''), arg(1, 2), arg(2, <String, Object?>{})],
    'getDetail' || 'getEpisodes' || 'getVideoSources' => [arg(0, ''), arg(1, <String, Object?>{})],
    _ => given,
  };
}

void main() {
  final engines = FlutterJsEngines();

  group('tests.json cases', () {
    final tests = jsonDecode(File('$mediaFixtures/testmedia/tests.json').readAsStringSync()) as Map<String, Object?>;
    for (final c in (tests['media']! as List).cast<Map<String, Object?>>()) {
      test('${c['name']}', () async {
        final transport = FixtureMediaTransport('testmedia', rewrite: _rewrite);
        final host = testMediaHost(engines, transport, settings: (c['settings'] as Map?)?.cast<String, Object?>() ?? const {});
        addTearDown(host.dispose);
        final call = c['call']! as String;
        final expected = c['expect']! as Map<String, Object?>;
        try {
          final result = await host.invoke(call, _arguments(call, (c['args'] as List?) ?? const []));
          expect(expected['error'], isNull, reason: 'expected an error, got $result');
          final list = result is List ? result : (jsonObject(result)?['episodes'] as List?);
          if (expected['minResults'] case final int min) expect((result! as List).length, greaterThanOrEqualTo(min));
          if (expected['count'] case final int count) expect(list?.length, count);
          if (expected['firstTitleMatches'] case final String pattern) {
            expect(jsonString(jsonObject((result! as List).first)?['title']), matches(RegExp(pattern)));
          }
          if (expected['titleMatches'] case final String pattern) {
            expect(jsonString(jsonObject(result)?['title']), matches(RegExp(pattern)));
          }
          if (expected['malId'] case final int malId) expect(jsonObject(result)?['malId'], malId);
          if (expected['hasEpisodes'] == true) expect(list, isNotEmpty);
          if (expected['monotonic'] == true) {
            final numbers = [for (final e in list!) (jsonObject(e)?['number'] as num).toDouble()];
            for (var i = 1; i < numbers.length; i++) {
              expect(numbers[i], greaterThan(numbers[i - 1]));
            }
          }
          if (expected['paths'] case final Map<String, Object?> paths) {
            for (final MapEntry(:key, :value) in paths.entries) {
              expect('${jsonAtPath(result, key)}', '$value', reason: key);
            }
          }
          expect(transport.unmatched, isEmpty);
        } on MediaSourceException catch (e) {
          final pattern = expected['error'] as String?;
          expect(pattern, isNotNull, reason: '$call failed: ${e.message}');
          expect(e.message, matches(RegExp(pattern!, caseSensitive: false)));
        }
      });
    }
  });

  test('describes the source, both formats', () {
    final host = testMediaHost(engines, FixtureMediaTransport('testmedia', rewrite: _rewrite));
    addTearDown(host.dispose);
    expect(host.description.format, 'sdk');
    expect(host.description.info.name, 'Test Media');
    expect(host.description.methods, contains('getVideoSources'));
    expect(host.description.settings.map((s) => s.key), contains('baseUrl'));
    final zangetsu = testMediaHost(engines, FixtureMediaTransport('testmedia', rewrite: _rewrite), script: 'zangetsu-testmedia.js');
    addTearDown(zangetsu.dispose);
    expect(zangetsu.description.format, 'zangetsu');
  });

  test('search, detail and episodes through the typed API', () async {
    final transport = FixtureMediaTransport('testmedia', rewrite: _rewrite);
    final host = testMediaHost(engines, transport);
    addTearDown(host.dispose);
    final items = await host.search('test show');
    expect(items.map((i) => i.title), ['Test Show 1', 'Test Show 2']);
    final detail = await host.getDetail('test-show-1');
    expect(detail.malId, 12345);
    expect(detail.episodes.length, 3);
    expect(detail.episodes.first.url, 'testmedia://sub/101/1');
    final episodes = await host.getEpisodes('test-show-1');
    expect(episodes.map((e) => e.number), [1, 2, 3]);
    expect(transport.requests.every((r) => r.sourceId == 'testmedia'), isTrue);
    expect(transport.requests.every((r) => r.timeoutMs > 0 && r.timeoutMs <= 60000), isTrue);
  });

  test('video sources map to MediaStreams, with the AES bridge', () async {
    final host = testMediaHost(engines, FixtureMediaTransport('testmedia', rewrite: _rewrite));
    addTearDown(host.dispose);
    final streams = await host.getVideoSources('testmedia://sub/101/1');
    expect(streams.map((s) => s.quality), ['auto', '1080p', '720p', '720p']);
    expect(streams.first.container, StreamContainer.hls);
    expect(streams.first.kind, StreamKind.sub);
    expect(streams.first.headers['Referer'], 'https://media.example.test/');
    expect(streams.first.subtitles.any((s) => s.lang == 'en' && s.format == 'vtt'), isTrue);
    expect(streams.last.container, StreamContainer.mp4);
    expect(streams.last.url, contains('6bc1bee22e409f96e93d7e117393172a'));
  });

  test('a bad episode is a source error', () async {
    final host = testMediaHost(engines, FixtureMediaTransport('testmedia', rewrite: _rewrite));
    addTearDown(host.dispose);
    expect(
      host.getVideoSources('testmedia://sub/abc/1'),
      throwsA(isA<MediaSourceException>().having((e) => e.message, 'message', contains('no episode id'))),
    );
  });
}
