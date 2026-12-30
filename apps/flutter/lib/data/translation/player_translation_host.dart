/// What the player needs to translate a subtitle track, injected through `PlayerDeps` so the player model stays
/// free of providers: the engine for a mode, the translator, the settings it reads and where translated files go.
library;

import 'dart:io';

import 'subtitle_translation.dart';
import 'translation_engines.dart';

class PlayerTranslationHost {
  PlayerTranslationHost({
    required this.subtitles,
    required this.engineFor,
    this.release = _noRelease,
    required this.selectWhenReady,
    required this.saveWithDownloads,
    required this.directory,
  });

  final SubtitleTranslator subtitles;

  /// The engine for a mode (`online`, `device` or `key`); throws a [TranslationException] when it can't be built.
  final Future<TranslationEngine> Function(String mode) engineFor;

  /// Frees what the engine holds (an on-device AI model) when the reader or player closes.
  final void Function() release;
  final bool Function() selectWhenReady;
  final bool Function() saveWithDownloads;

  /// Where translated subtitle files for playing are kept.
  final Future<Directory> Function() directory;
}

void _noRelease() {}
