import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:yorin_extensions/yorin_extensions.dart';

import '../../data/settings/setting_keys.dart';
import '../../features/browse/browse_prefs.dart' show stringsSettingProvider;
import '../../data/settings/setting_value.dart' show SettingKind;
import '../../data/importer/legacy_settings_extra.dart' show LegacyExtraKeys;
import '../../data/settings/settings_providers.dart' show boolSettingProvider, settingsStoreProvider;
import '../../data/backup/models/source_preferences.dart';
import '../manga_source.dart';
import 'local_runtime.dart';
import 'mihon_cover_routing.dart';
import 'mihon_models.dart';
import 'mihon_source.dart';
import 'repository_keys.dart';
import '../hosted/server_hosted_sources.dart' show serverHostedProvider, serverHostedSourcesProvider;

/// Whether Mihon extensions can run here: Android, and iOS builds that link the extension runtime (iOS
/// `hub.isInBuild`; local_runtime.dart).
final mihonSupportedProvider = Provider<bool>((ref) => ref.watch(localRuntimeInfoProvider).hasVM);

/// "Run extensions on this iPhone/device" (iOS `LocalExtensionsHub.Keys.enabled`, `manga.localExtensions.enabled`).
/// On by default on both platforms (not beta: sources-everywhere step 1); a stored off still wins. Native iOS keeps
/// its own default until it ships the same change.
const _localExtensionsOnByDefault = BoolKey('manga.localExtensions.enabled', SettingKind.bool, true, synced: false);

/// The setting behind the switch on this platform.
BoolKey get localExtensionsEnabledKey => _localExtensionsOnByDefault;

/// The stored switch (iOS `hub.enabled`), shown even where the runtime is not in the build.
final localExtensionsEnabledProvider = Provider<bool>((ref) => ref.watch(boolSettingProvider(localExtensionsEnabledKey)));

/// Whether extensions run here now: in the build and turned on (iOS `guard enabled, isInBuild`).
final mihonEnabledProvider = Provider<bool>((ref) => ref.watch(mihonSupportedProvider) && ref.watch(localExtensionsEnabledProvider));

/// The extension host (the `yorin_extensions` plugin). Tests override it.
final extensionHostProvider = Provider<ExtensionHost>((ref) => MethodChannelExtensionHost());

/// How many times the host has said its extensions changed (`{type: "extensions"}`: its first load, a package
/// installed, updated or removed, a trust change). One listener for the life of the app, so no change is lost between
/// the old listener's cancel and the new one's listen when [mihonSourceInfosProvider] reloads itself.
final extensionHostChangesProvider = NotifierProvider<ExtensionHostChanges, int>(ExtensionHostChanges.new);

class ExtensionHostChanges extends Notifier<int> {
  @override
  int build() {
    final changes = ref.read(extensionHostProvider).events().where((e) => e.type == 'extensions').listen(
          (_) => state++,
          onError: (_) {},
        );
    ref.onDispose(changes.cancel);
    return 0;
  }
}

/// The sources of the installed extensions, as the host lists them; empty where extensions don't run.
final mihonSourceInfosProvider = FutureProvider<List<MihonSourceInfo>>((ref) async {
  if (!ref.watch(mihonEnabledProvider)) return const [];
  // Native `reconcileInstalled`: after the runtime starts, the host's list wins. Watched here, not invalidated by the
  // runtime's notifier, which this provider depends on (through [mihonEnabledProvider]).
  ref.watch(localRuntimeInfoProvider.select((info) => info.started));
  final host = ref.watch(extensionHostProvider);
  // Native's package receiver: a shared extension installed, updated or removed as its own app, a trust change, or the
  // host's first load (`{type: "extensions"}`) makes the host list its extensions again.
  ref.watch(extensionHostChangesProvider);
  if (defaultTargetPlatform == TargetPlatform.android) {
    // The repositories decide which extensions are trusted (native `TrustExtension`): the host is told before it
    // lists anything, so shared extensions signed by an added repository load at once.
    // Each repository goes with the signing key kept beside its address (native's `extension_store` row), so one added
    // offline, or restored from a backup, is trusted as it was. The content-warning filter goes the same way: native
    // loads an extension only when its warning is allowed, and only while "apply to installed" is on.
    final urls = ref.watch(stringsSettingProvider(SettingKeys.localExtensionRepositories));
    final keys = ref.watch(stringsSettingProvider(SettingKeys.localExtensionRepositoryKeys));
    try {
      await host.result('configure', {
        'repositories': repositoriesForHost(urls, keys),
        'allowedContentWarnings': ref.watch(allowedContentWarningsProvider),
      });
    } on ExtensionHostException catch (_) {
      // An older host: its private extensions load as before.
    }
    await _handOverImportedTrust(ref, host);
  }
  try {
    return mihonObjects(await host.result('sources')).map(MihonSourceInfo.fromJson).toList();
  } on ExtensionHostException catch (e) {
    if (e.isUnsupported) return const [];
    rethrow;
  }
});

/// The content warnings extensions may have (native `SourcePreferences.enabledContentWarnings`).
final enabledContentWarningsProvider = Provider<Set<String>>(
  (ref) => ref.watch(stringsSettingProvider(SettingKeys.enabledContentWarnings)).toSet(),
);

/// What the host loads and installs: the enabled warnings while "apply to installed" is on, else everything (null),
/// as native's `enabledContentWarnings.takeIf { applyContentWarningsToInstalled }`.
final allowedContentWarningsProvider = Provider<List<String>?>((ref) {
  if (!ref.watch(boolSettingProvider(SettingKeys.applyContentWarningsToInstalled))) return null;
  return ref.watch(enabledContentWarningsProvider).toList()..sort();
});

/// The extensions' `memo` state, kept across rebuilds of [mihonSourcesProvider].
final mihonMemosProvider = Provider<MihonMemos>((ref) => MihonMemos());

/// Every manga source of every installed Mihon extension; empty until they have loaded and off Android. Registered in
/// `sourceFamiliesProvider`.
final mihonSourcesProvider = Provider<List<MangaSource>>((ref) {
  final infos = ref.watch(mihonSourceInfosProvider).value ?? const [];
  final host = ref.watch(extensionHostProvider);
  final memos = ref.watch(mihonMemosProvider);
  final sources = [
    for (final info in infos)
      if (!info.isAnime && !info.novel) MihonSource(info, host, memos: memos),
    // Kotatsu sources installed on a connected Yorin server.
    for (final (:info, :host) in ref.watch(serverHostedSourcesProvider))
      if (!info.novel) MihonSource(info, host, memos: memos),
  ];
  MihonCoverRouting.shared.set(sources);
  return sources;
});

/// Installing and removing extensions; each change reloads [mihonSourceInfosProvider].
final mihonExtensionsProvider = Provider<MihonExtensions>(
  (ref) => MihonExtensions(
    ref.watch(extensionHostProvider),
    // An extension installed on a Yorin server is removed there.
    uninstallOnServer: (pkg) async {
      final hosted = ref.read(serverHostedProvider.notifier);
      if (hosted.serverOf(pkg) == null) return false;
      await hosted.uninstall(pkg);
      return true;
    },
    onChanged: () => ref.invalidate(mihonSourceInfosProvider),
    allowedContentWarnings: () => ref.read(allowedContentWarningsProvider),
    onRepositoryRead: (url, key, name) async {
      // Native stores the store's key and name with its row when the index is read (before or as it is added).
      Future<void> keep(StringsKey setting, String? value) async {
        if (value == null || value.isEmpty) return;
        final notifier = ref.read(stringsSettingProvider(setting).notifier);
        final lines = ref.read(stringsSettingProvider(setting));
        final next = withRepositoryKey(lines, url, value);
        if (next.join('\n') != lines.join('\n')) await notifier.set(next);
      }

      await keep(SettingKeys.localExtensionRepositoryKeys, key);
      await keep(SettingKeys.localExtensionRepositoryNames, name);
    },
    // iOS `hub.unsupported`: a refused install marks the extension "Not supported on iPhone yet"; a good one clears it.
    onInstallResult: (pkg, refusal) => setLocalUnsupported(ref, pkg, refusal),
  ),
);

class MihonExtensions {
  MihonExtensions(
    this.host, {
    required this.onChanged,
    this.onInstallResult,
    this.allowedContentWarnings,
    this.onRepositoryRead,
    this.uninstallOnServer,
  });

  final ExtensionHost host;

  /// Removes [pkg] on the Yorin server that has it; false when no server does.
  final Future<bool> Function(String pkg)? uninstallOnServer;
  final void Function() onChanged;

  /// The warnings the host may load (null: all), sent with each install as native's loader checks them.
  final List<String>? Function()? allowedContentWarnings;

  /// A repository's index was read: its address and the signing key it answered, to keep with its address.
  final Future<void> Function(String url, String? signingKey, String name)? onRepositoryRead;

  /// After an install of a known package: null when it installed, else why the host can't run it here.
  final Future<void> Function(String pkg, String? refusal)? onInstallResult;

  /// The repository at [url] (`repo.json`, `index.min.json` or a store index). On iOS the host answers from its last
  /// listing while the runtime is stopped; [fresh] starts it and fetches the index again (iOS
  /// `LocalExtensionsHub.refresh`).
  Future<MihonRepository> repository(String url, {bool fresh = false}) async {
    final repository = MihonRepository.fromJson(mihonObject(await host.result('repo', {'url': url, if (fresh) 'fresh': true})));
    await onRepositoryRead?.call(url, repository.signingKey, repository.name);
    return repository;
  }

  Future<List<MihonInstalledExtension>> installed() async =>
      mihonObjects(await host.result('installed')).map(MihonInstalledExtension.fromJson).toList();

  /// Installs [extension] from [repository], trusting the repository's signing key.
  Future<MihonInstalledExtension> install(
    MihonAvailableExtension extension, {
    required MihonRepository repository,
    Set<String> trustedExtensions = const {},
    String? installer,
  }) =>
      installApk(
        apkUrl: extension.apkUrl,
        pkgName: extension.pkg,
        signingKeys: [?repository.signingKey],
        trustedExtensions: trustedExtensions,
        installer: installer,
      );

  /// Installs the APK at [apkUrl] (or the local file [path]). It loads only when signed by one of [signingKeys] or
  /// trusted as `pkg:versionCode:signature` in [trustedExtensions]; refusals throw the host's reason code
  /// (`unsigned`, `untrusted`, `unsupportedLibVersion`, …).
  Future<MihonInstalledExtension> installApk({
    String? apkUrl,
    String? path,
    String? pkgName,
    List<String> signingKeys = const [],
    Set<String> trustedExtensions = const {},
    String? installer,
  }) async {
    final Object? result;
    try {
      result = await host.result('install', {
        'apkUrl': ?apkUrl,
        'path': ?path,
        'pkgName': ?pkgName,
        'signingKeys': signingKeys,
        'trustedExtensions': trustedExtensions.toList(),
        // Native `ExtensionInstaller.installApk`: absent means a private copy (the account's silent restore).
        'installer': ?installer,
        if (allowedContentWarnings case final allowed?) 'allowedContentWarnings': allowed(),
      });
    } on ExtensionHostException catch (e) {
      if (pkgName != null && localUnsupportedCodes.contains(e.code)) await onInstallResult?.call(pkgName, e.message);
      rethrow;
    }
    if (pkgName != null) await onInstallResult?.call(pkgName, null);
    onChanged();
    return MihonInstalledExtension.fromJson(mihonObject(result));
  }

  /// Native `ExtensionInstaller.uninstallApk`: a private copy is deleted; a shared extension (its own app) opens
  /// Android's uninstall, and answers true then. The package broadcast removes it from the list once confirmed.
  Future<bool> uninstall(String pkgName) async {
    if (await uninstallOnServer?.call(pkgName) ?? false) {
      onChanged();
      return false;
    }
    final answer = await host.result('uninstall', {'pkgName': pkgName});
    onChanged();
    return answer == 'system';
  }

  /// Native `ExtensionManager.trust`: trusts this version of an untrusted extension; the host loads it again.
  Future<void> trust(MihonInstalledExtension extension) async {
    final signature = extension.signatureHash;
    if (signature == null) return;
    await host.result('trust', {
      'pkgName': extension.pkgName,
      'versionCode': extension.versionCode,
      'signatureHash': signature,
    });
    onChanged();
  }

  /// Android's App info page of a shared extension (native ExtensionDetailsScreen `onClickAppInfo`).
  Future<void> appInfo(String pkgName) => host.result('appInfo', {'pkgName': pkgName});

  /// Whether Android lets this app install apps ("Install unknown apps"); native's extension list warns when it does not
  /// and the chosen installer needs it.
  Future<bool> canInstallPackages() async => await host.result('canInstallPackages', const {}) == true;

  /// Opens Android's "Install unknown apps" page for this app (native `launchRequestPackageInstallsPermission`).
  Future<void> openInstallPermission() async {
    await host.result('openInstallPermission', const {});
  }

  /// Native `ExtensionDetailsViewModel.clearCookies`: removes the cookies kept for the extension's sources; answers how
  /// many were removed.
  Future<int> clearCookies(String pkgName) async {
    final answer = await host.result('clearCookies', {'pkgName': pkgName});
    return answer is int ? answer : 0;
  }

  /// Native "Revoke trusted unknown extensions" (`TrustExtension.revokeAll`).
  Future<void> revokeTrust() async {
    await host.result('trust', {'revokeAll': true});
    onChanged();
  }

  /// Native `PreferenceRestorer.restoreSource`: writes a backup's per-source preferences (field 105) into each
  /// source's own preferences. A value is written only over nothing or over a value of its own type. Answers how many
  /// values were written.
  Future<int> restoreSourcePreferences(List<BackupSourcePreferences> sources) async {
    final written = await host.result('restoreSourcePreferences', {'sources': sourcePreferencesJson(sources)});
    return (written as num?)?.toInt() ?? 0;
  }

  /// The settings of source [id] the account may carry (native `AndroidSetupDevice.sourcePrefs`: every stored value
  /// of its own preferences but the ones named like a secret).
  Future<Map<String, Object?>> sourceSettings(String id) async =>
      mihonObject(await host.result('sourceSettings', {'id': id}));

  /// Writes an account row's `settings` into source [id]'s preferences (native `writeSourcePrefs`).
  Future<void> writeSourceSettings(String id, Map<String, Object?> settings) async {
    if (settings.isEmpty) return;
    await host.result('sourceSettings', {'id': id, 'set': settings});
  }
}

/// A backup's source preferences as the host takes them: `[{sourceKey, prefs: [{key, type, value}]}]`.
List<Map<String, Object?>> sourcePreferencesJson(List<BackupSourcePreferences> sources) => [
      for (final source in sources)
        {
          'sourceKey': source.sourceKey,
          'prefs': [
            for (final pref in source.prefs)
              {
                'key': pref.key,
                ...switch (pref.value) {
                  BackupIntPreference(:final value) => {'type': 'int', 'value': value},
                  BackupLongPreference(:final value) => {'type': 'long', 'value': value},
                  BackupFloatPreference(:final value) => {'type': 'float', 'value': value},
                  BackupStringPreference(:final value) => {'type': 'string', 'value': value},
                  BackupBoolPreference(:final value) => {'type': 'boolean', 'value': value},
                  BackupStringSetPreference(:final value) => {'type': 'stringSet', 'value': value},
                },
              },
          ],
        },
    ];

/// The extensions the native Android app trusted (`pkg:versionCode:signatureHash`, kept by the importer) go to the
/// host once; each is dropped from the pending list as the host takes it.
Future<void> _handOverImportedTrust(Ref ref, ExtensionHost host) async {
  final store = ref.read(settingsStoreProvider).value;
  if (store == null) return;
  final pending = store.get(LegacyExtraKeys.pendingTrusted);
  if (pending.isEmpty) return;
  final left = <String>[];
  for (final entry in pending) {
    final parts = entry.split(':');
    final version = parts.length == 3 ? int.tryParse(parts[1]) : null;
    if (version == null) continue;
    try {
      await host.result('trust', {'pkgName': parts[0], 'versionCode': version, 'signatureHash': parts[2]});
    } on ExtensionHostException catch (_) {
      left.add(entry);
    }
  }
  await store.set(LegacyExtraKeys.pendingTrusted, left);
}
