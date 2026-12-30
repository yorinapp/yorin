/// The Translate sheet (boards "Translate sheet"): From and To, a three-way "Translate with", one row describing the
/// engine with Change, the content's own options, and the Translate button. Subtitles, books and comics all open it.
library;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/translation/translation_apple.dart';
import '../../data/translation/translation_settings.dart';
import '../../design/theme.dart';
import '../../domain/translation/device_models.dart';
import '../../domain/translation/languages.dart';
import '../../domain/translation/providers.dart';
import '../../l10n/l10n.dart';
import '../settings/settings_providers.dart';
import '../settings/widgets/settings_controls.dart';
import '../../design/widgets/palette_extras.dart';
import '../settings/widgets/settings_group.dart' show settingsSecondaryLabel;
import 'translation_key_screen.dart';
import 'translation_service.dart';
import 'translation_manga_screen.dart';
import 'translation_settings_screen.dart';
import 'translation_ui.dart';

/// Apple's status for the engine now chosen, from `(deviceModel, source, target)`; null for an AI model.
final _appleStatusProvider = FutureProvider.autoDispose.family<AppleStatus?, (String, String, String)>((ref, key) async {
  final apple = ref.watch(appleOnDeviceProvider);
  if (apple == null) return null;
  final (model, source, target) = key;
  if (model == appleIntelligenceModel) return apple.intelligenceStatus();
  if (deviceModel(model) != null) return null;
  return apple.translationStatus(source, target);
});

String _appleStatusLabel(L10n l10n, AppleStatus s) => switch (s) {
  AppleStatus.ready => l10n.translationAppleReady,
  AppleStatus.needsDownload => l10n.translationAppleDownloadNeeded,
  AppleStatus.needsIOS18 => l10n.translationAppleNeedsIos18,
  AppleStatus.needsIOS26 => l10n.translationAppleNeedsIos26,
  AppleStatus.unsupportedPair => l10n.translationApplePairUnsupported,
  AppleStatus.deviceNotEligible => l10n.translationAppleDeviceNotEligible,
  AppleStatus.appleIntelligenceNotEnabled => l10n.translationAppleIntelligenceOff,
  AppleStatus.modelNotReady => l10n.translationAppleModelNotReady,
  AppleStatus.unavailable => l10n.translationAppleUnavailable,
};

/// What the sheet hands back.
class TranslateChoice {
  const TranslateChoice({required this.source, required this.target, required this.mode, this.chapter = false});

  /// The manga sheet's Whole chapter (not This page).
  final bool chapter;

  /// `auto` for Detect.
  final String source;
  final String target;

  /// `online`, `device` or `key`.
  final String mode;
}

/// Opens the sheet; the result is null when it is dismissed. [options] are the content's own rows (such as "Start at
/// the current position"); [actionLabel] defaults to "Translate".
Future<TranslateChoice?> showTranslateSheet(
  BuildContext context, {
  required String title,
  WidgetBuilder? options,
  String? actionLabel,
  String? initialSource,
  bool manga = false,
}) => showCupertinoModalPopup<TranslateChoice>(
  context: context,
  builder: (_) => UncontrolledProviderScope(
    container: ProviderScope.containerOf(context),
    child: _TranslateSheet(title: title, options: options, actionLabel: actionLabel, initialSource: initialSource, manga: manga),
  ),
);

class _TranslateSheet extends ConsumerStatefulWidget {
  const _TranslateSheet({required this.title, this.options, this.actionLabel, this.initialSource, this.manga = false});

  final String title;
  final WidgetBuilder? options;
  final String? actionLabel;
  final String? initialSource;

  /// The comic reader's sheet (board tr2-manga-sheet): a Lettering row, then This page and Whole chapter.
  final bool manga;

  @override
  ConsumerState<_TranslateSheet> createState() => _TranslateSheetState();
}

class _TranslateSheetState extends ConsumerState<_TranslateSheet> {
  late String _source = widget.initialSource ?? ref.read(stringSettingProvider(TranslationKeys.source));
  late String _target = ref.read(translationTargetProvider);
  late String _mode = ref.read(stringSettingProvider(TranslationKeys.mode));

  Future<void> _pick({required bool source}) async {
    final c = await showTranslationLanguagePicker(context, selected: source ? _source : _target, allowDetect: source);
    if (c == null) return;
    setState(() => source ? _source = c : _target = c);
  }

  void _swap() {
    if (_source == translationAuto) return;
    setState(() {
      final s = _source;
      _source = _target;
      _target = s;
    });
  }

  Future<void> _start({bool chapter = false}) async {
    // The choice becomes the default for the next time.
    await ref.read(stringSettingProvider(TranslationKeys.mode).notifier).set(_mode);
    await ref.read(stringSettingProvider(TranslationKeys.source).notifier).set(_source);
    await ref.read(stringSettingProvider(TranslationKeys.target).notifier).set(_target);
    if (mounted) Navigator.of(context).pop(TranslateChoice(source: _source, target: _target, mode: _mode, chapter: chapter));
  }

  /// iPhone, On device: the engine row names the engine and its status, and Change picks Apple Translation, Apple
  /// Intelligence or a downloaded AI model (the iPhone app's Engine menu).
  Future<void> _pickEngine() async {
    final l10n = context.l10n;
    final key = TranslationKeys.deviceModel;
    final current = ref.read(stringSettingProvider(key));
    final models = ref.read(deviceModelStoreProvider).downloaded;
    final picked = await showCupertinoModalPopup<String>(
      context: context,
      builder: (context) => CupertinoActionSheet(
        title: Text(l10n.translationEngineTitle),
        actions: [
          for (final (id, name) in [
            ('', l10n.translationAppleTranslation),
            (appleIntelligenceModel, l10n.translationAppleIntelligence),
            for (final m in models) (m.id, m.name),
          ])
            CupertinoActionSheetAction(
              isDefaultAction: id == current,
              onPressed: () => Navigator.of(context).pop(id.isEmpty ? 'system' : id),
              child: Text(name),
            ),
        ],
        cancelButton: CupertinoActionSheetAction(onPressed: () => Navigator.of(context).pop(), child: Text(l10n.commonCancel)),
      ),
    );
    if (picked == null) return;
    await ref.read(stringSettingProvider(key).notifier).set(picked == 'system' ? '' : picked);
  }

  String _engineName(L10n l10n, String id) {
    if (id == appleIntelligenceModel) return l10n.translationAppleIntelligence;
    return deviceModel(id)?.name ?? l10n.translationAppleTranslation;
  }

  String _engineText(L10n l10n) {
    switch (_mode) {
      case 'device':
        return l10n.translationDeviceNote;
      case 'key':
        final id = ref.read(stringSettingProvider(TranslationKeys.provider));
        final p = translationProvider(id);
        return p == null ? l10n.translationAddKey : l10n.translationKeyNote(translationProviderName(l10n, p));
      default:
        return l10n.translationOnlineNote;
    }
  }

  /// A small lettered sample and a summary ("Comic · like the original · page colours"); opens Manga & comics.
  Widget _letteringRow(BuildContext context, Color cell, Color secondary) {
    final l10n = context.l10n;
    final style = mangaStyleOf(ref);
    final summary = l10n.translationLetteringSummary(
      mangaFontName(l10n, style.font),
      style.size == 0 ? l10n.translationLetteringLikeOriginal : mangaSizeName(l10n, style.size).toLowerCase(),
      style.colors == 'plain' ? l10n.translationLetteringPlain : l10n.translationLetteringPageColours,
    );
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => Navigator.of(context).push(
        CupertinoPageRoute<void>(
          builder: (_) => UncontrolledProviderScope(
            container: ProviderScope.containerOf(context),
            child: const TranslationMangaScreen(),
          ),
        ),
      ),
      child: Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(color: cell, borderRadius: BorderRadius.circular(12)),
        child: Row(
          children: [
            MangaLetteringPreview(style: style, text: l10n.translationPreviewSample, compact: true),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(l10n.translationLettering, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 2),
                  Text(summary, style: TextStyle(color: secondary, fontSize: 13)),
                ],
              ),
            ),
            Icon(CupertinoIcons.chevron_right, size: 14, color: secondary),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final l10n = context.l10n;
    final shown = ref.watch(translationKeysShownProvider).value ?? const <String, String>{};
    final provider = ref.watch(stringSettingProvider(TranslationKeys.provider));
    final model = ref.watch(stringSettingProvider(TranslationKeys.model));
    final hasKey = shown.containsKey(provider) || (translationProvider(provider)?.key == 'none');
    final secondary = settingsSecondaryLabel(context);
    final cell = palette.card(dark: context.isDark);
    final appleMode = _mode == 'device' && ref.watch(appleOnDeviceProvider) != null;
    final engineId = ref.watch(stringSettingProvider(TranslationKeys.deviceModel));
    final appleStatus = appleMode ? ref.watch(_appleStatusProvider((engineId, _source, _target))).value : null;
    Widget langCell(String label, String value, VoidCallback onTap) => Expanded(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(color: cell, borderRadius: BorderRadius.circular(12)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: TextStyle(color: secondary, fontSize: 12)),
              const SizedBox(height: 2),
              Text(value, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: palette.onSurface, fontSize: 17)),
            ],
          ),
        ),
      ),
    );
    return Container(
      decoration: BoxDecoration(color: palette.background, borderRadius: const BorderRadius.vertical(top: Radius.circular(24))),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
          child: DefaultTextStyle(
            style: TextStyle(color: palette.onSurface, fontSize: 17, decoration: TextDecoration.none, fontWeight: FontWeight.w400),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(widget.title, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w600)),
                    ),
                    CupertinoButton(
                      padding: EdgeInsets.zero,
                      minimumSize: const Size(32, 32),
                      onPressed: () => Navigator.of(context).pop(),
                      child: Icon(CupertinoIcons.xmark_circle_fill, color: secondary),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    langCell(l10n.translationFrom, translationLanguageLabel(_source, l10n.translationDetect), () => _pick(source: true)),
                    CupertinoButton(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      minimumSize: const Size(36, 36),
                      onPressed: _source == translationAuto ? null : _swap,
                      child: const Icon(CupertinoIcons.arrow_right_arrow_left, size: 20),
                    ),
                    langCell(l10n.translationTo, translationLanguageLabel(_target, ''), () => _pick(source: false)),
                  ],
                ),
                const SizedBox(height: 16),
                Text(l10n.translationTranslateWith, style: TextStyle(color: secondary, fontSize: 13)),
                const SizedBox(height: 6),
                SegmentedCapsule<String>(
                  value: _mode,
                  options: [
                    ('online', l10n.translationModeOnline),
                    ('device', l10n.translationModeDevice),
                    ('key', l10n.translationModeKey),
                  ],
                  onChanged: (v) => setState(() => _mode = v),
                ),
                if (!widget.manga || appleMode || (_mode == 'key' && !hasKey)) ...[
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  decoration: BoxDecoration(color: cell, borderRadius: BorderRadius.circular(12)),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (appleMode) ...[
                              Text(_engineName(l10n, engineId), style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                              Text(
                                appleStatus != null
                                    ? _appleStatusLabel(l10n, appleStatus)
                                    : engineId.isEmpty
                                        ? l10n.translationAppleTranslationNote
                                        : l10n.translationAppleModelNote,
                                style: TextStyle(color: secondary, fontSize: 13),
                              ),
                            ] else
                              Text(_engineText(l10n), style: const TextStyle(fontSize: 15)),
                            if (_mode == 'key' && shown[provider] != null)
                              Text(
                                [shown[provider]!, if (model.isNotEmpty) model].join(' · '),
                                style: TextStyle(color: secondary, fontSize: 13),
                              ),
                          ],
                        ),
                      ),
                      CupertinoButton(
                        padding: EdgeInsets.zero,
                        minimumSize: const Size(44, 32),
                        onPressed: appleMode
                            ? _pickEngine
                            : () async {
                          await Navigator.of(context).push(
                            CupertinoPageRoute<void>(
                              builder: (_) => UncontrolledProviderScope(
                                container: ProviderScope.containerOf(context),
                                child: const TranslationSettingsScreen(),
                              ),
                            ),
                          );
                          ref.invalidate(translationKeysShownProvider);
                          if (mounted) setState(() {});
                        },
                        child: Text(_mode == 'key' && !hasKey ? l10n.translationAddKey : l10n.translationChange),
                      ),
                    ],
                  ),
                ),
                ],
                if (widget.manga) ...[const SizedBox(height: 10), _letteringRow(context, cell, secondary)],
                if (widget.options != null) ...[const SizedBox(height: 10), Builder(builder: widget.options!)],
                const SizedBox(height: 16),
                if (widget.manga)
                  Row(
                    children: [
                      Expanded(
                        child: CupertinoButton(
                          color: cell,
                          borderRadius: BorderRadius.circular(28),
                          onPressed: _mode == 'key' && !hasKey ? null : () => _start(),
                          child: Text(
                            l10n.translationThisPage,
                            style: TextStyle(color: palette.onSurface, fontWeight: FontWeight.w600),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: CupertinoButton.filled(
                          borderRadius: BorderRadius.circular(28),
                          onPressed: _mode == 'key' && !hasKey ? null : () => _start(chapter: true),
                          child: Text(l10n.translationWholeChapter, style: const TextStyle(fontWeight: FontWeight.w600)),
                        ),
                      ),
                    ],
                  )
                else
                  CupertinoButton.filled(
                    onPressed: _mode == 'key' && !hasKey ? null : () => _start(),
                    child: Text(widget.actionLabel ?? l10n.translationTranslate),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
