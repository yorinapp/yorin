/// Incognito for one source, as native `GetIncognitoState` decides it
/// (apps/android/app/src/main/java/eu/kanade/domain/source/interactor/GetIncognitoState.kt): incognito mode is on for
/// everything, or the extension the source comes from is in `incognitoExtensions` (Extension details › Incognito mode).
/// It pauses reading history and, in Browse, the "last used source".
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/settings/setting_keys.dart';
import '../../data/settings/settings_providers.dart';
import '../../features/browse/browse_prefs.dart' show stringsSettingProvider;
import '../manga_source.dart';
import 'mihon_source.dart';

/// `GetIncognitoState.await`: [global] incognito mode, or [pkgName] among the incognito [extensions].
bool isIncognito({required bool global, required String? pkgName, required Set<String> extensions}) =>
    global || (pkgName != null && extensions.contains(pkgName));

/// The extension package a source comes from (a Mihon extension's source), else null.
String? extensionPackageOf(MangaSource? source) => source is MihonSource ? source.info.pkgName : null;

/// The extensions whose history is paused.
final incognitoExtensionsProvider =
    Provider<Set<String>>((ref) => ref.watch(stringsSettingProvider(SettingKeys.incognitoExtensions)).toSet());

/// Whether reading from source [sourceId] is incognito now.
final sourceIncognitoProvider = Provider.family<bool, int>((ref, sourceId) => isIncognito(
      global: ref.watch(boolSettingProvider(SettingKeys.incognitoMode)),
      pkgName: extensionPackageOf(ref.watch(sourceByIdProvider(sourceId))),
      extensions: ref.watch(incognitoExtensionsProvider),
    ));

/// `ToggleIncognito`: puts [pkgName] in or out of the incognito extensions.
Future<void> setExtensionIncognito(WidgetRef ref, String pkgName, bool on) {
  final current = ref.read(incognitoExtensionsProvider);
  final next = {...current};
  on ? next.add(pkgName) : next.remove(pkgName);
  return ref.read(stringsSettingProvider(SettingKeys.incognitoExtensions).notifier).set(next.toList()..sort());
}
