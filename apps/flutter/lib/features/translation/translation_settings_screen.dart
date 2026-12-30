/// Settings > Translation (docs/translation-engine.md, Layout; boards tr2-settings): the target and engine, what to
/// translate, the engines and storage.
library;

import 'dart:io' show Platform;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/settings/setting_keys.dart';
import '../../data/translation/translation_ondevice.dart';
import '../../data/translation/translation_settings.dart';
import '../../domain/translation/device_models.dart';
import '../../domain/translation/languages.dart';
import '../../l10n/l10n.dart';
import '../browse/browse_prefs.dart';
import '../downloads/downloads_widgets.dart' show confirmDestructive;
import '../settings/settings_providers.dart';
import '../settings/widgets/settings_controls.dart';
import '../settings/widgets/settings_group.dart';
import '../settings/widgets/settings_page.dart';
import 'translation_key_screen.dart' show translationKeysShownProvider;
import 'translation_keys_screen.dart';
import 'translation_manga_screen.dart';
import 'translation_ondevice_screen.dart';
import 'translation_service.dart';
import 'translation_ui.dart';

/// Size of the translation cache; invalidate after clearing.
final translationCacheSizeProvider = FutureProvider.autoDispose<int>(
  (ref) => ref.watch(translationCacheProvider).sizeBytes(),
);

/// The Yorin language codes whose on-device model is on this device.
final translationDownloadedModelsProvider = FutureProvider.autoDispose<List<String>>((ref) async {
  final backend = ref.watch(onDeviceBackendProvider);
  final seen = <String>{};
  final out = <String>[];
  for (final lang in translationLanguages) {
    final bcp = mlKitBcp(lang.code);
    if (bcp == null || !seen.add(bcp)) continue;
    try {
      if (await backend.isDownloaded(bcp)) out.add(lang.code);
    } on Object {
      return const [];
    }
  }
  return out;
});

/// The downloaded AI models, rebuilt when the store changes.
final _downloadedAiModelsProvider = Provider.autoDispose<List<DeviceModel>>((ref) {
  final store = ref.watch(deviceModelStoreProvider);
  void changed() => ref.invalidateSelf();
  store.addListener(changed);
  ref.onDispose(() => store.removeListener(changed));
  return store.downloaded;
});

/// Settings › Translation (board tr2-settings): the target and engine on top, what to translate (each kind opens its
/// own page), the engines (keys and on-device languages) and storage.
class TranslationSettingsScreen extends ConsumerWidget {
  const TranslationSettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final target = ref.watch(translationTargetProvider);
    final mode = ref.watch(stringSettingProvider(TranslationKeys.mode));
    final shown = ref.watch(translationKeysShownProvider).value ?? const <String, String>{};
    final models = ref.watch(translationDownloadedModelsProvider).value ?? const <String>[];
    // The AI models count too ("3 · 1.1 GB").
    final aiModels = ref.watch(_downloadedAiModelsProvider);
    final aiModelBytes = aiModels.fold(0, (s, m) => s + m.bytes);
    final cacheSize = ref.watch(translationCacheSizeProvider).value ?? 0;
    final books = ref.watch(stringSettingProvider(TranslationKeys.booksShow));
    final onDevice = Platform.isAndroid || Platform.isIOS;
    final secondary = settingsSecondaryLabel(context);
    void push(Widget page) => Navigator.of(context).push(CupertinoPageRoute<void>(builder: (_) => page));
    final engineNote = switch (mode) {
      'device' => l10n.translationEngineDevice,
      'key' => l10n.translationEngineKey,
      _ => l10n.translationEngineOnline,
    };
    return SettingsPage(
      title: l10n.translationTitle,
      largeTitle: true,
      firstGap: 12,
      children: [
        SettingsGroup(
          hasLeading: false,
          children: [
            SettingsValueRow(
              title: l10n.translationTranslateInto,
              value: translationLanguageLabel(target, l10n.translationDetect),
              onTap: () async {
                final c = await showTranslationLanguagePicker(context, selected: target);
                if (c != null) await ref.read(stringSettingProvider(TranslationKeys.target).notifier).set(c);
              },
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(SettingsMetrics.inset, 10, SettingsMetrics.inset, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SegmentedCapsule<String>(
                    value: mode,
                    options: [
                      ('online', l10n.translationModeOnline),
                      if (onDevice) ('device', l10n.translationModeDevice),
                      ('key', l10n.translationModeKey),
                    ],
                    onChanged: (v) => ref.read(stringSettingProvider(TranslationKeys.mode).notifier).set(v),
                  ),
                  const SizedBox(height: 10),
                  Text(engineNote, style: TextStyle(color: secondary, fontSize: 13, height: 1.3)),
                ],
              ),
            ),
          ],
        ),
        SettingsGroup(
          header: l10n.translationWhatToTranslate,
          children: [
            SettingsRow(
              icon: CupertinoIcons.captions_bubble_fill,
              color: CupertinoColors.systemOrange,
              title: l10n.translationSubtitlesRow,
              subtitle: l10n.translationSubtitlesRowHint,
              onTap: () => push(const TranslationSubtitlesScreen()),
            ),
            SettingsRow(
              icon: CupertinoIcons.book_fill,
              color: CupertinoColors.systemBrown,
              title: l10n.translationBooksRow,
              subtitle: l10n.translationBooksRowHint,
              detail: _booksShowLabel(l10n, books),
              onTap: () => push(const TranslationBooksScreen()),
            ),
            SettingsRow(
              icon: CupertinoIcons.photo_fill,
              color: CupertinoColors.systemBlue,
              title: l10n.translationMangaRow,
              subtitle: l10n.translationMangaRowHint,
              onTap: () => push(const TranslationMangaScreen()),
            ),
          ],
        ),
        SettingsGroup(
          header: l10n.translationEngines,
          children: [
            SettingsRow(
              icon: CupertinoIcons.lock_fill,
              color: CupertinoColors.systemGrey,
              title: l10n.translationMyKeys,
              subtitle: l10n.translationKeysRowHint,
              detail: shown.isEmpty ? null : l10n.translationKeysAdded(shown.length),
              onTap: () => push(const TranslationKeysScreen()),
            ),
            if (onDevice)
              SettingsRow(
                icon: CupertinoIcons.arrow_down_circle_fill,
                color: CupertinoColors.systemGreen,
                title: l10n.translationOnDeviceTitle,
                subtitle: l10n.translationOnDeviceRowHint,
                detail: models.isEmpty && aiModels.isEmpty
                    ? null
                    : l10n.translationOnDeviceCount(
                        models.length + aiModels.length,
                        translationSizeText(models.length * translationModelBytes + aiModelBytes),
                      ),
                onTap: () => push(const TranslationOnDeviceScreen()),
              ),
          ],
        ),
        SettingsGroup(
          header: l10n.translationStorage,
          footer: l10n.translationNothingUntilAsked,
          hasLeading: false,
          children: [
            SettingsRow(
              title: l10n.translationClearCache,
              titleColor: CupertinoColors.systemRed.resolveFrom(context),
              subtitle: l10n.translationCacheSize(translationSizeText(cacheSize)),
              chevron: false,
              enabled: cacheSize > 0,
              onTap: cacheSize == 0
                  ? null
                  : () async {
                      // iOS `confirmationDialog("Clear all translations?")`: nothing is cleared without the destructive button.
                      final ok = await confirmDestructive(
                        context,
                        title: l10n.translationClearCacheConfirm,
                        action: l10n.translationClearCache,
                      );
                      if (!ok) return;
                      await ref.read(translationCacheProvider).clear();
                      ref.invalidate(translationCacheSizeProvider);
                    },
            ),
          ],
        ),
      ],
    );
  }
}

String _booksShowLabel(L10n l10n, String v) => switch (v) {
  'original' => l10n.translationBooksOriginal,
  'both' => l10n.translationBooksBoth,
  _ => l10n.translationBooksTranslated,
};

/// About how big one on-device language model is (Google ML Kit's are about 30 MB each).
const translationModelBytes = 30 * 1024 * 1024;

/// Settings › Translation › Subtitles.
class TranslationSubtitlesScreen extends ConsumerWidget {
  const TranslationSubtitlesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    return SettingsPage(
      title: l10n.translationSubtitlesRow,
      largeTitle: true,
      firstGap: 12,
      children: [
        SettingsGroup(
          hasLeading: false,
          children: [
            translationSwitch(ref, l10n.translationSelectWhenReady, TranslationKeys.subtitlesSelectWhenReady),
            translationSwitch(ref, l10n.translationSaveWithDownloads, TranslationKeys.subtitlesSaveWithDownloads),
          ],
        ),
      ],
    );
  }
}

/// Settings › Translation › Books.
class TranslationBooksScreen extends ConsumerWidget {
  const TranslationBooksScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final books = ref.watch(stringSettingProvider(TranslationKeys.booksShow));
    final ahead = ref.watch(intSettingProvider(TranslationKeys.booksAhead));
    return SettingsPage(
      title: l10n.translationBooksRow,
      largeTitle: true,
      firstGap: 12,
      children: [
        SettingsGroup(
          hasLeading: false,
          children: [
            SettingsPickerRow<String>(
              title: l10n.translationBooksShow,
              value: books,
              options: [
                ('translated', l10n.translationBooksTranslated),
                ('original', l10n.translationBooksOriginal),
                ('both', l10n.translationBooksBoth),
              ],
              onChanged: (v) => ref.read(stringSettingProvider(TranslationKeys.booksShow).notifier).set(v),
            ),
            SettingsStepperRow(
              title: l10n.translationBooksAheadCount(ahead),
              value: ahead,
              min: 1,
              max: 10,
              onChanged: (v) => ref.read(intSettingProvider(TranslationKeys.booksAhead).notifier).set(v),
            ),
          ],
        ),
      ],
    );
  }
}

/// A switch row for a `translation.*` bool.
Widget translationSwitch(WidgetRef ref, String title, BoolKey key, {String? subtitle}) => SettingsSwitchRow(
  title: title,
  subtitle: subtitle,
  value: ref.watch(boolPrefProvider(key)),
  onChanged: (v) => ref.read(boolPrefProvider(key).notifier).set(v),
);
