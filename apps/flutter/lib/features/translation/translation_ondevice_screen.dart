/// Settings › Translation › On device (board tr2-i-ondevice): the AI models (llama.cpp, best quality offline) with
/// their download, progress, Use / In use and delete, then every language Google ML Kit can translate on this
/// device, downloaded ones first with a check, the others with a Download pill. A downloaded language is deleted
/// from its row.
library;

import 'dart:io' show Platform;

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/translation/device_model_store.dart';
import '../../data/translation/translation_ondevice.dart';
import '../../data/translation/translation_settings.dart';
import '../../domain/translation/device_models.dart';
import '../../domain/translation/languages.dart';
import '../../l10n/l10n.dart';
import '../settings/settings_providers.dart';
import '../settings/widgets/settings_group.dart';
import '../settings/widgets/settings_page.dart';
import 'translation_keys_screen.dart' show TranslationPill;
import 'translation_service.dart';
import 'translation_settings_screen.dart';
import 'translation_ui.dart';

/// One ML Kit model: the first Yorin language that uses it (Serbian for both scripts).
List<TranslationLanguage> get onDeviceLanguages {
  final seen = <String>{};
  return [
    for (final l in translationLanguages)
      if (mlKitBcp(l.code) case final bcp? when seen.add(bcp)) l,
  ];
}

class TranslationOnDeviceScreen extends ConsumerStatefulWidget {
  const TranslationOnDeviceScreen({super.key});

  @override
  ConsumerState<TranslationOnDeviceScreen> createState() => _TranslationOnDeviceScreenState();
}

class _TranslationOnDeviceScreenState extends ConsumerState<TranslationOnDeviceScreen> {
  final _downloading = <String>{};

  Future<void> _download(String code) async {
    final bcp = mlKitBcp(code);
    if (bcp == null) return;
    setState(() => _downloading.add(code));
    try {
      await ref.read(onDeviceBackendProvider).download(bcp);
    } on Object {
      // Shown as not downloaded: the pill is there to try again.
    } finally {
      if (mounted) setState(() => _downloading.remove(code));
      ref.invalidate(translationDownloadedModelsProvider);
    }
  }

  Future<void> _delete(String code, String name) async {
    final l10n = context.l10n;
    final ok = await showCupertinoModalPopup<bool>(
      context: context,
      builder: (context) => CupertinoActionSheet(
        actions: [
          CupertinoActionSheetAction(
            isDestructiveAction: true,
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(l10n.translationDeleteLanguage(name)),
          ),
        ],
        cancelButton: CupertinoActionSheetAction(onPressed: () => Navigator.of(context).pop(false), child: Text(l10n.commonCancel)),
      ),
    );
    if (ok != true) return;
    final bcp = mlKitBcp(code);
    if (bcp == null) return;
    await ref.read(onDeviceBackendProvider).delete(bcp);
    ref.invalidate(translationDownloadedModelsProvider);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final downloaded = ref.watch(translationDownloadedModelsProvider).value ?? const <String>[];
    final size = translationSizeText(translationModelBytes);
    final languages = onDeviceLanguages;
    final have = [for (final l in languages) if (downloaded.contains(l.code)) l];
    final rest = [for (final l in languages) if (!downloaded.contains(l.code)) l];
    final accent = CupertinoTheme.of(context).primaryColor;
    final green = CupertinoColors.systemGreen.resolveFrom(context);
    final secondary = settingsSecondaryLabel(context);
    Widget badge(String code) => Text(
      translationBaseCode(code).toUpperCase(),
      style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: CupertinoColors.white),
    );
    final support = ref.watch(deviceModelSupportProvider).value;
    final showModels = support != null && (Platform.isIOS || Platform.isAndroid);
    return SettingsPage(
      title: l10n.translationOnDeviceTitle,
      largeTitle: true,
      firstGap: 4,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(SettingsMetrics.inset + 4, 0, SettingsMetrics.inset + 4, 4),
          child: Text(
            showModels ? l10n.translationOnDeviceIntroModels : l10n.translationOnDeviceIntro,
            style: TextStyle(color: secondary, fontSize: 13, height: 1.35),
          ),
        ),
        if (showModels) DeviceModelsGroup(support: support),
        SettingsGroup(
          header: showModels ? l10n.translationLanguagesQuickHeader : l10n.translationLanguagesHeader,
          footer: Platform.isIOS ? l10n.translationOnDeviceFooterIos : l10n.translationOnDeviceFooterAndroid,
          children: [
            for (final lang in [...have, ...rest])
              SettingsRow(
                title: lang.name,
                subtitle: downloaded.contains(lang.code)
                    ? l10n.translationDownloadedSize(l10n.translationAboutSize(size))
                    : (_downloading.contains(lang.code) ? l10n.translationDownloadingShort : l10n.translationAboutSize(size)),
                chevron: false,
                onTap: downloaded.contains(lang.code) ? () => _delete(lang.code, lang.name) : null,
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (downloaded.contains(lang.code))
                      Icon(CupertinoIcons.checkmark_alt, size: 18, color: green)
                    else if (_downloading.contains(lang.code))
                      const CupertinoActivityIndicator()
                    else
                      TranslationPill(
                        label: l10n.translationDownloadButton,
                        icon: CupertinoIcons.arrow_down,
                        color: accent,
                        onTap: () => _download(lang.code),
                      ),
                  ],
                ),
                // The language code in the icon square.
                icon: CupertinoIcons.globe,
                color: CupertinoColors.systemGrey,
                glyph: badge(lang.code),
              ),
          ],
        ),
      ],
    );
  }
}

/// "AI model: best quality offline": one row per catalogue model with its state, and a progress row under a model
/// that downloads.
class DeviceModelsGroup extends ConsumerStatefulWidget {
  const DeviceModelsGroup({super.key, required this.support});

  final DeviceModelSupport support;

  @override
  ConsumerState<DeviceModelsGroup> createState() => _DeviceModelsGroupState();
}

class _DeviceModelsGroupState extends ConsumerState<DeviceModelsGroup> {
  /// Asks before a download without Wi-Fi (or Ethernet).
  Future<bool> _confirmCellular(DeviceModel m) async {
    List<ConnectivityResult> net;
    try {
      net = await Connectivity().checkConnectivity();
    } on Object {
      return true;
    }
    if (!net.contains(ConnectivityResult.mobile) ||
        net.contains(ConnectivityResult.wifi) ||
        net.contains(ConnectivityResult.ethernet)) {
      return true;
    }
    if (!mounted) return false;
    final l10n = context.l10n;
    final ok = await showCupertinoDialog<bool>(
      context: context,
      builder: (context) => CupertinoAlertDialog(
        title: Text(l10n.translationModelCellularTitle),
        content: Text(l10n.translationModelCellularMessage(m.name, translationSizeText(m.bytes))),
        actions: [
          CupertinoDialogAction(onPressed: () => Navigator.of(context).pop(false), child: Text(l10n.commonCancel)),
          CupertinoDialogAction(
            isDefaultAction: true,
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(l10n.translationDownloadButton),
          ),
        ],
      ),
    );
    return ok ?? false;
  }

  Future<void> _download(DeviceModel m) async {
    if (!await _confirmCellular(m)) return;
    await ref.read(deviceModelStoreProvider).download(m);
  }

  Future<void> _use(DeviceModel m) async {
    await ref.read(stringSettingProvider(TranslationKeys.mode).notifier).set('device');
    await ref.read(stringSettingProvider(TranslationKeys.deviceModel).notifier).set(m.id);
  }

  /// Asks first, naming the space it frees (iOS `deleteAsk`), then deletes.
  Future<void> _confirmDelete(DeviceModel m) async {
    final l10n = context.l10n;
    final ok = await showCupertinoModalPopup<bool>(
      context: context,
      builder: (context) => CupertinoActionSheet(
        title: Text(l10n.translationModelDeleteTitle),
        message: Text(l10n.translationModelDeleteMessage(translationSizeText(m.bytes))),
        actions: [
          CupertinoActionSheetAction(
            isDestructiveAction: true,
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(l10n.translationModelDelete(m.name)),
          ),
        ],
        cancelButton: CupertinoActionSheetAction(onPressed: () => Navigator.of(context).pop(false), child: Text(l10n.commonCancel)),
      ),
    );
    if (ok == true) await _delete(m);
  }

  Future<void> _delete(DeviceModel m) async {
    if (ref.read(stringSettingProvider(TranslationKeys.deviceModel)) == m.id) {
      await ref.read(stringSettingProvider(TranslationKeys.deviceModel).notifier).set('');
    }
    await ref.read(localModelRuntimeProvider).unload();
    await ref.read(deviceModelStoreProvider).delete(m.id);
  }

  /// The menu of a downloaded model: Use (or back to the system languages) and Delete.
  Future<void> _menu(DeviceModel m, bool inUse) async {
    final l10n = context.l10n;
    final action = await showCupertinoModalPopup<String>(
      context: context,
      builder: (context) => CupertinoActionSheet(
        title: Text(m.name),
        actions: [
          if (!inUse)
            CupertinoActionSheetAction(
              onPressed: () => Navigator.of(context).pop('use'),
              child: Text(l10n.translationModelUseAction(m.name)),
            )
          else
            CupertinoActionSheetAction(
              onPressed: () => Navigator.of(context).pop('system'),
              child: Text(l10n.translationModelSystemAction),
            ),
          CupertinoActionSheetAction(
            isDestructiveAction: true,
            onPressed: () => Navigator.of(context).pop('delete'),
            child: Text(l10n.translationModelDelete(m.name)),
          ),
        ],
        cancelButton: CupertinoActionSheetAction(onPressed: () => Navigator.of(context).pop(), child: Text(l10n.commonCancel)),
      ),
    );
    switch (action) {
      case 'use':
        await _use(m);
      case 'system':
        await ref.read(stringSettingProvider(TranslationKeys.deviceModel).notifier).set('');
      case 'delete':
        await _confirmDelete(m);
    }
  }

  String _failure(ModelFailure f) {
    final l10n = context.l10n;
    return switch (f) {
      ModelFailure.network => l10n.translationModelFailedNetwork,
      ModelFailure.server => l10n.translationModelFailedServer,
      ModelFailure.size || ModelFailure.checksum => l10n.translationModelFailedCheck,
      ModelFailure.storage => l10n.translationModelFailedStorage,
    };
  }

  @override
  Widget build(BuildContext context) {
    final store = ref.watch(deviceModelStoreProvider);
    return ListenableBuilder(listenable: store, builder: (context, _) => _build(context, store));
  }

  Widget _build(BuildContext context, DeviceModelStore store) {
    final l10n = context.l10n;
    final mode = ref.watch(stringSettingProvider(TranslationKeys.mode));
    final chosen = ref.watch(stringSettingProvider(TranslationKeys.deviceModel));
    final accent = CupertinoTheme.of(context).primaryColor;
    final green = CupertinoColors.systemGreen.resolveFrom(context);
    final red = CupertinoColors.systemRed.resolveFrom(context);
    final secondary = settingsSecondaryLabel(context);
    final supported = widget.support.available;
    final rows = <Widget>[];
    for (final m in deviceModels) {
      final state = store.stateOf(m.id);
      final ok = widget.support.supports(m);
      final inUse = mode == 'device' && chosen == m.id && state is ModelDownloaded;
      final size = translationSizeText(m.bytes);
      final Widget? status = switch (state) {
        _ when !ok => null,
        ModelDownloaded() when inUse => Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(CupertinoIcons.checkmark_alt, size: 16, color: green),
            const SizedBox(width: 4),
            Text(l10n.translationModelInUse, style: TextStyle(color: green, fontSize: 15, fontWeight: FontWeight.w600)),
          ],
        ),
        ModelDownloaded() => TranslationPill(label: l10n.translationModelUse, color: accent, onTap: () => _use(m)),
        ModelDownloading() => TranslationPill(
          label: l10n.commonCancel,
          color: accent,
          onTap: () => store.cancel(m.id),
        ),
        ModelVerifying() => const CupertinoActivityIndicator(),
        ModelFailed() => TranslationPill(label: l10n.commonRetry, color: accent, onTap: () => _download(m)),
        ModelNotDownloaded() => TranslationPill(
          label: l10n.translationDownloadButton,
          icon: CupertinoIcons.arrow_down,
          color: accent,
          onTap: () => _download(m),
        ),
      };
      // A downloaded model gets a red trash button after its state (iOS 2309e0a07).
      final Widget? trailing = ok && state is ModelDownloaded
          ? Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                ?status,
                Semantics(
                  button: true,
                  label: l10n.translationModelDelete(m.name),
                  excludeSemantics: true,
                  child: CupertinoButton(
                    key: ValueKey('translation.model.${m.id}.delete'),
                    padding: const EdgeInsets.only(left: 10),
                    minimumSize: const Size(36, 36),
                    onPressed: () => _confirmDelete(m),
                    child: Icon(CupertinoIcons.trash, size: 18, color: red),
                  ),
                ),
              ],
            )
          : status;
      final subtitle = switch (state) {
        _ when !ok => '${m.blurb} · $size\n${l10n.translationModelNeedsMemory(widget.support.minMemoryGB(m))}',
        ModelVerifying() => l10n.translationModelChecking,
        ModelFailed(:final reason) => _failure(reason),
        _ => '${m.blurb} · $size',
      };
      rows.add(
        SettingsRow(
          title: m.name,
          subtitle: subtitle,
          subtitleColor: state is ModelFailed ? red : null,
          chevron: false,
          enabled: ok,
          trailing: trailing,
          onTap: ok && state is ModelDownloaded ? () => _menu(m, inUse) : null,
          icon: CupertinoIcons.sparkles,
          color: m.letter == 'G' ? const Color(0xFF7C4DFF) : const Color(0xFF615CED),
          glyph: Center(
            child: Text(
              m.letter,
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: CupertinoColors.white),
            ),
          ),
        ),
      );
      if (state is ModelDownloading) {
        rows.add(
          _ModelProgressRow(
            label: l10n.translationModelDownloadingName(m.name),
            amount: l10n.translationModelProgress(translationSizeText(state.received), size),
            fraction: state.fraction,
            accent: accent,
            secondary: secondary,
          ),
        );
      }
    }
    return SettingsGroup(
      header: l10n.translationModelsHeader,
      footer: supported ? l10n.translationModelsFooter : l10n.translationModelsUnavailable,
      children: rows,
    );
  }
}

/// "Downloading Qwen 3 · 1.7B   412 MB of 1.1 GB" over a thin progress bar, under the model's row.
class _ModelProgressRow extends StatelessWidget implements SettingsRowLeading {
  const _ModelProgressRow({
    required this.label,
    required this.amount,
    required this.fraction,
    required this.accent,
    required this.secondary,
  });

  final String label;
  final String amount;
  final double fraction;
  final Color accent;
  final Color secondary;

  @override
  bool get hasIcon => true;

  @override
  Widget build(BuildContext context) {
    final style = TextStyle(color: secondary, fontSize: 13);
    return Semantics(
      label: '$label, $amount',
      child: Padding(
        padding: const EdgeInsets.fromLTRB(SettingsMetrics.inset + 29 + 13, 10, SettingsMetrics.inset, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(child: Text(label, style: style, overflow: TextOverflow.ellipsis)),
                const SizedBox(width: 8),
                Text(amount, style: style),
              ],
            ),
            const SizedBox(height: 6),
            ClipRRect(
              borderRadius: BorderRadius.circular(2),
              child: SizedBox(
                height: 4,
                child: Stack(
                  children: [
                    Positioned.fill(child: ColoredBox(color: CupertinoColors.systemGrey4.resolveFrom(context))),
                    FractionallySizedBox(
                      widthFactor: fraction,
                      heightFactor: 1,
                      child: ColoredBox(color: accent),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
