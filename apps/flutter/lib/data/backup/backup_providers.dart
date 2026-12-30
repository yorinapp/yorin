import 'dart:io' show Platform;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../db/providers.dart';
import '../../sources/runtime/aix/aix_sources.dart' show aidokuSourceListsKey;
import '../../sources/runtime/runtime_providers.dart' show aixRuntimeProvider;
import '../../sources/hosted/hosted_sources.dart' show HostedFormats;
import '../../sources/mihon/mihon_sources.dart' show mihonExtensionsProvider;
import '../settings/settings_providers.dart';
import 'backup_codec.dart';
import 'backup_service.dart';

/// The platform the backup is written on (`Platform.operatingSystem`). Tests override it to get
/// the iOS or Android codec on a host machine.
final backupOperatingSystemProvider = Provider<String>(
  (ref) => Platform.operatingSystem,
);

/// The backup codec for this device: `shiori-ios` on iOS, `shiori-android` on Android. Reading it
/// on any other platform throws an [ArgumentError], since no app id exists for it.
final backupCodecProvider = Provider<BackupCodec>(
  (ref) => BackupCodec(
    appId: backupAppIdFor(ref.watch(backupOperatingSystemProvider)),
  ),
);

/// The Binge queue's store, once the reading-plan feature provides one (it overrides this); null until then, and
/// backups then carry no queue.
final bingeQueueStoreProvider = Provider<BingeQueueStore?>((ref) => null);

/// Yorin's saved CloudStream repositories (Android only; overridden there). Null on iOS, which skips 7705.
final cloudStreamRepoStoreProvider = Provider<CloudStreamRepoStore?>(
  (ref) => null,
);

/// The device's manga repo lists: the JavaScript repos in the settings store, once it is open, the Aidoku source
/// lists where Aidoku sources run, and the JVM host's Shosetsu and IReader repositories on Android.
final mangaRepoListsProvider = Provider<MangaRepoLists?>((ref) {
  final store = ref.watch(settingsStoreProvider).value;
  if (store == null) return null;
  final aidoku = ref.watch(aixRuntimeProvider).isSupported ? SettingsAidokuLists(store, aidokuSourceListsKey) : null;
  final hosted = HostedFormats.supportedHere ? SettingsHostedLists(store) : null;
  return SettingsMangaRepoLists(store, aidoku: aidoku, hosted: hosted);
});

/// Making and restoring backups of this device.
final backupServiceProvider = Provider<BackupService>(
  (ref) => BackupService(
    db: ref.watch(databaseProvider),
    codec: ref.watch(backupCodecProvider),
    settings: ref.watch(settingsStoreProvider).value,
    queue: ref.watch(bingeQueueStoreProvider),
    mangaRepos: ref.watch(mangaRepoListsProvider),
    cloudStream: ref.watch(cloudStreamRepoStoreProvider),
    restoresExtensionRepos: ref.watch(backupOperatingSystemProvider) == 'android',
    restoreSourcePreferences: ref.watch(backupOperatingSystemProvider) == 'android'
        ? ref.watch(mihonExtensionsProvider).restoreSourcePreferences
        : null,
  ),
);
