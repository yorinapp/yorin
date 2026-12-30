/// The installed Aidoku sources as a source family (Browse, Search, the reader), from [aixRuntimeProvider].
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/settings/setting_keys.dart' show StringsKey;
import '../../../data/settings/setting_value.dart' show SettingKind;
import '../../manga_source.dart';
import '../runtime_providers.dart' show aixRuntimeProvider;
import 'aix_runtime.dart';

/// The Aidoku source lists the user added, by address (iOS `AidokuSourceLists`, UserDefaults `aidokuSourceLists`).
/// Backups carry them as `aidoku` manga repos.
const aidokuSourceListsKey = StringsKey('aidokuSourceLists', SettingKind.strings, [], synced: false);

/// What the runtime has installed; read again with [Ref.invalidate] after an install or removal. Empty where Aidoku
/// does not run.
final aixInstalledProvider = FutureProvider<AixInstalled>((ref) async {
  final runtime = ref.watch(aixRuntimeProvider);
  if (!runtime.isSupported) return const AixInstalled();
  return runtime.installed();
});

/// The runtime's loaded sources, reloaded with [aixInstalledProvider].
final _aixLoadedProvider = FutureProvider<List<MangaSource>>((ref) async {
  final runtime = ref.watch(aixRuntimeProvider);
  await ref.watch(aixInstalledProvider.future);
  if (!runtime.isSupported) return const [];
  return runtime.loadInstalled();
});

/// Every installed Aidoku source as a [MangaSource], empty until loaded and where Aidoku does not run; registered in
/// `sourceFamiliesProvider`.
final aixSourcesProvider = Provider<List<MangaSource>>((ref) => ref.watch(_aixLoadedProvider).value ?? const []);
