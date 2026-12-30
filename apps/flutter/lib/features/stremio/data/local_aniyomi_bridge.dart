/// Aniyomi extensions on this device reaching the add-on pipeline, as the native `LocalAniyomiBridge`
/// (apps/ios/App/LocalExtensions/LocalAniyomiBridge.swift) and `LocalExtensionsHub.publishAnime`: the installed anime
/// extensions (only while extensions run here) become add-ons after the user's own (StremioHub.reload), and the
/// add-on client's requests to `yorin-local://aniyomi/…` are answered in process. `feature_overrides.dart` applies
/// [localAniyomiOverrides].
library;

import 'dart:convert';
import 'dart:io' show Platform;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;

import '../../../domain/media/media_http.dart';
import '../../../sources/mihon/mihon_models.dart';
import '../../../sources/mihon/mihon_sources.dart' show extensionHostProvider, mihonEnabledProvider;
import '../../sources/sources_catalog.dart' show mihonInstalledProvider;
import '../core/local_aniyomi_addons.dart';
import '../core/stremio_addons.dart';
import '../core/stremio_manifest.dart';
import 'stremio_hub.dart';

/// The installed anime extensions served as add-ons (native `publishAnime`: empty while the runtime is off or not in
/// the build).
final localAniyomiExtensionsProvider = Provider<List<MihonInstalledExtension>>((ref) {
  if (!ref.watch(mihonEnabledProvider)) return const [];
  return [
    for (final e in ref.watch(mihonInstalledProvider).value ?? const <MihonInstalledExtension>[])
      if (e.family == MihonFamily.anime) e,
  ];
});

/// The in-process add-on server; one per host, so its page sizes and video cache last.
final localAniyomiAddonsProvider = Provider<LocalAniyomiAddons>(
  (ref) => LocalAniyomiAddons(
    host: ref.watch(extensionHostProvider),
    extensions: () => ref.read(localAniyomiExtensionsProvider),
    deviceName: !Platform.isIOS ? 'device' : 'iPhone',
  ),
);

/// Native `LocalAniyomiBridge.addonRefs`: each anime extension as an enabled add-on (positions follow the user's own,
/// StremioHub.reload renumbers them).
List<StremioAddonRef> localAniyomiAddonRefs(List<MihonInstalledExtension> extensions) => [
      for (final (index, ext) in extensions.indexed)
        if (StremioManifest.parseText(jsonEncode(LocalAniyomiAddons.manifest(
          ext,
          deviceName: !Platform.isIOS ? 'device' : 'iPhone',
        )))
            case final manifest?)
          StremioAddonRef(
            manifestUrl: LocalAniyomiAddons.manifestUrl(ext.pkgName),
            manifest: manifest,
            needsSetup: false,
            position: index,
          ),
    ];

List<Override> get localAniyomiOverrides => [
      stremioLocalAddonsProvider.overrideWith((ref) => localAniyomiAddonRefs(ref.watch(localAniyomiExtensionsProvider))),
      stremioHttpProvider.overrideWith(
        (ref) => LocalAniyomiHttp(
          DioMediaHttp(),
          () => ref.read(mihonEnabledProvider) ? ref.read(localAniyomiAddonsProvider) : null,
        ),
      ),
    ];
