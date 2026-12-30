import 'dart:async';
import 'dart:collection';
import 'dart:io';

import 'package:flutter/services.dart' show MethodChannel;
import 'package:flutter_tts/flutter_tts.dart';

import 'novel_speaker.dart';

/// Read aloud on `flutter_tts` (AVSpeechSynthesizer on iOS), as iOS `NovelSpeaker` drives it: the `.playback` /
/// `.spokenAudio` session with no options (speech takes over the audio and stops music), utterances queued ahead in
/// the synthesizer so sentences follow each other without gaps, voices by their AVSpeechSynthesisVoice identifier,
/// and a pause when a call or another app interrupts the session.
class FlutterTtsNovelEngine implements NovelSpeechEngine, NovelSpeechInterruptions {
  FlutterTtsNovelEngine() {
    if (Platform.isIOS) {
      _interruptChannel.setMethodCallHandler((call) async {
        if (call.method == 'began') _interruptions.add(null);
      });
    }
  }

  static const _interruptChannel = MethodChannel('app.yorin/audio_interruptions');

  final FlutterTts _tts = FlutterTts();
  final _interruptions = StreamController<void>.broadcast();

  /// The queued utterances' results, oldest first; the synthesizer finishes them in order.
  final Queue<Completer<bool>> _pending = Queue();

  /// Keeps the calls to the plugin in the order speak was called (rate, voice, then the utterance).
  Future<void> _chain = Future.value();
  bool _ready = false;
  String? _voiceSet;

  @override
  bool get available => true;

  @override
  Stream<void> get interruptions => _interruptions.stream;

  Future<void> _init() async {
    if (_ready) return;
    _ready = true;
    await _tts.awaitSpeakCompletion(false);
    // Android flushes the queue on every speak by default; add to it instead, as AVSpeechSynthesizer does.
    if (Platform.isAndroid) await _tts.setQueueMode(1);
    _tts.setCompletionHandler(() => _finishOne(true));
    // A cancel only follows [stop], which already answered the queued utterances; one arriving late must not cut
    // the sentences queued after it.
    _tts.setCancelHandler(() {});
    _tts.setErrorHandler((_) => _finishOne(false));
  }

  void _finishOne(bool ok) {
    if (_pending.isEmpty) return;
    final c = _pending.removeFirst();
    if (!c.isCompleted) c.complete(ok);
  }

  void _finishAll(bool ok) {
    while (_pending.isNotEmpty) {
      final c = _pending.removeFirst();
      if (!c.isCompleted) c.complete(ok);
    }
  }

  @override
  Future<List<NovelVoice>> voices() async {
    final raw = await _tts.getVoices;
    final list = <NovelVoice>[
      for (final v in (raw as List? ?? const []))
        if (v is Map && v['name'] != null)
          NovelVoice(id: voiceIdOf(v), name: '${v['name']}', language: '${v['locale'] ?? ''}'),
    ]..sort((a, b) => '${a.language}${a.name}'.compareTo('${b.language}${b.name}'));
    return list;
  }

  /// The stored id of a voice: its AVSpeechSynthesisVoice identifier where the platform gives one (iOS, as native
  /// stores it), else `name|locale`.
  static String voiceIdOf(Map<dynamic, dynamic> voice) {
    final identifier = voice['identifier'];
    if (identifier is String && identifier.isNotEmpty) return identifier;
    return '${voice['name']}|${voice['locale']}';
  }

  /// The plugin's voice map for a stored id; null for the system voice.
  static Map<String, String>? voiceMapOf(String voiceId) {
    if (voiceId.isEmpty) return null;
    final bar = voiceId.indexOf('|');
    if (bar >= 0) return {'name': voiceId.substring(0, bar), 'locale': voiceId.substring(bar + 1)};
    return {'identifier': voiceId};
  }

  @override
  Future<void> prepare() async {
    await _init();
    if (Platform.isIOS) {
      // iOS `activateSession`: `.playback`, `.spokenAudio`, no options.
      await _tts.setIosAudioCategory(
        IosTextToSpeechAudioCategory.playback,
        const [],
        IosTextToSpeechAudioMode.spokenAudio,
      );
    }
  }

  @override
  Future<bool> speak(String text, {required double rate, required String voiceId}) {
    final c = Completer<bool>();
    _chain = _chain.then((_) async {
      await _init();
      _pending.add(c);
      try {
        // 1.0 is the system's pace: flutter_tts' 0.5 on iOS and 1.0 on Android.
        final mapped = Platform.isIOS ? (rate <= 1 ? 0.5 * rate : 0.5 + (rate - 1) * 0.25) : rate;
        await _tts.setSpeechRate(mapped.clamp(0.0, 1.0).toDouble());
        if (_voiceSet != voiceId) {
          final map = voiceMapOf(voiceId);
          if (map == null) {
            await _tts.clearVoice();
          } else {
            await _tts.setVoice(map);
          }
          _voiceSet = voiceId;
        }
        await _tts.speak(text);
      } catch (_) {
        _pending.remove(c);
        if (!c.isCompleted) c.complete(false);
      }
    });
    return c.future;
  }

  @override
  Future<void> stop() async {
    // Everything queued is dropped with the utterance being spoken.
    _finishAll(false);
    await _tts.stop();
  }

  @override
  Future<void> release() async {}
}
