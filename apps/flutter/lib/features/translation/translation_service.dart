/// Wires the translation engine for the app: the engine for the chosen mode, the key store, the cache and the
/// on-device models. UI reads the settings through `stringSettingProvider(TranslationKeys.…)` and friends.
library;

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' show PlatformDispatcher;

import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:yorin_llama/yorin_llama.dart';

import '../../data/settings/settings_providers.dart' show settingsStoreProvider;
import '../../data/translation/book_translation.dart';
import '../../data/translation/device_model_store.dart';
import '../../data/translation/manga_ocr_mlkit.dart';
import '../../data/translation/manga_render.dart';
import '../../data/translation/manga_translation.dart';
import '../../data/translation/player_translation_host.dart';
import '../../data/translation/subtitle_translation.dart';
import '../../data/translation/translation_cache.dart';
import '../../data/translation/translation_engines.dart';
import '../../data/translation/translation_http.dart';
import '../../data/translation/translation_llama.dart';
import '../../data/translation/translation_ondevice.dart';
import '../../data/translation/translation_secrets.dart';
import '../../data/translation/manga_ocr_vision.dart';
import '../../data/translation/translation_apple.dart';
import '../../data/translation/translation_settings.dart';
import '../../data/translation/translator.dart';
import '../../domain/translation/device_models.dart';
import '../../domain/translation/languages.dart';
import '../../domain/translation/providers.dart';
import '../browse/browse_prefs.dart' show boolPrefProvider, intSettingProvider;
import '../settings/settings_keys.dart';
import '../settings/settings_providers.dart';

final translationKeyStoreProvider = Provider<TranslationKeyStore>((ref) => SecureTranslationKeyStore());

final translationTransportProvider = Provider<TranslationTransport>((ref) => DioTranslationTransport());

final onDeviceBackendProvider = Provider<OnDeviceBackend>((ref) => MlKitBackend());

/// Apple Translation and Apple Intelligence on iPhone; null elsewhere.
final appleOnDeviceProvider = Provider<AppleOnDevice?>((ref) => Platform.isIOS ? ChannelAppleOnDevice() : null);

/// The downloaded AI models, in app data (`<support>/translation-models`), not the cache.
final deviceModelStoreProvider = Provider<DeviceModelStore>((ref) {
  final store = DeviceModelStore(
    directory: getApplicationSupportDirectory().then((d) => Directory(p.join(d.path, 'translation-models'))),
  );
  // No app data folder (tests): nothing is downloaded.
  unawaited(store.load().catchError((Object _) {}));
  ref.onDispose(store.dispose);
  return store;
});

/// At launch: a chosen model no longer in the catalogue goes back to `""` (the system engine), and the store's first
/// load deletes the files of such models.
Future<void> tidyDeviceModels(ProviderContainer c) async {
  final settings = await c.read(settingsStoreProvider.future);
  final chosen = settings.get(TranslationKeys.deviceModel);
  if (chosen.isNotEmpty && chosen != appleIntelligenceModel && deviceModel(chosen) == null) await settings.set(TranslationKeys.deviceModel, '');
  await c.read(deviceModelStoreProvider).ensureLoaded();
}

/// What this device can run: memory (MB), and whether the CPU has the dot product instructions the Android build
/// uses. `available` is false where the llama.cpp library is not in the build (Android x86, desktop).
class DeviceModelSupport {
  const DeviceModelSupport({required this.available, required this.memoryMB, required this.physical, this.ios = false});

  const DeviceModelSupport.none() : available = false, memoryMB = 0, physical = false, ios = false;

  final bool available;
  final int memoryMB;

  /// A real device (not the simulator or an emulator); Metal is used only there.
  final bool physical;

  /// iOS, where the 4B models need 8 GB ([deviceModelMinMemoryGB]).
  final bool ios;

  /// The memory [m] needs here, in GB.
  int minMemoryGB(DeviceModel m) => deviceModelMinMemoryGB(m, ios: ios);

  /// A device sold with N GB reports a little less (the system keeps some): 90 % of N GB counts as N.
  bool supports(DeviceModel m) => available && memoryMB >= minMemoryGB(m) * 1024 * 0.9;
}

final deviceModelSupportProvider = FutureProvider<DeviceModelSupport>((ref) async {
  if (!(Platform.isIOS || Platform.isAndroid) || !YorinLlama.available) return const DeviceModelSupport.none();
  final info = DeviceInfoPlugin();
  if (Platform.isIOS) {
    final i = await info.iosInfo;
    return DeviceModelSupport(available: true, memoryMB: i.physicalRamSize, physical: i.isPhysicalDevice, ios: true);
  }
  final a = await info.androidInfo;
  var dotprod = false;
  try {
    dotprod = File('/proc/cpuinfo').readAsStringSync().contains('asimddp');
  } on FileSystemException {
    dotprod = false;
  }
  return DeviceModelSupport(available: dotprod, memoryMB: a.physicalRamSize, physical: a.isPhysicalDevice);
});

final localModelRuntimeProvider = Provider<LocalModelRuntime>((ref) {
  final runtime = LlamaRuntime();
  // Every layer on the GPU (Metal) on a real iPhone; the simulator and Android run on the CPU.
  LlamaRuntime.gpuLayers = () async {
    final support = await ref.read(deviceModelSupportProvider.future);
    return Platform.isIOS && support.physical ? -1 : 0;
  };
  ref.onDispose(() => unawaited(runtime.unload()));
  return runtime;
});

final translationCacheProvider = Provider<TranslationCache>((ref) {
  final dir = Completer<Directory>();
  getApplicationCacheDirectory().then((d) => dir.complete(Directory(p.join(d.path, 'translation'))));
  return _LazyCache(dir.future);
});

class _LazyCache implements TranslationCache {
  _LazyCache(Future<Directory> dir) : _inner = dir.then(DiskTranslationCache.new);
  final Future<DiskTranslationCache> _inner;

  @override
  Future<String?> get(String key) async => (await _inner).get(key);
  @override
  Future<void> put(String key, String value) async => (await _inner).put(key, value);
  @override
  Future<int> sizeBytes() async => (await _inner).sizeBytes();
  @override
  Future<void> clear() async => (await _inner).clear();
}

final translatorProvider = Provider<Translator>((ref) => Translator(cache: ref.watch(translationCacheProvider)));

/// The target language: the setting, or the app language when it is empty.
final translationTargetProvider = Provider<String>((ref) {
  final t = ref.watch(stringSettingProvider(TranslationKeys.target));
  if (t.isNotEmpty) return t;
  final app = ref.watch(stringSettingProvider(AppSettingKeys.appLanguage));
  return translationAppTarget(app.isNotEmpty ? app : PlatformDispatcher.instance.locale.toLanguageTag());
});

/// Which engine a request uses.
class TranslationEngineChoice {
  const TranslationEngineChoice({
    required this.mode,
    this.providerId = '',
    this.model = '',
    this.baseUrl = '',
    this.deviceModel = '',
  });

  /// `online`, `device` or `key`.
  final String mode;
  final String providerId;
  final String model;
  final String baseUrl;

  /// `translation.deviceModel`: an AI model id for "On device", `""` for the system engine.
  final String deviceModel;

  TranslationEngineChoice withMode(String mode) => TranslationEngineChoice(
    mode: mode,
    providerId: providerId,
    model: model,
    baseUrl: baseUrl,
    deviceModel: deviceModel,
  );
}

/// The engine settings now in force.
final translationChoiceProvider = Provider<TranslationEngineChoice>((ref) {
  return TranslationEngineChoice(
    mode: ref.watch(stringSettingProvider(TranslationKeys.mode)),
    providerId: ref.watch(stringSettingProvider(TranslationKeys.provider)),
    model: ref.watch(stringSettingProvider(TranslationKeys.model)),
    baseUrl: ref.watch(stringSettingProvider(TranslationKeys.baseUrl)),
    deviceModel: ref.watch(stringSettingProvider(TranslationKeys.deviceModel)),
  );
});

class TranslationEngineFactory {
  TranslationEngineFactory(this.keys, this.http, this.device, {this.models, this.runtime, this.apple});

  final TranslationKeyStore keys;
  final TranslationTransport http;
  final OnDeviceBackend device;
  final DeviceModelStore? models;
  final LocalModelRuntime? runtime;

  /// Apple's engines on iPhone, null on other platforms.
  final AppleOnDevice? apple;

  Future<TranslationEngine> create(TranslationEngineChoice c) async {
    switch (c.mode) {
      case 'device':
        final m = deviceModel(c.deviceModel);
        final store = models;
        if (m != null && store != null && runtime != null) {
          await store.ensureLoaded();
          return DeviceModelEngine(runtime!, m, store.isDownloaded(m.id) ? await store.pathOf(m.id) : null);
        }
        final apple = this.apple;
        if (apple != null) {
          if (c.deviceModel == appleIntelligenceModel) return AppleIntelligenceEngine(apple);
          // Apple Translation needs iOS 18; before that ML Kit stands in.
          if (m == null) {
            final status = await apple.translationStatus(translationAuto, 'en');
            if (status != AppleStatus.needsIOS18 && status != AppleStatus.unavailable) return AppleTranslationEngine(apple);
          }
        }
        return MlKitEngine(device);
      case 'key':
        final provider = translationProvider(c.providerId);
        if (provider == null || provider.mode != 'key') {
          throw const TranslationException(TranslationErrorKind.unsupported, 'Pick an AI provider');
        }
        final key = await keys.read(provider.id) ?? '';
        if (provider.key == 'required' && key.isEmpty) {
          throw TranslationException(TranslationErrorKind.auth, 'Add a ${provider.name} key');
        }
        if (provider.family == 'deepl') return DeepLEngine(http, key: key);
        return LlmEngine(http, provider, key: key, baseUrl: c.baseUrl, model: c.model);
      default:
        return GoogleFreeEngine(http);
    }
  }
}

final translationEngineFactoryProvider = Provider<TranslationEngineFactory>(
  (ref) => TranslationEngineFactory(
    ref.watch(translationKeyStoreProvider),
    ref.watch(translationTransportProvider),
    ref.watch(onDeviceBackendProvider),
    models: ref.read(deviceModelStoreProvider),
    runtime: ref.watch(localModelRuntimeProvider),
    apple: ref.watch(appleOnDeviceProvider),
  ),
);

/// Subtitle translation for the player (`PlayerDeps.translation`).
final playerTranslationHostProvider = Provider<PlayerTranslationHost>((ref) {
  final factory = ref.watch(translationEngineFactoryProvider);
  return PlayerTranslationHost(
    subtitles: SubtitleTranslator(ref.watch(translatorProvider)),
    engineFor: (mode) {
      return factory.create(ref.read(translationChoiceProvider).withMode(mode));
    },
    release: () => unawaited(ref.read(localModelRuntimeProvider).unload()),
    selectWhenReady: () => ref.read(boolPrefProvider(TranslationKeys.subtitlesSelectWhenReady)),
    saveWithDownloads: () => ref.read(boolPrefProvider(TranslationKeys.subtitlesSaveWithDownloads)),
    directory: () async => Directory(p.join((await getApplicationSupportDirectory()).path, 'translated-subtitles')),
  );
});

/// Chapter translation for the book reader (`NovelReaderDeps.translation`).
final novelTranslationHostProvider = Provider<NovelTranslationHost>((ref) {
  final factory = ref.watch(translationEngineFactoryProvider);
  return NovelTranslationHost(
    books: BookTranslator(ref.watch(translatorProvider)),
    engineFor: (mode) {
      return factory.create(ref.read(translationChoiceProvider).withMode(mode));
    },
    release: () => unawaited(ref.read(localModelRuntimeProvider).unload()),
    ahead: () => ref.read(intSettingProvider(TranslationKeys.booksAhead)),
    show: () => ref.read(stringSettingProvider(TranslationKeys.booksShow)),
    setShow: (v) => ref.read(stringSettingProvider(TranslationKeys.booksShow).notifier).set(v),
    rtl: (code) => translationLanguage(code)?.rtl ?? false,
  );
});

final mangaOcrProvider = Provider<MangaOcr>((ref) {
  // iPhone reads pages with Vision (any language, as native); Android keeps ML Kit.
  if (Platform.isIOS) return VisionMangaOcr();
  final ocr = MlKitMangaOcr();
  ref.onDispose(ocr.close);
  return ocr;
});

final mangaRendererProvider = Provider<MangaRenderer>((ref) => const FlutterMangaRenderer());

/// Recognised text and translated pages, under the translation cache (cleared with it).
final mangaPageStoreProvider = Provider<MangaPageStore>((ref) {
  final dir = Completer<Directory>();
  getApplicationCacheDirectory().then((d) => dir.complete(Directory(p.join(d.path, 'translation', 'pages'))));
  return _LazyPageStore(dir.future);
});

class _LazyPageStore implements MangaPageStore {
  _LazyPageStore(Future<Directory> dir) : _inner = dir.then(DiskMangaPageStore.new);
  final Future<DiskMangaPageStore> _inner;

  @override
  Future<MangaOcrResult?> readOcr(String key) async => (await _inner).readOcr(key);
  @override
  Future<void> writeOcr(String key, MangaOcrResult result) async => (await _inner).writeOcr(key, result);
  @override
  Future<Uint8List?> readPage(String key) async => (await _inner).readPage(key);
  @override
  Future<void> writePage(String key, Uint8List png) async => (await _inner).writePage(key, png);
}

/// Page translation for the comic reader.
final mangaTranslationHostProvider = Provider<MangaTranslationHost>((ref) {
  final factory = ref.watch(translationEngineFactoryProvider);
  return MangaTranslationHost(
    pages: MangaPageTranslator(
      translator: ref.watch(translatorProvider),
      ocr: ref.watch(mangaOcrProvider),
      renderer: ref.watch(mangaRendererProvider),
      store: ref.watch(mangaPageStoreProvider),
    ),
    engineFor: (mode) {
      return factory.create(ref.read(translationChoiceProvider).withMode(mode));
    },
    release: () => unawaited(ref.read(localModelRuntimeProvider).unload()),
    style: () => MangaStyle(
      font: ref.read(stringSettingProvider(TranslationKeys.mangaFont)),
      textCase: ref.read(stringSettingProvider(TranslationKeys.mangaTextCase)),
      size: ref.read(intSettingProvider(TranslationKeys.mangaSize)),
      colors: ref.read(stringSettingProvider(TranslationKeys.mangaColors)),
    ),
    minConfidence: () => ref.read(doubleSettingProvider(TranslationKeys.mangaMinConfidence)),
    fastOcr: () => ref.read(stringSettingProvider(TranslationKeys.mangaOcr)) == 'fast',
    ahead: () => ref.read(intSettingProvider(TranslationKeys.mangaAhead)),
    blur: () => ref.read(boolPrefProvider(TranslationKeys.mangaBlur)),
    setBlur: (v) => ref.read(boolPrefProvider(TranslationKeys.mangaBlur).notifier).set(v),
  );
});
