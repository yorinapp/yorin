/// Read aloud (iOS `NovelSpeaker`): speaks the chapter's sentences from the visible one, tells the host which one has
/// started so the reader highlights it, and carries on into the next chapter. The platform's speech engine sits behind
/// [NovelSpeechEngine] (the report's wiring: `flutter_tts`; its adapter is `flutter_tts_engine.dart.template` in this
/// folder), so this part is plain Dart and testable with a fake engine.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// A voice the picker lists.
class NovelVoice {
  const NovelVoice({required this.id, required this.name, required this.language});
  final String id;
  final String name;
  final String language;

  @override
  bool operator ==(Object other) => other is NovelVoice && other.id == id && other.name == name && other.language == language;

  @override
  int get hashCode => Object.hash(id, name, language);
}

/// One sentence the reader sent (`ttsSentences`): its id is an index in the chapter and goes back in `highlight`.
class NovelSentence {
  const NovelSentence({required this.id, required this.text});
  final int id;
  final String text;
}

abstract interface class NovelSpeechEngine {
  /// False when this build has no speech engine (Read aloud is then not offered).
  bool get available;

  /// The voices worth listing (the user's languages first).
  Future<List<NovelVoice>> voices();

  /// Gets the audio session ready for spoken audio (it keeps going with the screen off).
  Future<void> prepare();

  /// Speaks [text] at [rate] (0.5 to 2.0, 1.0 is the system's pace) with [voiceId] (empty: the system voice). Completes
  /// true when it was spoken to its end, false when [stop] cut it short or speech failed. Calls may overlap: the
  /// speaker queues up to [NovelSpeaker.queueDepth] utterances, which are spoken and complete in order.
  Future<bool> speak(String text, {required double rate, required String voiceId});

  /// Cuts the sentence being spoken.
  Future<void> stop();

  /// Hands the audio session back.
  Future<void> release();
}

/// An engine that reports when the audio session is interrupted (a call, another app); Read aloud then pauses
/// (iOS `NovelSpeaker`'s `AVAudioSession.interruptionNotification` observer).
abstract interface class NovelSpeechInterruptions {
  Stream<void> get interruptions;
}

class UnavailableSpeechEngine implements NovelSpeechEngine {
  const UnavailableSpeechEngine();

  @override
  bool get available => false;
  @override
  Future<List<NovelVoice>> voices() async => const [];
  @override
  Future<void> prepare() async {}
  @override
  Future<bool> speak(String text, {required double rate, required String voiceId}) async => false;
  @override
  Future<void> stop() async {}
  @override
  Future<void> release() async {}
}

final novelSpeechEngineProvider = Provider<NovelSpeechEngine>((ref) => const UnavailableSpeechEngine());

enum NovelSpeakerState { idle, playing, paused }

class NovelSpeaker extends ChangeNotifier {
  NovelSpeaker(this.engine) {
    final Object source = engine;
    if (source is NovelSpeechInterruptions) {
      _interruption = source.interruptions.listen((_) => pause());
    }
  }
  final NovelSpeechEngine engine;
  StreamSubscription<void>? _interruption;

  /// Utterances handed to the engine ahead of the one being spoken, so sentences follow without gaps (iOS
  /// `queueDepth`).
  static const queueDepth = 3;

  NovelSpeakerState _state = NovelSpeakerState.idle;
  NovelSpeakerState get state => _state;

  NovelSentence? _current;

  /// The sentence being read (the mini player shows it).
  NovelSentence? get current => _current;

  bool _waiting = false;

  /// True from the tap on Read aloud until the chapter's sentences arrive.
  bool get waitingForSentences => _waiting;

  /// 0.5 to 2.0, as `ttsRate`.
  double rate = 1.0;

  /// A voice id of the engine; empty is the system voice.
  String voiceId = '';

  void Function(int? id)? onHighlight;
  void Function()? onChapterFinished;

  bool get active => _state != NovelSpeakerState.idle;

  List<NovelSentence> _sentences = const [];
  int _next = 0;
  int _generation = 0;
  bool _looping = false;

  List<NovelVoice>? _voices;
  Future<List<NovelVoice>> voices() async => _voices ??= await engine.voices();

  void _set(NovelSpeakerState state) {
    _state = state;
    notifyListeners();
  }

  /// The user asked for Read aloud: the host now requests the sentences.
  Future<void> begin() async {
    if (_state != NovelSpeakerState.idle || !engine.available) return;
    _set(NovelSpeakerState.playing);
    _waiting = true;
    await engine.prepare();
  }

  /// The reader sent the chapter's sentences; speak from [start] (an index into [list]).
  void load(List<NovelSentence> list, {required int start}) {
    if (!active) return;
    _cancel();
    _sentences = list;
    _waiting = false;
    if (list.isEmpty) {
      _finishChapter();
      return;
    }
    _next = start.clamp(0, list.length - 1);
    if (_state == NovelSpeakerState.playing) _pump();
    notifyListeners();
  }

  /// A different chapter opens: drop what was queued; its sentences are asked for once it is open.
  void chapterChanged() {
    if (!active) return;
    _cancel();
    _sentences = const [];
    _current = null;
    _waiting = true;
    onHighlight?.call(null);
    notifyListeners();
  }

  void pause() {
    if (_state != NovelSpeakerState.playing) return;
    // The sentence being read starts again from its beginning on resume.
    final at = _current == null ? -1 : _sentences.indexWhere((s) => s.id == _current!.id);
    _cancel();
    if (at >= 0) _next = at;
    _set(NovelSpeakerState.paused);
  }

  void resume() {
    if (_state != NovelSpeakerState.paused) return;
    _set(NovelSpeakerState.playing);
    _pump();
  }

  void togglePause() => _state == NovelSpeakerState.playing ? pause() : resume();

  void stop() {
    if (!active) return;
    _cancel();
    _sentences = const [];
    _current = null;
    _waiting = false;
    onHighlight?.call(null);
    _set(NovelSpeakerState.idle);
    engine.release();
  }

  /// Voice or speed changed: carry on from the sentence being read with the new one.
  void restartFromCurrent() {
    if (!active || _current == null) return;
    final at = _sentences.indexWhere((s) => s.id == _current!.id);
    if (at < 0) return;
    _cancel();
    _next = at;
    if (_state == NovelSpeakerState.playing) _pump();
  }

  /// The previous (-1) or next (1) sentence.
  void skip(int offset) {
    if (!active || _current == null) return;
    final at = _sentences.indexWhere((s) => s.id == _current!.id);
    if (at < 0) return;
    final target = (at + offset).clamp(0, _sentences.length - 1);
    _cancel();
    _next = target;
    if (_state == NovelSpeakerState.playing) {
      _pump();
    } else {
      _current = _sentences[target];
      onHighlight?.call(_current!.id);
      notifyListeners();
    }
  }

  void _cancel() {
    _generation++;
    _looping = false;
    engine.stop();
  }

  void _pump() {
    if (_looping) return;
    _looping = true;
    _run(_generation);
  }

  Future<void> _run(int generation) async {
    // The utterances handed to the engine, oldest first; each starts when the one before it finishes.
    final queued = <(NovelSentence, Future<bool>)>[];
    void fill() {
      while (queued.length < queueDepth && _next < _sentences.length) {
        final sentence = _sentences[_next];
        _next++;
        queued.add((sentence, engine.speak(sentence.text, rate: rate, voiceId: voiceId)));
      }
    }

    try {
      fill();
      while (generation == _generation && _state == NovelSpeakerState.playing && queued.isNotEmpty) {
        final (sentence, spoken) = queued.removeAt(0);
        _current = sentence;
        onHighlight?.call(sentence.id);
        notifyListeners();
        final done = await spoken;
        if (generation != _generation) return;
        if (!done) {
          // The engine failed rather than being stopped: give up on Read aloud instead of racing through the text.
          stop();
          return;
        }
        if (_state == NovelSpeakerState.playing) fill();
      }
      if (generation == _generation && _state == NovelSpeakerState.playing && queued.isEmpty && _next >= _sentences.length) {
        _finishChapter();
      }
    } finally {
      // A newer run may have started while this one was being cancelled; only the current generation owns the flag.
      if (generation == _generation) _looping = false;
    }
  }

  void _finishChapter() {
    _current = null;
    onHighlight?.call(null);
    _waiting = true;
    notifyListeners();
    onChapterFinished?.call();
  }

  @override
  void dispose() {
    _interruption?.cancel();
    _generation++;
    engine.stop();
    engine.release();
    super.dispose();
  }
}
