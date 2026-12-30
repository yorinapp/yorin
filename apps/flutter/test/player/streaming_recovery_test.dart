// The player's side of `docs/streaming-reliability.md` (Phase 2): retry before failover, engine switch, link refresh,
// the plain User-Agent retry, the start watchdog by buffer growth, the stall rule, failover order and mirror health only
// on failover.
import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/domain/media/media.dart';
import 'package:yorin/player/playback_session.dart';
import 'package:yorin/player/player_engine.dart';
import 'package:yorin/player/player_model.dart';
import 'package:yorin/player/player_platform.dart';
import 'package:yorin/player/player_settings.dart';
import 'package:yorin/player/stream_headers.dart';

import 'fake_engine.dart';

/// Counts the failures the player records.
class CountingHealth extends MirrorHealth {
  final failures = <String>[];

  @override
  void recordFailure(String url, {DateTime? at}) {
    failures.add(url);
    super.recordFailure(url, at: at);
  }
}

/// A fake engine that can switch engines and rebuild, as the hybrid engine does.
class RecoverableFakeEngine extends FakeEngine implements RecoverableEngine {
  RecoverableFakeEngine({this.canSwitch = true}) : super(startsOnOpen: false);

  bool canSwitch;
  final opens = <String>[];
  var rebuilds = 0;
  var switches = 0;

  @override
  Future<void> open(args) async {
    opens.add(args.url);
    await super.open(args);
  }

  @override
  bool get canSwitchEngine => canSwitch && switches == 0;

  @override
  void useOtherEngineNext() => switches += 1;

  @override
  Future<void> rebuild() async => rebuilds += 1;
}

MediaStream _web(String url, {String label = 'Alpha', String? debrid, bool? cached, Map<String, String> headers = const {}}) =>
    MediaStream(url: url, label: label, quality: '1080p', debrid: debrid, cached: cached, headers: headers);

PlayerModel _model(
  List<MediaStream> streams,
  FakeEngine engine, {
  CountingHealth? health,
  PlayerMediaKind kind = PlayerMediaKind.movie,
  List<WatchSourceInfo> knownSources = const [],
  Future<MediaStream?> Function(PlayerEpisode, MediaStream)? refresh,
  DateTime Function()? now,
}) => PlayerModel(
  session: PlaybackSession(
    title: 'Example',
    kind: kind,
    episodes: const [PlayerEpisode(id: 1, number: 1)],
    startEpisodeId: 1,
    resolve: (_) async => streams,
    knownSources: knownSources,
    refreshStream: refresh,
  ),
  engine: engine,
  settings: PlayerSettings(),
  platform: PlayerPlatform.basic(),
  deps: PlayerDeps(mirrorHealth: health ?? CountingHealth(), fetch: (_, _) async => '#EXTM3U\n'.codeUnits, now: now),
  autoTimers: false,
);

Future<void> _settle() async {
  for (var i = 0; i < 6; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  setUp(StreamUserAgent.plainHosts.clear);

  group('engine error text', () {
    test('reads statuses, network problems and decoder errors', () {
      expect(PlaybackErrorText.classify('HTTP error 403 Forbidden'), (FailureKind.http, 403));
      expect(PlaybackErrorText.classify('Response code: 404'), (FailureKind.http, 404));
      expect(PlaybackErrorText.classify('Server returned 503 Service Unavailable'), (FailureKind.http, 503));
      expect(PlaybackErrorText.classify('tcp: Connection timed out'), (FailureKind.timeout, null));
      expect(PlaybackErrorText.classify('Connection reset by peer'), (FailureKind.reset, null));
      expect(PlaybackErrorText.classify('The Internet connection appears to be offline.'), (FailureKind.network, null));
      expect(PlaybackErrorText.classify('Decoder init failed'), (FailureKind.decoder, null));
      expect(PlaybackErrorText.classify('Cannot Open'), (FailureKind.unsupported, null));
    });
  });

  group('recovery', () {
    test('a transient error retries the same stream twice (the second rebuilds), then fails over', () async {
      final engine = RecoverableFakeEngine(canSwitch: false);
      final health = CountingHealth();
      final model = _model([_web('https://a.example.org/1.mp4'), _web('https://b.example.org/2.mp4', label: 'Beta')], engine,
          health: health);
      await model.start();
      await _settle();
      expect(engine.opens, ['https://a.example.org/1.mp4']);

      engine.emit(engine.state.copyWith(error: 'tcp: Connection timed out'));
      await _settle();
      expect(engine.opens.last, 'https://a.example.org/1.mp4');
      expect(engine.rebuilds, 0);
      expect(health.failures, isEmpty);

      engine.emit(engine.state.copyWith(error: 'tcp: Connection timed out'));
      await _settle();
      expect(engine.opens.length, 3);
      expect(engine.rebuilds, 1);
      expect(health.failures, isEmpty);

      engine.emit(engine.state.copyWith(error: 'tcp: Connection timed out'));
      await _settle();
      expect(engine.opens.last, 'https://b.example.org/2.mp4');
      expect(health.failures, ['https://a.example.org/1.mp4']);
    });

    test('a permanent error while starting switches engine once, then fails over', () async {
      final engine = RecoverableFakeEngine();
      final model = _model([_web('https://a.example.org/v.mp4'), _web('https://b.example.org/2.mp4', label: 'Beta')], engine);
      await model.start();
      await _settle();
      engine.emit(engine.state.copyWith(error: 'Failed to recognize file format.'));
      await _settle();
      expect(engine.switches, 1);
      expect(engine.opens, ['https://a.example.org/v.mp4', 'https://a.example.org/v.mp4']);
      engine.emit(engine.state.copyWith(error: 'Failed to recognize file format.'));
      await _settle();
      expect(engine.switches, 1);
      expect(engine.opens.last, 'https://b.example.org/2.mp4');
    });

    test('a downloaded file gets one engine switch, and no retries or rebuilds', () async {
      final engine = RecoverableFakeEngine();
      final health = CountingHealth();
      final model = _model([MediaStream(url: 'file:///tmp/a.mkv', label: 'Downloaded')], engine, health: health);
      await model.start();
      await _settle();
      expect(engine.opens, ['file:///tmp/a.mkv']);
      engine.emit(engine.state.copyWith(error: 'tcp: Connection timed out'));
      await _settle();
      expect(engine.switches, 1);
      expect(engine.opens, ['file:///tmp/a.mkv', 'file:///tmp/a.mkv']);
      engine.emit(engine.state.copyWith(error: 'tcp: Connection timed out'));
      await _settle();
      expect(engine.switches, 1);
      expect(engine.rebuilds, 0);
      expect(engine.opens.length, 2);
      // A local file never counts against a host.
      expect(health.failures, isEmpty);
    });

    test('a downloaded file that can only use one engine is not opened again', () async {
      final engine = RecoverableFakeEngine(canSwitch: false);
      final model = _model([MediaStream(url: 'file:///tmp/a.mkv', label: 'Downloaded')], engine);
      await model.start();
      await _settle();
      engine.emit(engine.state.copyWith(error: 'tcp: Connection timed out'));
      await _settle();
      expect(engine.opens, ['file:///tmp/a.mkv']);
    });

    test('a 404 fails over at once: another engine would not find the file either', () async {
      final engine = RecoverableFakeEngine();
      final model = _model([_web('https://a.example.org/1.mp4'), _web('https://b.example.org/2.mp4', label: 'Beta')], engine);
      await model.start();
      await _settle();
      engine.emit(engine.state.copyWith(error: 'HTTP error 404 Not Found'));
      await _settle();
      expect(engine.switches, 0);
      expect(engine.opens.last, 'https://b.example.org/2.mp4');
    });

    test('a 403 on a signed link asks the add-on for a fresh link once and resumes', () async {
      final engine = RecoverableFakeEngine(canSwitch: false);
      final asked = <String>[];
      final stale = _web('https://a.example.org/1.mp4?token=old', headers: {'User-Agent': 'Source'});
      final model = _model([stale, _web('https://b.example.org/2.mp4', label: 'Beta')], engine, refresh: (_, s) async {
        asked.add(s.url);
        return s.copyWith(url: 'https://a.example.org/1.mp4?token=new');
      });
      await model.start();
      await _settle();
      engine.emit(engine.state.copyWith(error: 'HTTP error 403 Forbidden'));
      await _settle();
      expect(asked, ['https://a.example.org/1.mp4?token=old']);
      expect(engine.opens.last, 'https://a.example.org/1.mp4?token=new');
      engine.emit(engine.state.copyWith(error: 'HTTP error 403 Forbidden'));
      await _settle();
      expect(asked.length, 1);
      expect(engine.opens.last, 'https://b.example.org/2.mp4');
    });

    test('a stream without a User-Agent gets a browser one; a 403 retries once with the plain one', () async {
      final engine = RecoverableFakeEngine(canSwitch: false);
      final model = _model([_web('https://a.example.org/1.mp4'), _web('https://b.example.org/2.mp4', label: 'Beta')], engine);
      await model.start();
      await _settle();
      expect(engine.opened!.headers['User-Agent'], StreamUserAgent.browser);
      engine.emit(engine.state.copyWith(error: 'HTTP error 403 Forbidden'));
      await _settle();
      expect(engine.opened!.url, 'https://a.example.org/1.mp4');
      expect(engine.opened!.headers['User-Agent'], StreamUserAgent.plain);
      expect(StreamUserAgent.plainHosts, contains('a.example.org'));
      engine.emit(engine.state.copyWith(error: 'HTTP error 403 Forbidden'));
      await _settle();
      expect(engine.opened!.url, 'https://b.example.org/2.mp4');
    });

    test('a source User-Agent is kept', () {
      final headers = StreamUserAgent.apply({'User-Agent': 'Source'}, Uri.parse('https://a.example.org/v.mp4'));
      expect(headers['User-Agent'], 'Source');
      expect(StreamUserAgent.apply(const {}, Uri.parse('file:///tmp/v.mp4')), isEmpty);
    });
  });

  group('start watchdog', () {
    test('fails after 20 s without buffer growth, or at the cap while the buffer grows', () async {
      var now = DateTime(2026);
      final engine = RecoverableFakeEngine(canSwitch: false);
      final model = _model([_web('https://a.example.org/1.mp4'), _web('https://b.example.org/2.mp4', label: 'Beta')], engine,
          now: () => now);
      await model.start();
      await _settle();
      expect(model.lastStartDeadline, 20);
      expect(model.lastStartCapMs, 60000);
      // Growing every 10 s: not timed out at 50 s, but at the 60 s cap.
      for (var s = 10; s <= 50; s += 10) {
        now = now.add(const Duration(seconds: 10));
        model.noteBufferGrowth(s * 1000, 0);
        model.watchdogTick();
      }
      await _settle();
      expect(engine.opens.length, 1);
      now = now.add(const Duration(seconds: 10));
      model.watchdogTick();
      await _settle();
      expect(engine.opens.last, 'https://b.example.org/2.mp4');
    });

    test('MPEG-TS, 15 GiB files and 4K remuxes get 90 s', () {
      expect(PlaybackPolicy.startCap(url: 'https://a.example.org/live.ts'), 90000);
      expect(PlaybackPolicy.startCap(url: 'https://a.example.org/v.mkv', sizeBytes: 16 * 1073741824), 90000);
      expect(PlaybackPolicy.startCap(url: 'https://a.example.org/v.mkv', height: 2160, remux: true), 90000);
      expect(PlaybackPolicy.startCap(url: 'https://a.example.org/v.mkv'), 60000);
    });
  });

  test('a stall seeks past the buffer, then rebuilds at the same position, then fails over', () async {
    final engine = RecoverableFakeEngine(canSwitch: false);
    final model = _model([_web('https://a.example.org/1.mp4'), _web('https://b.example.org/2.mp4', label: 'Beta')], engine);
    await model.start();
    await _settle();
    engine.emit(engine.state.copyWith(playing: true, duration: const Duration(minutes: 20)));
    engine.emit(engine.state.copyWith(position: const Duration(seconds: 30), buffered: const Duration(seconds: 31)));
    await _settle();
    expect(model.streamStarted, isTrue);
    engine.emit(engine.state.copyWith(buffering: true));
    await _settle();
    model.stallExpired();
    expect(engine.calls, contains('seek 31'));
    model.stallExpired();
    await _settle();
    expect(engine.rebuilds, 1);
    expect(engine.opens.last, 'https://a.example.org/1.mp4');
    expect(engine.opens.length, 2);
    // The rebuilt stream plays and stalls again: the third stall fails over.
    engine.emit(engine.state.copyWith(playing: true, buffering: false, duration: const Duration(minutes: 20)));
    engine.emit(engine.state.copyWith(position: const Duration(seconds: 31)));
    await _settle();
    engine.emit(engine.state.copyWith(buffering: true));
    await _settle();
    model.stallExpired();
    await _settle();
    expect(engine.opens.last, 'https://b.example.org/2.mp4');
  });

  group('failover order', () {
    test('the failed provider first, then extension sources, add-ons, torrents last', () async {
      final engine = RecoverableFakeEngine(canSwitch: false);
      final streams = [
        _web('https://w.example.org/1.mp4', label: 'Addon'),
        _web('https://x.example.org/1.mp4', label: 'Ext'),
        _web('https://w.example.org/2.mp4', label: 'Addon'),
        _web('https://y.example.org/1.mp4', label: 'Other'),
      ];
      final model = _model(
        streams,
        engine,
        knownSources: const [
          WatchSourceInfo(name: 'Addon', kind: WatchSourceKind.stremio),
          WatchSourceInfo(name: 'Ext', kind: WatchSourceKind.cloudStream),
          WatchSourceInfo(name: 'Other', kind: WatchSourceKind.stremio),
        ],
      );
      await model.start();
      await _settle();
      expect(engine.opens, ['https://w.example.org/1.mp4']);
      model.streamFailed('gone');
      await _settle();
      expect(engine.opens.last, 'https://w.example.org/2.mp4');
      model.streamFailed('gone');
      await _settle();
      expect(engine.opens.last, 'https://x.example.org/1.mp4');
    });

    test('uncached debrid streams never autoplay or take over', () async {
      final engine = RecoverableFakeEngine(canSwitch: false);
      final model = _model([
        _web('https://d.example.org/1.mkv', debrid: 'rd', cached: false),
        _web('https://a.example.org/1.mp4'),
      ], engine);
      await model.start();
      await _settle();
      expect(engine.opens, ['https://a.example.org/1.mp4']);
      model.streamFailed('gone');
      await _settle();
      expect(engine.opens.length, 1);
    });
  });

  test('a fresh link matches the same add-on and release', () {
    final stale = MediaStream(url: 'https://a.example.org/x?sig=1', label: 'A', filename: 'Show.S01E02.mkv');
    final fresh = [
      MediaStream(url: 'https://b.example.org/y?sig=2', label: 'B', filename: 'Show.S01E02.mkv'),
      MediaStream(url: 'https://a.example.org/z?sig=2', label: 'A', filename: 'Other.mkv'),
      MediaStream(url: 'https://a.example.org/x?sig=2', label: 'A', filename: 'Show.S01E02.mkv'),
    ];
    expect(StreamRefresh.match(stale, fresh)?.url, 'https://a.example.org/x?sig=2');
    expect(StreamRefresh.match(stale, [stale]), isNull);
  });
}
