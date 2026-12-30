import 'dart:convert';
import 'dart:io';

import 'package:yorin/sources/js/js_engine.dart';
import 'package:yorin/sources/novel/novel_js_context.dart';
import 'package:yorin/sources/novel/novel_plugin.dart';
import 'package:yorin/sources/novel/novel_storage.dart';
import 'package:yorin/sources/novel/novel_transport.dart';

const novelFixtures = '../../contracts/fixtures/novels';
const exampleDir = '$novelFixtures/plugins/example';

NovelScripts bundledScripts() {
  String read(String name) => File('lib/sources/novel/resources/$name').readAsStringSync();
  return NovelScripts(prelude: read('prelude.js'), vendor: read('vendor.js'), runtime: read('runtime.js'));
}

Map<String, Object?> exampleJson(String name) =>
    jsonDecode(File('$exampleDir/$name').readAsStringSync()) as Map<String, Object?>;

String pluginSource(String name) => File('$exampleDir/$name').readAsStringSync();

/// Replays `http.json`-style recordings: method, url and (when recorded with a body file) the body must match; a
/// repeated request gets the next recording of the same key.
class FixtureNovelTransport implements NovelHttpTransport {
  FixtureNovelTransport({String file = 'http.json'}) {
    for (final item in (exampleJson(file)['recordings']! as List).cast<Map<String, Object?>>()) {
      final bodyFile = item['bodyFile'] as String?;
      _recordings.add((
        method: (item['method'] as String?) ?? 'GET',
        url: item['url']! as String,
        body: bodyFile != null ? item['body'] as String? : null,
        response: NovelHttpResponse(
          status: (item['status'] as int?) ?? 200,
          url: item['url']! as String,
          headers: ((item['headers'] as Map?) ?? const {}).cast<String, String>(),
          body: bodyFile != null
              ? File('$exampleDir/$bodyFile').readAsBytesSync()
              : utf8.encode((item['body'] as String?) ?? ''),
        ),
      ));
    }
  }

  final _recordings = <({String method, String url, String? body, NovelHttpResponse response})>[];
  final _served = <String, int>{};
  final requests = <String>[];

  @override
  Future<NovelHttpResponse> send(NovelHttpRequest request) async {
    final body = request.body == null ? null : utf8.decode(request.body!, allowMalformed: true);
    requests.add('${request.method} ${request.url}');
    final matches = _recordings
        .where((r) => r.method == request.method && r.url == request.url && (r.body == null || r.body == body))
        .toList();
    final key = '${request.method} ${request.url} ${body ?? ''}';
    final turn = _served[key] ?? 0;
    _served[key] = turn + 1;
    if (matches.isEmpty) throw const SocketException('cannot find host');
    return matches[turn < matches.length ? turn : matches.length - 1].response;
  }
}

NovelPlugin loadExample(
  JsEngines engines,
  String file, {
  String pluginId = 'example',
  NovelHttpTransport? transport,
  NovelPluginStorage? storage,
}) =>
    NovelPlugin.load(
      engines: engines,
      scripts: bundledScripts(),
      source: pluginSource(file),
      pluginId: pluginId,
      transport: transport ?? FixtureNovelTransport(),
      storage: storage ?? FileNovelPluginStorage.memory(),
    );
