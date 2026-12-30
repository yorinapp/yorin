import 'dart:convert';
import 'dart:io';

import 'package:yorin/sources/js/js_engine.dart';
import 'package:yorin/sources/media/media_js_context.dart';
import 'package:yorin/sources/media/media_source_host.dart';
import 'package:yorin/sources/media/media_transport.dart';

/// The iOS MediaRuntime fixtures, read in place.
const mediaFixtures = '../ios/Packages/MangaKit/Tests/MediaRuntimeTests/Fixtures';

String preludeText() => File('lib/sources/media/resources/media-prelude.js').readAsStringSync();

/// Answers from `<site>/tests.json` routes; unknown URLs are 404 and recorded.
class FixtureMediaTransport implements MediaHttpTransport {
  FixtureMediaTransport(this.site, {this.rewrite = const {}})
      : _routes = ((jsonDecode(File('$mediaFixtures/$site/tests.json').readAsStringSync()) as Map)['routes'] as List)
            .cast<Map<String, Object?>>();

  final String site;
  final Map<String, String> rewrite;
  final List<Map<String, Object?>> _routes;
  final requests = <MediaHttpRequest>[];
  final unmatched = <String>[];

  @override
  Future<MediaHttpExchange> send(MediaHttpRequest request) async {
    requests.add(request);
    var url = request.url.split('#').first;
    for (final MapEntry(key: from, value: to) in rewrite.entries) {
      if (url.startsWith(from)) url = to + url.substring(from.length);
    }
    for (final route in _routes) {
      final target = route['url']! as String;
      final matches = route['match'] == 'prefix' ? url.startsWith(target) : url == target;
      if (!matches) continue;
      return MediaHttpExchange(
        status: (route['status'] as int?) ?? 200,
        statusText: 'OK',
        url: url,
        headers: {
          for (final MapEntry(:key, :value) in ((route['headers'] as Map?) ?? const {}).entries) '$key': '$value',
        },
        body: File('$mediaFixtures/$site/${route['file']}').readAsBytesSync(),
      );
    }
    unmatched.add(url);
    return MediaHttpExchange(status: 404, statusText: 'Not Found', url: url);
  }
}

MediaSourceHost testMediaHost(
  JsEngines engines,
  FixtureMediaTransport transport, {
  String script = 'en.testmedia.js',
  Map<String, Object?> settings = const {},
}) =>
    MediaSourceHost.script(MediaJsContext.load(
      engines: engines,
      prelude: preludeText(),
      script: File('$mediaFixtures/scripts/$script').readAsStringSync(),
      name: 'testmedia',
      sourceId: 'testmedia',
      settings: settings,
      transport: transport,
    ));
