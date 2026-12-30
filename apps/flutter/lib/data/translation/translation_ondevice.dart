/// On device: Google ML Kit's translation models, on Android and iOS (about 30 MB per language, downloaded on first
/// use and managed in Settings > Translation). The iOS 18 Apple Translation framework needs a SwiftUI host the
/// Flutter app has no bridge for, so iOS uses ML Kit too.
library;

import 'package:google_mlkit_language_id/google_mlkit_language_id.dart';
import 'package:google_mlkit_translation/google_mlkit_translation.dart';

import '../../domain/translation/batch.dart';
import '../../domain/translation/languages.dart';
import 'translation_engines.dart';

/// The ML Kit language for a Yorin language code, null when ML Kit has no model for it.
TranslateLanguage? mlKitLanguage(String code) {
  final mapped = switch (code) {
    'zh-Hans' || 'zh-Hant' => 'zh',
    'fil' => 'tl',
    'nb' => 'no',
    'pt-PT' => 'pt',
    // ML Kit knows languages, not scripts: `sr-Latn` is Serbian, written in Latin by the translator afterwards.
    _ => translationBaseCode(code),
  };
  return BCP47Code.fromRawValue(mapped);
}

/// The BCP-47 code of the model for [code], null when ML Kit has none.
String? mlKitBcp(String code) => mlKitLanguage(code)?.bcpCode;

/// The model operations the engine and Settings use; a fake in tests.
abstract interface class OnDeviceBackend {
  Future<bool> isDownloaded(String bcp);
  Future<bool> download(String bcp);
  Future<bool> delete(String bcp);

  /// The Yorin language code of [sample], or null when it can't tell.
  Future<String?> detect(String sample);
  Future<String> translate(String text, String sourceBcp, String targetBcp);
}

class MlKitBackend implements OnDeviceBackend {
  final _manager = OnDeviceTranslatorModelManager();
  final _translators = <String, OnDeviceTranslator>{};

  @override
  Future<bool> isDownloaded(String bcp) => _manager.isModelDownloaded(bcp);

  @override
  Future<bool> download(String bcp) => _manager.downloadModel(bcp, isWifiRequired: false);

  @override
  Future<bool> delete(String bcp) => _manager.deleteModel(bcp);

  @override
  Future<String?> detect(String sample) async {
    final id = LanguageIdentifier(confidenceThreshold: 0.4);
    try {
      final tag = await id.identifyLanguage(sample);
      if (tag == 'und') return null;
      return yorinCodeForBcp(tag);
    } finally {
      await id.close();
    }
  }

  @override
  Future<String> translate(String text, String sourceBcp, String targetBcp) {
    final t = _translators.putIfAbsent(
      '$sourceBcp>$targetBcp',
      () => OnDeviceTranslator(
        sourceLanguage: BCP47Code.fromRawValue(sourceBcp)!,
        targetLanguage: BCP47Code.fromRawValue(targetBcp)!,
      ),
    );
    return t.translateText(text);
  }

  Future<void> close() async {
    for (final t in _translators.values) {
      await t.close();
    }
    _translators.clear();
  }
}

/// The table code for a BCP-47 tag a detector returned (`ja`, `zh-Latn` ...), null when we have none.
String? yorinCodeForBcp(String tag) {
  final base = tag.split('-').first.toLowerCase();
  if (base == 'zh') return 'zh-Hans';
  return translationAppTarget(base) == 'en' && base != 'en' ? null : translationAppTarget(base);
}

/// ML Kit translates each segment on its own (it has no batch call), so a request is a few segments.
class MlKitEngine extends TranslationEngine {
  MlKitEngine(this.backend);

  final OnDeviceBackend backend;
  String? _detected;

  @override
  String get engineId => 'mlkit';
  @override
  String get model => '';
  @override
  TranslationBatchOptions get batchOptions =>
      const TranslationBatchOptions(maxChars: 2000, maxSegments: 20, contextLines: 0, separatorCost: 0);
  @override
  int get concurrency => 2;

  Future<String> _resolveSource(String source, List<String> sample) async {
    if (source != translationAuto) return source;
    if (_detected != null) return _detected!;
    final d = await backend.detect(sample.join(' ').trim());
    if (d == null) {
      throw const TranslationException(TranslationErrorKind.unsupported, 'The language could not be detected');
    }
    return _detected = d;
  }

  /// Downloads the two language models when they aren't on the device.
  Future<void> ensureModels(String source, String target) async {
    for (final code in [source, target]) {
      final l = mlKitLanguage(code);
      if (l == null) {
        throw TranslationException(TranslationErrorKind.unsupported, 'No on-device model for $code');
      }
      final bcp = l.bcpCode;
      if (!await backend.isDownloaded(bcp)) {
        final ok = await backend.download(bcp);
        if (!ok) throw TranslationException(TranslationErrorKind.unavailable, 'The $code model could not be downloaded');
      }
    }
  }

  @override
  Future<void> prepare(String source, String target) async {
    if (source != translationAuto) await ensureModels(source, target);
  }

  @override
  Future<List<String>> translate(TranslationRequest r) async {
    final source = await _resolveSource(r.source, r.texts);
    await ensureModels(source, r.target);
    final s = mlKitLanguage(source)!.bcpCode;
    final t = mlKitLanguage(r.target)!.bcpCode;
    try {
      return [for (final text in r.texts) await backend.translate(text, s, t)];
    } on Object catch (e) {
      throw TranslationException(TranslationErrorKind.other, e.toString());
    }
  }
}
