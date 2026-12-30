/// Reading speed and chapter length, measured as the user reads (iOS `NovelPace`): kept on this device, never in a
/// backup. The reader records into it, the title page's time estimates read from it.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/settings/setting_keys.dart';
import '../../../data/settings/setting_value.dart';
import '../../../data/settings/settings_providers.dart';
import '../../../data/settings/settings_store.dart';
import '../../../domain/novels/novel_reading.dart';

class NovelPace {
  NovelPace(this._store);
  final SettingsStore? _store;

  static const _readWords = DoubleKey('novel_read_words', SettingKind.double, 0, synced: false);
  static const _readMs = IntKey('novel_read_ms', SettingKind.int, 0, synced: false);

  static IntKey _chapterWords(int novelId) => IntKey('novel_words_$novelId', SettingKind.int, 0, synced: false);

  int wordsPerChapter(int novelId) {
    final stored = _store?.get(_chapterWords(novelId)) ?? 0;
    return stored > 0 ? stored : NovelReadingMath.fallbackChapterWords;
  }

  /// A running average over the chapters opened so far.
  void recordChapter(int novelId, int words) {
    final store = _store;
    if (store == null || words <= 50) return;
    final key = _chapterWords(novelId);
    final stored = store.get(key);
    store.set(key, stored > 0 ? (stored * 3 + words) ~/ 4 : words);
  }

  void recordReading(double words, int ms) {
    final store = _store;
    if (store == null || words <= 0 || ms <= 0) return;
    store.set(_readWords, store.get(_readWords) + words);
    store.set(_readMs, store.get(_readMs) + ms);
  }

  double get wordsPerMinute => NovelReadingMath.wordsPerMinute(
        wordsRead: _store?.get(_readWords) ?? 0,
        readMs: _store?.get(_readMs) ?? 0,
      );
}

final novelPaceProvider = Provider<NovelPace>((ref) => NovelPace(ref.watch(settingsStoreProvider).value));
