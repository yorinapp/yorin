/// The two Apple on-device engines on iPhone: Apple Translation (iOS 18, `translation.deviceModel` = `""`) and Apple
/// Intelligence (iOS 26, `apple-intelligence`). Both run in Swift (`packages/yorin_native_chrome`,
/// `AppleTranslationChannel.swift`) behind availability checks; on older iOS versions `status` says so and the factory
/// falls back to ML Kit.
library;

import 'package:flutter/services.dart';

import '../../domain/translation/batch.dart';
import '../../domain/translation/languages.dart';
import '../../domain/translation/llm.dart';
import 'translation_engines.dart';

/// `translation.deviceModel` for Apple Intelligence (the iPhone app's `TranslationPreferences.appleIntelligenceModel`).
const appleIntelligenceModel = 'apple-intelligence';

/// What the engine can do on this phone (the iPhone app's `OnDeviceStatus`).
enum AppleStatus {
  ready,
  needsDownload,
  needsIOS18,
  needsIOS26,
  unsupportedPair,
  deviceNotEligible,
  appleIntelligenceNotEnabled,
  modelNotReady,
  unavailable;

  bool get usable => this == ready || this == needsDownload;
}

/// The channel to the Swift side; a fake in tests.
abstract interface class AppleOnDevice {
  /// Apple Translation for [source] (`auto` allowed) to [target], language codes without scripts.
  Future<AppleStatus> translationStatus(String source, String target);
  Future<AppleStatus> intelligenceStatus();
  Future<List<String>> translate(
    List<String> texts,
    String source,
    String target,
  );
  Future<String> respond(String system, String user);
}

class ChannelAppleOnDevice implements AppleOnDevice {
  ChannelAppleOnDevice([MethodChannel? channel])
    : _ch =
          channel ??
          const MethodChannel('yorin_native_chrome/apple_translation');

  final MethodChannel _ch;

  Future<AppleStatus> _status(Map<String, Object?> args) async {
    try {
      final r = await _ch.invokeMapMethod<String, Object?>('status', args);
      final status = r?['status'] as String?;
      final reason = r?['reason'] as String?;
      return switch (status) {
        'ready' => AppleStatus.ready,
        'needsDownload' => AppleStatus.needsDownload,
        'needsIOS18' => AppleStatus.needsIOS18,
        'needsIOS26' => AppleStatus.needsIOS26,
        'unsupportedPair' => AppleStatus.unsupportedPair,
        'unavailable' => switch (reason) {
          'deviceNotEligible' => AppleStatus.deviceNotEligible,
          'appleIntelligenceNotEnabled' =>
            AppleStatus.appleIntelligenceNotEnabled,
          'modelNotReady' => AppleStatus.modelNotReady,
          _ => AppleStatus.unavailable,
        },
        _ => AppleStatus.unavailable,
      };
    } on MissingPluginException {
      return AppleStatus.unavailable;
    } on PlatformException {
      return AppleStatus.unavailable;
    }
  }

  @override
  Future<AppleStatus> translationStatus(String source, String target) =>
      _status({
        'kind': 'translation',
        'source': _base(source),
        'target': _base(target),
      });

  @override
  Future<AppleStatus> intelligenceStatus() => _status({'kind': 'intelligence'});

  @override
  Future<List<String>> translate(
    List<String> texts,
    String source,
    String target,
  ) async {
    try {
      final r = await _ch.invokeListMethod<String>('translate', {
        'texts': texts,
        'source': _base(source),
        'target': _base(target),
      });
      return r ?? texts;
    } on PlatformException catch (e) {
      throw TranslationException(
        TranslationErrorKind.unavailable,
        e.message ?? 'Apple Translation failed',
      );
    }
  }

  @override
  Future<String> respond(String system, String user) async {
    try {
      return await _ch.invokeMethod<String>('respond', {
            'system': system,
            'user': user,
          }) ??
          '';
    } on PlatformException catch (e) {
      throw TranslationException(
        TranslationErrorKind.unavailable,
        e.message ?? 'Apple Intelligence failed',
      );
    }
  }

  /// Apple Translation knows languages, not scripts: `sr-Latn` asks for Serbian and Yorin writes it in Latin.
  static String _base(String code) =>
      code == translationAuto ? code : translationBaseCode(code);
}

/// Apple Translation (iOS 18). The system downloads a language pair on first use and asks the user.
class AppleTranslationEngine extends TranslationEngine {
  AppleTranslationEngine(this.apple);

  final AppleOnDevice apple;

  @override
  String get engineId => 'apple';
  @override
  String get model => '';
  @override
  TranslationBatchOptions get batchOptions => const TranslationBatchOptions(
    maxChars: 6000,
    maxSegments: 100,
    contextLines: 0,
    separatorCost: 0,
  );
  @override
  int get concurrency => 1;

  @override
  Future<List<String>> translate(TranslationRequest r) =>
      apple.translate(r.texts, r.source, r.target);
}

/// Apple Intelligence (iOS 26): the on-device language model with the shared LLM prompt.
class AppleIntelligenceEngine extends TranslationEngine {
  AppleIntelligenceEngine(this.apple);

  final AppleOnDevice apple;

  @override
  String get engineId => 'apple';
  @override
  String get model => appleIntelligenceModel;
  // The model's context is small: smaller batches than a cloud model.
  @override
  TranslationBatchOptions get batchOptions => const TranslationBatchOptions(
    maxChars: 1800,
    maxSegments: 12,
    contextLines: 3,
    separatorCost: 0,
  );
  @override
  int get concurrency => 1;

  @override
  Future<void> prepare(String source, String target) async {
    final status = await apple.intelligenceStatus();
    if (status != AppleStatus.ready) {
      throw TranslationException(
        TranslationErrorKind.unavailable,
        appleStatusText(status),
      );
    }
  }

  @override
  Future<List<String>> translate(TranslationRequest r) async {
    final reply = await apple.respond(
      translationSystemPrompt(r.kind, r.source, r.target),
      translationUserMessage(r.texts, r.context),
    );
    final parsed = parseTranslationReply(reply, r.texts.length);
    if (parsed.texts == null) {
      throw TranslationException(
        TranslationErrorKind.badReply,
        "The on-device model's answer didn't match (${parsed.error!.name}).",
      );
    }
    return parsed.texts!;
  }
}

/// The English text the iPhone app shows for a status (engine errors; the screens use their own localised rows).
String appleStatusText(AppleStatus s) => switch (s) {
  AppleStatus.ready => 'Ready',
  AppleStatus.needsDownload => 'Download needed',
  AppleStatus.needsIOS18 => 'Needs iOS 18',
  AppleStatus.needsIOS26 => 'Needs iOS 26',
  AppleStatus.unsupportedPair => "This language pair isn't offered",
  AppleStatus.deviceNotEligible => "This device can't run Apple Intelligence",
  AppleStatus.appleIntelligenceNotEnabled =>
    'Turn on Apple Intelligence in Settings',
  AppleStatus.modelNotReady => 'The model is still downloading',
  AppleStatus.unavailable => "Apple Intelligence isn't available",
};
