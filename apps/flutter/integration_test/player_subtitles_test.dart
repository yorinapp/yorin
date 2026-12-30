// Subtitles on media_kit, as iOS `MPVEngine` draws them: plain text tracks reach our overlay through `sub-text`,
// styled ASS files are drawn by libass with their look.
//
//   flutter test integration_test/player_subtitles_test.dart -d "Yorin Test" \
//     --dart-define=PLAYER_FIXTURES=$PWD/../ios/App/Player/PlayerFixtures [--dart-define=SUBTITLE_SHOTS=<folder>]
//
// Uses the iOS player fixtures (apps/ios/App/Player/PlayerFixtures), read from the host, so it runs on the iOS
// simulator (which sees the Mac's files) and not on a device.
import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart' show MediaKit, NativePlayer;
import 'package:yorin/player/media_kit_engine.dart';
import 'package:yorin/player/player_args.dart';
import 'package:yorin/player/player_engine.dart';

const _fixtures = String.fromEnvironment('PLAYER_FIXTURES');
const _shots = String.fromEnvironment('SUBTITLE_SHOTS');

const _ass = '''[Script Info]
ScriptType: v4.00+
PlayResX: 160
PlayResY: 90

[V4+ Styles]
Format: Name, Fontname, Fontsize, PrimaryColour, SecondaryColour, OutlineColour, BackColour, Bold, Italic, Underline, StrikeOut, ScaleX, ScaleY, Spacing, Angle, BorderStyle, Outline, Shadow, Alignment, MarginL, MarginR, MarginV, Encoding
Style: Sign,Helvetica,30,&H000000FF,&H000000FF,&H00000000,&H00000000,-1,0,0,0,100,100,0,0,1,2,0,5,0,0,0,1

[Events]
Format: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text
Dialogue: 0,0:00:00.00,0:01:00.00,Sign,,0,0,0,,{\\pos(80,45)}STYLED
''';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();

  Future<PlayerState?> waitFor(PlayerEngine engine, bool Function(PlayerState) test, Duration timeout) async {
    if (test(engine.state)) return engine.state;
    try {
      return await engine.states.firstWhere(test).timeout(timeout);
    } on TimeoutException {
      return null;
    }
  }

  final skip = _fixtures.isEmpty ? 'needs --dart-define=PLAYER_FIXTURES' : null;

  // mpv lists the rendition as a WebVTT track, but selecting it ends playback a few seconds later (eof-reached at
  // 3.2 s of 12), so the model reads HLS renditions itself (HlsSubtitles) and never selects these tracks.
  testWidgets('an HLS subtitle rendition is listed as a WebVTT track and nothing is selected on open', skip: skip != null, (tester) async {
    final engine = MediaKitEngine();
    addTearDown(engine.dispose);
    await tester.pumpWidget(Directionality(textDirection: TextDirection.ltr, child: Builder(builder: engine.buildVideo)));
    await tester.runAsync(() async {
      await engine.open(const PlayerArgs(url: '$_fixtures/master.m3u8'));
      final listed = await waitFor(
        engine,
        (s) => s.tracks.any((t) => t.kind == PlayerTrackKind.subtitle),
        const Duration(seconds: 20),
      );
      expect(listed, isNotNull, reason: 'no subtitle track; error: ${engine.state.error}');
      final track = engine.state.tracks.firstWhere((t) => t.kind == PlayerTrackKind.subtitle);
      debugPrint('HLS subtitle track: id=${track.id} codec=${track.codec} lang=${track.language} '
          'drawnByEngine=${track.drawnByEngine}');
      expect(track.codec, 'webvtt');
      expect(track.drawnByEngine, isFalse);
      // media_kit reports its 'auto' placeholder until a track is set; mpv's own property says what is selected.
      final sid = await (engine.player.platform as NativePlayer).getProperty('sid');
      debugPrint('state subtitleId=${engine.state.subtitleId}, mpv sid=$sid');
      expect(sid, 'no', reason: 'mpv must not pick a track before the model does');
    });
  });

  testWidgets('a styled ASS file is drawn by libass', skip: skip != null, (tester) async {
    final engine = MediaKitEngine();
    addTearDown(engine.dispose);
    await tester.pumpWidget(Directionality(textDirection: TextDirection.ltr, child: Builder(builder: engine.buildVideo)));
    await tester.runAsync(() async {
      final folder = await Directory.systemTemp.createTemp('subs');
      final ass = File('${folder.path}/sign.ass')..writeAsStringSync(_ass);
      await engine.open(const PlayerArgs(url: '$_fixtures/clip.mp4'));
      expect(await waitFor(engine, (s) => s.duration > Duration.zero, const Duration(seconds: 20)), isNotNull);
      await engine.pause();
      await engine.seek(const Duration(seconds: 1));
      await Future<void>.delayed(const Duration(seconds: 1));
      final plain = await engine.player.screenshot(format: null, includeLibassSubtitles: true);
      await engine.addSubtitle(PlayerSubtitle(url: ass.path, title: 'Signs', selected: true));
      await engine.setSubtitleVisible(true);
      await Future<void>.delayed(const Duration(seconds: 1));
      final external = engine.state.tracks.where((t) => t.kind == PlayerTrackKind.subtitle && t.external).toList();
      expect(external, hasLength(1), reason: 'tracks: ${engine.state.tracks.map((t) => '${t.id}/${t.codec}')}');
      final styled = await engine.player.screenshot(format: null, includeLibassSubtitles: true);
      final shot = await engine.player.screenshot(format: 'image/png', includeLibassSubtitles: true);
      if (_shots.isNotEmpty && shot != null) File('$_shots/libass.png').writeAsBytesSync(shot);
      expect(plain, isNotNull);
      expect(styled, isNotNull);
      // BGRA: the sign is red (&H000000FF), so count strongly red pixels that weren't there before.
      int red(Uint8List bgra) {
        var n = 0;
        for (var i = 0; i + 3 < bgra.length; i += 4) {
          if (bgra[i + 2] > 180 && bgra[i + 1] < 80 && bgra[i] < 80) n++;
        }
        return n;
      }
      debugPrint('red pixels without: ${red(plain!)}, with: ${red(styled!)}');
      expect(red(styled), greaterThan(red(plain) + 50), reason: 'libass drew nothing');
    });
  });
  testWidgets('a plain text track sends its lines as sub-text', skip: skip != null, (tester) async {
    final engine = MediaKitEngine();
    addTearDown(engine.dispose);
    await tester.pumpWidget(Directionality(textDirection: TextDirection.ltr, child: Builder(builder: engine.buildVideo)));
    await tester.runAsync(() async {
      await engine.open(const PlayerArgs(url: '$_fixtures/clip.mp4'));
      expect(await waitFor(engine, (s) => s.duration > Duration.zero, const Duration(seconds: 20)), isNotNull);
      await engine.addSubtitle(const PlayerSubtitle(url: '$_fixtures/clip.vtt', title: 'English', selected: true));
      await engine.play();
      final line = await waitFor(
        engine,
        (s) => (s.subtitleText ?? '').contains('Subtitle cue at'),
        const Duration(seconds: 15),
      );
      expect(line, isNotNull, reason: 'no sub-text; position ${engine.state.position}');
      debugPrint('mp4 sub-text: ${line!.subtitleText}');
    });
  });
}
