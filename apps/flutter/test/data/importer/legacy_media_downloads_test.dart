import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';
import 'package:yorin/data/downloads/media_download_models.dart';
import 'package:yorin/data/importer/android_importer.dart';
import 'package:yorin/data/importer/legacy_media_downloads.dart';
import 'package:yorin/data/importer/legacy_media_export_provider.dart' show translatedSubtitleKey;
import 'package:yorin/data/importer/migration_issue.dart';

const _master = 'https://cdn.example.test/v/master.m3u8';

/// What the fake platform "has in the cache" for one download.
class _Cached {
  _Cached(this.url, this.content, {this.complete = true});
  final String url;
  final String content;
  final bool complete;
}

class _Port implements LegacyDownloadsPort {
  _Port(this.downloads, this.cache);

  final List<LegacyDownload> downloads;
  final Map<String, List<_Cached>> cache;
  final removed = <String>[];
  int? free = 1 << 40;

  @override
  Future<List<LegacyDownload>?> list() async => downloads;

  @override
  Future<List<CachedResource>> export(String id, String outDir) async {
    Directory(outDir).createSync(recursive: true);
    final out = <CachedResource>[];
    for (final (n, c) in (cache[id] ?? const <_Cached>[]).indexed) {
      final file = File(p.join(outDir, '$n'))..writeAsStringSync(c.content);
      out.add(CachedResource(url: c.url, file: file.path, bytes: file.lengthSync(), complete: c.complete));
    }
    return out;
  }

  @override
  Future<void> remove(String id) async => removed.add(id);

  @override
  Future<int?> freeBytes(String path) async => free;
}

class _Sink implements LegacyDownloadSink {
  _Sink(this.root);

  final Directory root;
  final items = <MediaDownloadItem>[];
  bool accept = true;

  @override
  Directory folderOf(String itemId) => Directory(p.join(root.path, itemId));

  @override
  MediaDownloadItem? itemForEpisode(int episodeId) => items.where((i) => i.episodeId == episodeId).lastOrNull;

  @override
  Future<bool> adopt(MediaDownloadItem item) async {
    if (!accept) return false;
    items.add(item);
    return true;
  }
}

String _info({int episodeId = 10, String container = 'mp4', List<Map<String, Object?>> subtitles = const []}) => jsonEncode({
  'mediaId': 1,
  'episodeId': episodeId,
  'title': 'The Show',
  'kind': 1,
  'episodeNumber': 5.0,
  'season': 2.0,
  'episodeName': 'The Fifth',
  'label': 'Server A',
  'quality': '720p',
  'streamKind': 'sub',
  'container': container,
  'headers': {'Referer': 'https://cdn.example.test/'},
  'subtitles': subtitles,
  'addedAt': 1700000000000,
});

void main() {
  late Directory root;
  late AndroidImportPaths paths;
  late Database library;
  late _Sink sink;
  late Directory external;

  setUp(() {
    root = Directory.systemTemp.createTempSync('legacy_media_downloads');
    paths = AndroidImportPaths.fromSupportDirectory(p.join(root.path, 'app.yorin', 'files'), packageName: 'app.yorin');
    for (final d in [paths.supportDir, paths.databasesDir, paths.sharedPrefsDir]) {
      Directory(d).createSync(recursive: true);
    }
    external = Directory(p.join(root.path, 'sdcard', 'media-downloads'))..createSync(recursive: true);
    final old = sqlite3.open(paths.legacyDb(AndroidImportPaths.mediaDb));
    old.execute('CREATE TABLE media(id INTEGER PRIMARY KEY, source_id INTEGER, url TEXT, title TEXT)');
    old.execute('CREATE TABLE media_episode(id INTEGER PRIMARY KEY, media_id INTEGER, url TEXT, name TEXT, episode_number REAL)');
    old.execute("INSERT INTO media VALUES (1, 500, '/show', 'The Show')");
    old.execute("INSERT INTO media_episode VALUES (10, 1, '/e/5', 'The Fifth', 5), (11, 1, '/e/6', 'The Sixth', 6), (12, 1, '/e/9', 'Gone', 9)");
    old.close();
    library = sqlite3.openInMemory();
    library.execute('CREATE TABLE media(_id INTEGER PRIMARY KEY, source_id INTEGER, url TEXT, title TEXT, kind INTEGER, thumbnail_url TEXT)');
    library.execute(
      'CREATE TABLE media_episode(_id INTEGER PRIMARY KEY, media_id INTEGER, url TEXT, name TEXT, episode_number REAL, season_number REAL)',
    );
    library.execute("INSERT INTO media VALUES (77, 500, '/show', 'The Show', 1, 'https://img.example.test/c.jpg')");
    library.execute("INSERT INTO media_episode VALUES (710, 77, '/e/5', 'The Fifth', 5, 2), (711, 77, '/e/6', 'The Sixth', 6, 2)");
    sink = _Sink(Directory(p.join(paths.supportDir, 'MediaDownloads'))..createSync(recursive: true));
  });
  tearDown(() {
    library.close();
    root.deleteSync(recursive: true);
  });

  LegacyDownload download(String id, {int state = 3, String uri = 'https://cdn.example.test/v/video.mp4', String? info, int bytes = 100, String? mime}) =>
      LegacyDownload(id: id, uri: uri, state: state, mimeType: mime, bytes: bytes, info: LegacyDownloadInfo.parse(info ?? _info()));

  LegacyMediaDownloadExporter exporter(_Port port) => LegacyMediaDownloadExporter(
    port: port,
    paths: paths,
    ids: LegacyDownloadIds(paths: paths, library: library),
    sink: sink,
    keyHash: translatedSubtitleKey,
    externalDownloadsRoot: external.path,
    now: () => DateTime.fromMillisecondsSinceEpoch(1800000000000),
  );

  test('a single file: moved to video.mp4, subtitles beside it, the new ids, the old copy removed after the item is saved', () async {
    final subs = Directory(p.join(external.path, 'subtitles', '10'))..createSync(recursive: true);
    File(p.join(subs.path, '0.vtt')).writeAsStringSync('WEBVTT');
    final translated = Directory(p.join(paths.supportDir, 'translated_subtitles', translatedSubtitleKey(10)))..createSync(recursive: true);
    File(p.join(translated.path, 'fr.srt')).writeAsStringSync('1\n00:00:01,000 --> 00:00:02,000\nBonjour\n');
    final info = _info(subtitles: [
      {'path': p.join(subs.path, '0.vtt'), 'label': 'English', 'lang': 'en'},
      {'path': p.join(subs.path, 'gone.vtt'), 'label': 'Missing', 'lang': 'de'},
    ]);
    final port = _Port([download('media-episode-10-1700000000000', info: info)], {
      'media-episode-10-1700000000000': [_Cached('https://cdn.example.test/v/video.mp4', 'VIDEO-BYTES')],
    });

    final result = await exporter(port).run();

    expect(result.converted, 1);
    expect(result.lost, isEmpty);
    final item = sink.items.single;
    expect((item.episodeId, item.mediaId, item.sourceId), (710, 77, 500));
    expect(item.id, 'media-episode-710-1700000000000');
    expect(item.phase, MediaDownloadPhase.downloaded);
    expect(item.mediaTitle, 'The Show');
    expect(item.episodeTitle, 'S2 E5 · The Fifth');
    expect((item.season, item.category, item.quality, item.streamLabel), (2, 'sub', '720p', 'Server A'));
    expect(item.headers, {'Referer': 'https://cdn.example.test/'});
    expect(item.entryPath, 'video.mp4');
    expect(item.isComplete, isTrue);
    final folder = sink.folderOf(item.id);
    expect(File(p.join(folder.path, 'video.mp4')).readAsStringSync(), 'VIDEO-BYTES');
    expect(File(p.join(folder.path, 'subs', '0.vtt')).readAsStringSync(), 'WEBVTT');
    expect(item.subtitles.single.label, 'English');
    expect(File(p.join(folder.path, 'video.fr.translated.srt')).readAsStringSync(), contains('Bonjour'));
    expect(Directory('${folder.path}.partial').existsSync(), isFalse);
    expect(port.removed, ['media-episode-10-1700000000000']);
    expect(Directory(subs.path).existsSync(), isFalse, reason: 'the old subtitle folder goes with the old copy');
    expect(result.untranslated, isEmpty);
  });

  test('an HLS master: the kept variant and its audio become local playlists, every segment and key is in place', () async {
    const master = '#EXTM3U\n'
        '#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="aud",NAME="English",LANGUAGE="en",URI="audio/en.m3u8"\n'
        '#EXT-X-STREAM-INF:BANDWIDTH=2000000,RESOLUTION=1280x720,AUDIO="aud"\n720/index.m3u8\n'
        '#EXT-X-STREAM-INF:BANDWIDTH=800000,RESOLUTION=640x360,AUDIO="aud"\n360/index.m3u8\n';
    String media(String prefix) => '#EXTM3U\n#EXT-X-VERSION:3\n#EXT-X-TARGETDURATION:10\n'
        '#EXT-X-KEY:METHOD=AES-128,URI="key.bin"\n#EXTINF:10,\n${prefix}0.ts\n#EXTINF:10,\n${prefix}1.ts\n#EXT-X-ENDLIST\n';
    final port = _Port([download('d1', uri: _master, mime: 'application/x-mpegURL', info: _info(container: 'hls'))], {
      'd1': [
        _Cached(_master, master),
        _Cached('https://cdn.example.test/v/720/index.m3u8', media('s')),
        _Cached('https://cdn.example.test/v/720/key.bin', 'KEY'),
        _Cached('https://cdn.example.test/v/720/s0.ts', 'S0'),
        _Cached('https://cdn.example.test/v/720/s1.ts', 'S1'),
        _Cached('https://cdn.example.test/v/audio/en.m3u8', media('a')),
        _Cached('https://cdn.example.test/v/audio/key.bin', 'AKEY'),
        _Cached('https://cdn.example.test/v/audio/a0.ts', 'A0'),
        _Cached('https://cdn.example.test/v/audio/a1.ts', 'A1'),
      ],
    });

    final result = await exporter(port).run();

    expect(result.converted, 1, reason: '${result.lost}');
    final item = sink.items.single;
    final folder = sink.folderOf(item.id).path;
    expect(item.entryPath, 'index.m3u8');
    expect(item.container?.name, 'hls');
    String read(String path) => File(p.join(folder, path)).readAsStringSync();
    expect(read('index.m3u8'), allOf(contains('a0/index.m3u8'), contains('v/index.m3u8'), isNot(contains('360'))));
    expect(read('v/index.m3u8'), allOf(contains('URI="0.bin"'), contains('1.ts'), contains('2.ts')));
    expect(read('v/0.bin'), 'KEY');
    expect(read('v/1.ts'), 'S0');
    expect(read('v/2.ts'), 'S1');
    expect(read('a0/1.ts'), 'A0');
    expect(item.resources.every((r) => item.done.contains(r.path)), isTrue);
    expect(port.removed, ['d1']);
  });

  test('an HLS media playlist on its own', () async {
    const url = 'https://cdn.example.test/v/index.m3u8';
    final port = _Port([download('d2', uri: url, mime: 'application/x-mpegURL', info: _info(container: 'hls'))], {
      'd2': [
        _Cached(url, '#EXTM3U\n#EXT-X-TARGETDURATION:10\n#EXTINF:10,\ns0.ts\n#EXT-X-ENDLIST\n'),
        _Cached('https://cdn.example.test/v/s0.ts', 'S0'),
      ],
    });
    await exporter(port).run();
    final folder = sink.folderOf(sink.items.single.id).path;
    expect(File(p.join(folder, 'index.m3u8')).readAsStringSync(), contains('0.ts'));
    expect(File(p.join(folder, '0.ts')).readAsStringSync(), 'S0');
  });

  test('a segment the cache lost: named, nothing half placed, the old copy kept', () async {
    const url = 'https://cdn.example.test/v/index.m3u8';
    final port = _Port([download('d3', uri: url, mime: 'application/x-mpegURL', info: _info(container: 'hls'))], {
      'd3': [
        _Cached(url, '#EXTM3U\n#EXT-X-TARGETDURATION:10\n#EXTINF:10,\ns0.ts\n#EXTINF:10,\ns1.ts\n#EXT-X-ENDLIST\n'),
        _Cached('https://cdn.example.test/v/s0.ts', 'S0'),
        _Cached('https://cdn.example.test/v/s1.ts', 'S', complete: false),
      ],
    });
    final result = await exporter(port).run();
    expect(result.converted, 0);
    expect(result.lost, ['The Show · S2 E5 · The Fifth']);
    expect(sink.items, isEmpty);
    expect(port.removed, isEmpty);
    expect(sink.root.listSync(), isEmpty);
    expect(Directory(p.join(paths.supportDir, 'legacy-media-export')).existsSync(), isFalse);
  });

  test('a half-written single file is lost, not placed', () async {
    final port = _Port([download('d4')], {
      'd4': [_Cached('https://cdn.example.test/v/video.mp4', 'PART', complete: false)],
    });
    final result = await exporter(port).run();
    expect(result.lost, hasLength(1));
    expect(port.removed, isEmpty);
    expect(sink.items, isEmpty);
  });

  test('downloads of titles that did not come across, ones that never finished and ones without data are all named', () async {
    final port = _Port([
      download('gone', info: _info(episodeId: 12)),
      download('running', state: 2, info: _info(episodeId: 11)),
      LegacyDownload(id: 'unreadable', uri: 'https://x.example.test/v.mp4', state: 3),
    ], {});
    final result = await exporter(port).run();
    expect(result.lost, ['The Show · S2 E5 · The Fifth', 'unreadable']);
    expect(result.unfinished, ['The Show · S2 E5 · The Fifth']);
    expect(port.removed, isEmpty);
    final issues = legacyExportIssues(result);
    expect(issues.map((i) => i.area), everyElement(MigrationArea.downloads));
    expect(issues, hasLength(2));
  });

  test('not enough space: left for the next start, nothing touched, not settled', () async {
    final port = _Port([download('d5', bytes: 500 * 1024 * 1024)], {'d5': [_Cached('https://cdn.example.test/v/video.mp4', 'V')]})..free = 100 * 1024 * 1024;
    final result = await exporter(port).run();
    expect(result.waiting, hasLength(1));
    expect(result.settled, isFalse);
    expect(port.removed, isEmpty);
    expect(sink.items, isEmpty);
    expect(legacyExportIssues(result).single.message, isNotEmpty);
  });

  test('when the queue cannot save the item the old copy stays and the new files are cleared', () async {
    final port = _Port([download('d6')], {'d6': [_Cached('https://cdn.example.test/v/video.mp4', 'V')]});
    sink.accept = false;
    final result = await exporter(port).run();
    expect(result.lost, hasLength(1));
    expect(port.removed, isEmpty);
    expect(sink.root.listSync(), isEmpty);
  });

  test('a run that stopped before deleting the old copy finishes the job without converting twice', () async {
    final port = _Port([download('d7')], {'d7': [_Cached('https://cdn.example.test/v/video.mp4', 'V')]});
    await exporter(port).run();
    expect(port.removed, ['d7']);
    final again = _Port([download('d7')], {'d7': [_Cached('https://cdn.example.test/v/video.mp4', 'V')]});
    final result = await exporter(again).run();
    expect(sink.items, hasLength(1));
    expect(again.removed, ['d7']);
    expect(result.lost, isEmpty);
  });

  test('saved subtitle translations of an episode with no download are named', () async {
    Directory(p.join(paths.supportDir, 'translated_subtitles', translatedSubtitleKey(11))).createSync(recursive: true);
    Directory(p.join(paths.supportDir, 'translated_subtitles', translatedSubtitleKey(999))).createSync(recursive: true);
    final port = _Port([download('d8')], {'d8': [_Cached('https://cdn.example.test/v/video.mp4', 'V')]});
    final result = await exporter(port).run();
    expect(result.untranslated, ['The Show · E6 · The Sixth']);
    expect(legacyExportIssues(result).where((i) => i.area == MigrationArea.translation), hasLength(1));
  });

  test('the translated-subtitle folder name is the SHA-256 of the id, cut to 24 hex characters', () {
    expect(translatedSubtitleKey(10), '4a44dc15364204a80fe80e90');
  });

  test('a run replaces its own earlier issues and keeps the others', () {
    const mine = MigrationIssue('old', area: MigrationArea.downloads, detail: LegacyMediaDownloadExporter.issueTag);
    const other = MigrationIssue('theirs', area: MigrationArea.sources);
    const fresh = MigrationIssue('new', area: MigrationArea.downloads, detail: LegacyMediaDownloadExporter.issueTag);
    expect(replaceExportIssues([other, mine], [fresh]).map((i) => i.message), ['theirs', 'new']);
  });

  test('the download info is read from the request data, and an unreadable one is null', () {
    final info = LegacyDownloadInfo.parse(_info(container: 'hls'))!;
    expect((info.episodeId, info.container, info.headers['Referer']), (10, 'hls', 'https://cdn.example.test/'));
    expect(info.displayName, 'The Show · S2 E5 · The Fifth');
    expect(LegacyDownloadInfo.parse('nope'), isNull);
    expect(LegacyDownloadInfo.parse(null), isNull);
  });
}
