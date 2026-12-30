import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:yorin/domain/media/media.dart';
import 'package:yorin/player/hls_subtitles.dart';
import 'package:yorin/player/media_kit_engine.dart';
import 'package:yorin/player/playback_session.dart';
import 'package:yorin/player/player_args.dart';
import 'package:yorin/player/player_engine.dart';
import 'package:yorin/player/player_logic.dart';
import 'package:yorin/player/player_model.dart';
import 'package:yorin/player/player_platform.dart';
import 'package:yorin/player/player_settings.dart';

import 'fake_engine.dart';

/// Records the subtitle calls the model makes (iOS `MPVEngine` rules: what mpv draws, what the overlay draws).
class SubtitleEngine extends FakeEngine {
  SubtitleEngine() : super(startsOnOpen: false);

  final selected = <String>[];
  final visible = <bool>[];
  final added = <PlayerSubtitle>[];
  final timing = <(int, double)>[];

  @override
  Future<void> selectTrack(PlayerTrack track) async {
    selected.add(track.id);
    if (track.kind == PlayerTrackKind.subtitle) emit(state.copyWith(subtitleId: track.id));
  }

  @override
  Future<void> setSubtitleVisible(bool visible) async => this.visible.add(visible);

  @override
  Future<void> addSubtitle(PlayerSubtitle subtitle) async => added.add(subtitle);

  @override
  Future<void> setSubtitleTiming({required int delayMs, required double skew}) async => timing.add((delayMs, skew));
}

const _srt = '1\n00:00:01,000 --> 00:00:03,000\nHello there\n';
const _ass = '[Script Info]\nScriptType: v4.00+\n\n[Events]\nFormat: Layer, Start, End, Style, Text\n'
    'Dialogue: 0,0:00:01.00,0:00:03.00,Default,{\\an8}Sign\n';

PlayerModel _model(
  SubtitleEngine engine,
  MediaStream stream, {
  List<String> languages = const ['en'],
  StreamKind? kind,
  Map<String, String> files = const {},
}) {
  final settings = PlayerSettings()
    ..subtitleLanguages = languages
    ..onlineSubtitlesAuto = false;
  return PlayerModel(
    session: PlaybackSession(
      title: 'Frieren',
      kind: PlayerMediaKind.anime,
      episodes: const [PlayerEpisode(id: 1, number: 1)],
      startEpisodeId: 1,
      preferredKind: kind,
      resolve: (_) async => [stream],
    ),
    engine: engine,
    settings: settings,
    platform: PlayerPlatform.basic(),
    deps: PlayerDeps(
      fetch: (url, _) async => utf8.encode(files[url] ?? ''),
      writeTemp: (name, _) async => '/tmp/$name',
    ),
    autoTimers: false,
  );
}

Future<void> _settle() async {
  for (var i = 0; i < 5; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

final _mkv = MediaStream(url: 'http://127.0.0.1:9/t/0/video.mkv', label: 'Nyaa', container: StreamContainer.mkv);

void main() {
  group('stream subtitles start by the native rules', () {
    test('a sub stream starts on the preferred language and draws it in our overlay', () async {
      final engine = SubtitleEngine();
      final stream = MediaStream(
        url: 'https://cdn.example/ep1.m3u8',
        label: 'HD-1',
        container: StreamContainer.hls,
        subtitles: const [
          SubtitleRef(url: 'https://cdn.example/spa.vtt', label: 'Spanish', lang: 'spa'),
          SubtitleRef(url: 'https://cdn.example/eng.vtt', label: 'English', lang: 'eng'),
        ],
      );
      final model = _model(engine, stream, files: {'https://cdn.example/eng.vtt': 'WEBVTT\n\n$_srt'.replaceAll(',', '.')});
      await model.start();
      await _settle();
      expect(model.selectedSubtitle?.label, 'English');
      expect(model.cues?.active(2000).single.text, 'Hello there');
      expect(engine.visible.last, isFalse, reason: 'the overlay draws plain text, not mpv');
      expect(model.subtitleOnEngine, isFalse);
    });

    test('a dub starts without subtitles', () async {
      final engine = SubtitleEngine();
      final stream = MediaStream(
        url: 'https://cdn.example/ep1.m3u8',
        label: 'HD-1',
        container: StreamContainer.hls,
        kind: StreamKind.dub,
        subtitles: const [SubtitleRef(url: 'https://cdn.example/eng.vtt', label: 'English', lang: 'eng')],
      );
      final model = _model(engine, stream, kind: StreamKind.dub);
      await model.start();
      await _settle();
      expect(model.selectedSubtitle, isNull);
    });

    test('styled ASS files are handed to the engine, which draws them with their look', () async {
      final engine = SubtitleEngine();
      final stream = MediaStream(
        url: 'https://cdn.example/ep1.m3u8',
        label: 'HD-1',
        container: StreamContainer.hls,
        subtitles: const [SubtitleRef(url: 'https://cdn.example/eng.ass', label: 'English', lang: 'en')],
      );
      final model = _model(engine, stream, files: {'https://cdn.example/eng.ass': _ass});
      await model.start();
      await _settle();
      expect(engine.added.single.selected, isTrue);
      expect(engine.visible.last, isTrue);
      expect(model.subtitleOnEngine, isTrue);
      model.setSubtitleDelay(1500);
      expect(engine.timing.last, (1500, 1.0), reason: 'engine-drawn subtitles take the delay in mpv');
    });

    test('a file that only says it is ASS inside goes to the engine too', () async {
      final engine = SubtitleEngine();
      final stream = MediaStream(
        url: 'https://cdn.example/ep1.m3u8',
        label: 'HD-1',
        container: StreamContainer.hls,
        subtitles: const [SubtitleRef(url: 'https://cdn.example/sub?id=4', label: 'English', lang: 'en')],
      );
      final model = _model(engine, stream, files: {'https://cdn.example/sub?id=4': _ass});
      await model.start();
      await _settle();
      expect(engine.added, hasLength(1));
      expect(model.subtitleOnEngine, isTrue);
    });
  });

  group('embedded tracks', () {
    const tracks = [
      PlayerTrack(id: '1', kind: PlayerTrackKind.subtitle, title: 'Signs', language: 'eng', codec: 'ass'),
      PlayerTrack(id: '2', kind: PlayerTrackKind.subtitle, title: 'Full', language: 'eng', codec: 'subrip'),
      PlayerTrack(id: '3', kind: PlayerTrackKind.subtitle, language: 'ger', codec: 'subrip'),
    ];

    test('plain text comes back as sub-text lines for the overlay, with the viewer\'s delay', () async {
      final engine = SubtitleEngine();
      final model = _model(engine, _mkv);
      await model.start();
      engine.emit(engine.state.copyWith(tracks: tracks));
      await _settle();
      model.chooseSubtitle(model.subtitleTracks.firstWhere((t) => t.label == 'Full'));
      await _settle();
      expect(engine.selected.last, '2');
      expect(engine.visible.last, isFalse);
      expect(engine.timing.last, (0, 1.0), reason: 'the overlay applies the delay, mpv must not');
      engine.emit(engine.state.copyWith(position: const Duration(seconds: 10), subtitleText: 'Line one\nLine two'));
      await _settle();
      expect(model.cues?.active(11000).single.text, 'Line one\nLine two');
      engine.emit(engine.state.copyWith(position: const Duration(seconds: 12), subtitleText: ''));
      await _settle();
      expect(model.cues?.active(12500), isEmpty);
      model.setSubtitleDelay(1000);
      expect(model.cues?.active(12500, delayMs: model.subtitleDelayMs).single.text, 'Line one\nLine two');
    });

    test('styled ASS tracks are drawn by the engine and their sub-text is ignored', () async {
      final engine = SubtitleEngine();
      final model = _model(engine, _mkv);
      await model.start();
      engine.emit(engine.state.copyWith(tracks: tracks));
      await _settle();
      model.chooseSubtitle(model.subtitleTracks.firstWhere((t) => t.label == 'Signs'));
      await _settle();
      expect(engine.selected.last, '1');
      expect(engine.visible.last, isTrue);
      expect(model.subtitleOnEngine, isTrue);
      engine.emit(engine.state.copyWith(position: const Duration(seconds: 10), subtitleText: 'Sign'));
      await _settle();
      expect(model.cues?.cues, isEmpty);
    });

    test('the default English track is picked when the tracks appear, and picked again after a reload', () async {
      final engine = SubtitleEngine();
      final model = _model(engine, _mkv);
      await model.start();
      engine.emit(engine.state.copyWith(tracks: tracks));
      await _settle();
      expect(model.selectedSubtitle?.lang, 'eng');
      final id = SubtitleSelection.embeddedId(model.selectedSubtitle!);
      expect(engine.state.subtitleId, id);
      // A reload (quality change) opens the item with no track: the same track shows again.
      engine.emit(const PlayerState());
      await _settle();
      engine.emit(engine.state.copyWith(tracks: tracks, subtitleId: 'no'));
      await _settle();
      expect(engine.state.subtitleId, id);
    });

    test('files we added are not listed as the stream\'s own tracks', () async {
      final engine = SubtitleEngine();
      final model = _model(engine, _mkv);
      await model.start();
      engine.emit(engine.state.copyWith(tracks: [
        ...tracks,
        const PlayerTrack(id: '4', kind: PlayerTrackKind.subtitle, title: 'English', codec: 'ass', external: true),
      ]));
      await _settle();
      expect(model.subtitleTracks.map((t) => t.url), isNot(contains('embedded:4')));
    });
  });

  test('turning subtitles off hides the engine\'s drawing too', () async {
    final engine = SubtitleEngine();
    final model = _model(engine, _mkv);
    await model.start();
    model.chooseSubtitle(null);
    expect(engine.selected.last, 'no');
    expect(engine.visible.last, isFalse);
  });

  group('PlayerTrack.drawnByEngine', () {
    test('styled, picture and external tracks are drawn by mpv; plain text is not', () {
      PlayerTrack track(String? codec, {bool external = false}) =>
          PlayerTrack(id: '1', kind: PlayerTrackKind.subtitle, codec: codec, external: external);
      expect(track('ass').drawnByEngine, isTrue);
      expect(track('hdmv_pgs_subtitle').drawnByEngine, isTrue);
      expect(track('subrip').drawnByEngine, isFalse);
      expect(track('webvtt').drawnByEngine, isFalse);
      expect(track(null).drawnByEngine, isFalse);
      expect(track('subrip', external: true).drawnByEngine, isTrue);
    });
  });

  test('media_kit runs with libass, so styled subtitles keep their look', () {
    expect(MediaKitEngine.playerConfiguration.libass, isTrue);
    expect(MediaKitEngine.playerConfiguration.libassAndroidFont, 'assets/fonts/Inter-Regular.ttf');
  });

  group('LegibleCueCollector', () {
    test('a delivery ends the open cue; an empty one just ends it; seeks do not make long cues', () {
      final c = LegibleCueCollector()..receive(['A'], atMs: 1000);
      expect(c.cues.single.endMs, 1000 + LegibleCueCollector.provisionalMs);
      c.receive(['B', ' '], atMs: 2500);
      expect(c.cues.first, const SubtitleCue(startMs: 1000, endMs: 2500, text: 'A'));
      c.receive(const [], atMs: 4000);
      expect(c.cues.last, const SubtitleCue(startMs: 2500, endMs: 4000, text: 'B'));
      c.receive(['C'], atMs: 100000);
      c.receive(['D'], atMs: 200000);
      expect(c.cues.where((q) => q.text == 'C'), isEmpty);
      c.reset();
      expect(c.cues, isEmpty);
    });
  });

  group('HLS subtitle renditions', () {
    const master = '#EXTM3U\n'
        '#EXT-X-MEDIA:TYPE=SUBTITLES,GROUP-ID="s",NAME="English",LANGUAGE="en",DEFAULT=NO,AUTOSELECT=YES,URI="subs/en.m3u8"\n'
        '#EXT-X-STREAM-INF:BANDWIDTH=90000,SUBTITLES="s"\nmedia.m3u8\n';
    const playlist = '#EXTM3U\n#EXT-X-TARGETDURATION:6\n#EXTINF:6,\nseg0.vtt\n#EXTINF:6,\nseg1.vtt\n#EXT-X-ENDLIST\n';
    const seg0 = 'WEBVTT\n\n00:00:01.000 --> 00:00:03.000\nFirst\n\n00:00:05.000 --> 00:00:07.000\nAcross\n';
    const seg1 = 'WEBVTT\n\n00:00:05.000 --> 00:00:07.000\nAcross\n\n00:00:08.000 --> 00:00:09.000\nSecond\n';

    test('are read from the master, picked by language and drawn by the overlay; mpv\'s WebVTT tracks are hidden',
        () async {
      final engine = SubtitleEngine();
      final stream = MediaStream(url: 'https://cdn.example/master.m3u8', label: 'HD-1', container: StreamContainer.hls);
      final model = _model(engine, stream, files: {
        'https://cdn.example/master.m3u8': master,
        'https://cdn.example/subs/en.m3u8': playlist,
        'https://cdn.example/subs/seg0.vtt': seg0,
        'https://cdn.example/subs/seg1.vtt': seg1,
      });
      await model.start();
      engine.emit(engine.state.copyWith(tracks: const [
        PlayerTrack(id: '1', kind: PlayerTrackKind.subtitle, title: 'English', language: 'en', codec: 'webvtt'),
      ]));
      await _settle();
      expect(model.subtitleTracks.map((t) => t.url), ['https://cdn.example/subs/en.m3u8']);
      expect(model.selectedSubtitle?.label, 'English');
      expect(engine.selected.where((id) => id == '1'), isEmpty);
      expect(model.cues?.cues.map((c) => c.text), ['First', 'Across', 'Second']);
      expect(engine.visible.last, isFalse);
    });

    test('segment URLs resolve against the playlist', () {
      expect(HlsSubtitles.segmentUrls(playlist, 'https://cdn.example/subs/en.m3u8'), [
        'https://cdn.example/subs/seg0.vtt',
        'https://cdn.example/subs/seg1.vtt',
      ]);
    });
  });
}
