import 'dart:async';
import 'dart:io';
import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/foundation.dart' show TargetPlatform, defaultTargetPlatform;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../data/settings/setting_keys.dart';
import '../../data/settings/settings_providers.dart' show settingsStoreProvider;
import '../runtime/runtime_providers.dart' show sharedJsCookieJarProvider, sourceResilienceProvider;
import 'resilient_js_transport.dart';

import '../manga_source.dart';
import '../mihon/mihon_sources.dart' show extensionHostProvider, mihonEnabledProvider;
import 'host_js_transport.dart';
import 'js_engine.dart';
import 'js_extension_manager.dart';
import 'js_http.dart';
import 'js_preferences.dart';
import 'js_runtime.dart';
import 'js_shim_scripts.dart';
import 'js_webview.dart';
import '../media/source_shims.dart';
import '../novel/novel_source_manager.dart' show NovelRuntimeAssets;
import 'js_transport.dart';
import 'network_guard.dart';

/// The app's JS engines (QuickJS on Android, JavaScriptCore on iOS). Tests override it.
final jsEnginesProvider = Provider<JsEngines>((ref) => FlutterJsEngines());

/// Where installed extensions and their settings live: `<app support>/js-extensions` and `.../js-preferences`.
final jsStorageDirectoryProvider = FutureProvider<Directory>((ref) async => getApplicationSupportDirectory());

/// The transport source requests go through: guarded against private and loopback addresses. Its cookies are the
/// shared store the WebView, media and novel sources use once it has loaded (the extension manager waits for it).
///
/// On Android a site behind a Cloudflare challenge goes through the extension host's OkHttp client instead (the shared
/// cookie jar and the Cloudflare interceptor), as the native Android app's JS runtime sends every request through its
/// own client; the rest of the requests stay on the direct client, which is much faster than a platform-channel hop.
final jsTransportProvider = Provider<JsHttpTransport>((ref) {
  final resilience = ref.watch(sourceResilienceProvider);
  final cookies = ref.watch(sharedJsCookieJarProvider).value;
  if (defaultTargetPlatform == TargetPlatform.android && ref.watch(mihonEnabledProvider)) {
    return ResilientJsTransport(
      HostJsTransport(host: ref.watch(extensionHostProvider), direct: DioJsTransport(cookies: cookies)),
      resilience: resilience,
    );
  }
  return ResilientJsTransport(DioJsTransport(cookies: cookies), resilience: resilience);
});

/// Repository indexes and script downloads: URLs the user added, so not guarded (as on iOS).
final jsRepoTransportProvider = Provider<JsHttpTransport>((ref) => DioJsTransport(guard: NetworkGuard.none));

/// Runs `__host.webview` pages. The app overrides it with the WebView-backed runner (`app_services.dart`); without one
/// a script that asks for a WebView fails in words.
final jsWebViewRunnerProvider = Provider<JsWebViewRunner?>((ref) => null);

/// The visible Cloudflare step of the shim sources; the app overrides it with the in-app browser.
final jsCloudflareSolverProvider = Provider<JsCloudflareSolver?>((ref) => null);

/// Secret state of the shim sources (the keychain prefixes), read once from secure storage.
final jsSecretStoreProvider = FutureProvider<JsSecretStore>((ref) => SecureJsSecretStore.open());

/// The verified scripts of the manga shim extensions (the shims and the novel runtime's prelude and vendor).
final jsShimScriptsProvider = FutureProvider<JsShimScripts>((ref) async {
  final novel = await NovelRuntimeAssets.load();
  return JsShimScripts(shims: await SourceShims.load(), novelPrelude: novel.prelude, novelVendor: novel.vendor);
});

final jsExtensionManagerProvider = FutureProvider<JsExtensionManager>((ref) async {
  final root = await ref.watch(jsStorageDirectoryProvider.future);
  // The shared cookie jar first, so the transport below is built with it.
  await ref.watch(sharedJsCookieJarProvider.future);
  final preferences = <int, JsPreferenceStore>{};
  final secrets = await ref.watch(jsSecretStoreProvider.future);
  JsShimScripts? shimScripts;
  try {
    shimScripts = await ref.watch(jsShimScriptsProvider.future);
  } catch (e) {
    // A build without the shims: those extensions are listed as broken, the rest work.
    shimScripts = null;
  }
  final manager = JsExtensionManager(
    shimScripts: shimScripts,
    directory: Directory(p.join(root.path, 'js-extensions')),
    repoTransport: ref.watch(jsRepoTransportProvider),
    environment: JsEnvironment(
      engines: ref.watch(jsEnginesProvider),
      transport: ref.watch(jsTransportProvider),
      preferences: (id) => preferences.putIfAbsent(
        id,
        () => FileJsPreferenceStore(File(p.join(root.path, 'js-preferences', '$id.json'))),
      ),
      webView: ref.watch(jsWebViewRunnerProvider),
      secrets: secrets,
      solveCloudflare: ref.watch(jsCloudflareSolverProvider),
      acceptLanguage: acceptLanguageHeader([
        for (final locale in PlatformDispatcher.instance.locales) locale.toLanguageTag(),
      ]),
    ),
  );
  ref.onDispose(manager.dispose);
  await manager.load();
  unawaited(_syncRepositorySetting(ref, manager));
  return manager;
});

/// The JavaScript repositories are also a setting (`extension_repos`, iOS `extensionRepositories`), which backups
/// and the legacy importer fill: the manager adds the ones it lacks, and the setting learns the manager's.
Future<void> _syncRepositorySetting(Ref ref, JsExtensionManager manager) async {
  try {
    final store = await ref.read(settingsStoreProvider.future);
    final listed = store.get(SettingKeys.extensionRepositories);
    for (final url in listed) {
      if (manager.state.repositories.contains(url)) continue;
      try {
        await manager.addRepository(url);
      } catch (_) {
        // A repository that can't be read now is tried again at the next start.
      }
    }
    final missing = [for (final r in manager.state.repositories) if (!listed.contains(r)) r];
    if (missing.isNotEmpty) await store.set(SettingKeys.extensionRepositories, [...listed, ...missing]);
  } catch (_) {
    // No settings store (tests): nothing to sync.
  }
}

/// The extensions' state: installed, broken, available and the repositories.
final jsExtensionsProvider = StreamProvider<JsExtensionsState>((ref) async* {
  final manager = await ref.watch(jsExtensionManagerProvider.future);
  yield manager.state;
  yield* manager.changes;
});

/// Every source of every installed JS extension; empty until they have loaded. Registered in
/// `sourceFamiliesProvider`.
final jsSourcesProvider = Provider<List<MangaSource>>(
  (ref) => ref.watch(jsExtensionsProvider).value?.sources ?? const [],
);
