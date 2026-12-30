import 'package:flutter/foundation.dart' show defaultTargetPlatform, TargetPlatform;
import 'package:flutter/services.dart' show MethodChannel, PlatformException;
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/db/providers.dart';
import '../../data/settings/setting_keys.dart';
import '../../data/settings/settings_providers.dart' show boolSettingProvider;
import 'settings_keys.dart';
import '../browse/browse_prefs.dart' show intSettingProvider;
import 'settings_providers.dart' show appInfoProvider, stringSettingProvider;
import '../../sources/mihon/mihon_sources.dart' show mihonEnabledProvider, mihonExtensionsProvider;
import '../../sources/runtime/network_options.dart';
import '../onboarding/onboarding_state.dart' show onboardingProvider;
import 'advanced_actions.dart';
import 'platform_screens.dart';
import 'settings_format.dart' show formattedSize;
import 'storage_service.dart';
import 'widgets/settings_controls.dart';
import 'widgets/settings_group.dart';
import 'widgets/settings_page.dart';
import '../../l10n/l10n.dart';

final _pageCacheSizeProvider = FutureProvider.autoDispose<int>((ref) => ref.watch(storageServiceProvider).pageCacheSize());

/// J2K's Advanced settings: caches and database clean-up (iOS `AdvancedSettingsView`, one group) and the result. As
/// on the iPhone, there is no "Data and storage" page on any platform.
class AdvancedSettingsScreen extends ConsumerStatefulWidget {
  const AdvancedSettingsScreen({super.key});

  @override
  ConsumerState<AdvancedSettingsScreen> createState() => _AdvancedSettingsScreenState();
}

class _AdvancedSettingsScreenState extends ConsumerState<AdvancedSettingsScreen> {
  String? _message;

  Future<void> _clearCovers() async {
    await ref.read(storageServiceProvider).clearCoverCache();
    if (mounted) setState(() => _message = context.l10n.settingsAdvancedCoverCacheCleared);
  }

  Future<void> _clearChapterCache() async {
    final l10n = context.l10n;
    String message;
    try {
      final deleted = await ref.read(storageServiceProvider).clearPageCache();
      message = l10n.settingsAdvancedChapterCacheCleared(deleted);
    } on Object {
      message = l10n.settingsAdvancedChapterCacheError;
    }
    ref.invalidate(_pageCacheSizeProvider);
    if (mounted) setState(() => _message = message);
  }

  Future<void> _editUserAgent() async {
    final controller = TextEditingController(text: ref.read(stringSettingProvider(AppSettingKeys.defaultUserAgent)));
    final result = await showCupertinoDialog<String>(
      context: context,
      builder: (dialog) => CupertinoAlertDialog(
        title: Text(context.l10n.settingsAdvancedUserAgent),
        content: Padding(
          padding: const EdgeInsets.only(top: 12),
          child: CupertinoTextField(controller: controller, placeholder: context.l10n.settingsAdvancedUserAgentBuiltIn, maxLines: 4, minLines: 2),
        ),
        actions: [
          CupertinoDialogAction(onPressed: () => Navigator.of(dialog).pop(''), child: Text(context.l10n.settingsAdvancedUserAgentReset)),
          CupertinoDialogAction(onPressed: () => Navigator.of(dialog).pop(null), child: Text(context.l10n.commonCancel)),
          CupertinoDialogAction(isDefaultAction: true, onPressed: () => Navigator.of(dialog).pop(controller.text.trim()), child: Text(context.l10n.commonSave)),
        ],
      ),
    );
    if (result != null) ref.read(stringSettingProvider(AppSettingKeys.defaultUserAgent).notifier).set(result);
  }

  bool get _android => defaultTargetPlatform == TargetPlatform.android;

  Future<void> _clearCookies() async {
    await ref.read(clearCookiesProvider)();
    if (mounted) setState(() => _message = context.l10n.settingsAdvancedCookiesCleared);
  }

  Future<void> _clearWebView() async {
    final l10n = context.l10n;
    final ok = await ref.read(androidActionsProvider).clearWebViewData();
    if (mounted) setState(() => _message = ok ? l10n.settingsAdvancedWebViewCleared : l10n.settingsAdvancedWebViewError);
  }

  Future<void> _reindexDownloads() async {
    final message = context.l10n.settingsAdvancedReindexing;
    await ref.read(reindexDownloadsProvider)();
    if (mounted) setState(() => _message = message);
  }

  Future<void> _resetReaderFlags() async {
    final l10n = context.l10n;
    final ok = await ref.read(resetViewerFlagsProvider)();
    if (mounted) setState(() => _message = ok ? l10n.settingsAdvancedResetReaderFlagsDone : l10n.settingsAdvancedResetReaderFlagsError);
  }

  Future<void> _manageNotifications() async {
    final l10n = context.l10n;
    final opened = await ref.read(androidActionsProvider).openNotificationSettings();
    if (!opened && mounted) setState(() => _message = l10n.settingsAdvancedManageNotificationsMissing);
  }

  Future<void> _revokeTrust() async {
    await ref.read(mihonExtensionsProvider).revokeTrust();
  }

  Future<void> _clearDatabase() async {
    // `.confirmationDialog("Clear database?")`: an action sheet whose title iOS hides on the iPhone, with one
    // destructive Clear.
    final ok = await showCupertinoModalPopup<bool>(
      context: context,
      builder: (sheet) => CupertinoActionSheet(
        actions: [
          CupertinoActionSheetAction(
            isDestructiveAction: true,
            onPressed: () => Navigator.of(sheet).pop(true),
            child: Text(context.l10n.settingsAdvancedClear),
          ),
        ],
        cancelButton: CupertinoActionSheetAction(onPressed: () => Navigator.of(sheet).pop(false), child: Text(context.l10n.commonCancel)),
      ),
    );
    if (ok != true) return;
    final removed = ref.read(mangaRepositoryProvider).deleteNonLibraryManga();
    if (mounted) setState(() => _message = context.l10n.settingsAdvancedRemovedManga(removed));
  }

  /// Native Settings > Advanced > Background activity: the system prompt, or a message when already exempt.
  Future<void> _disableBatteryOptimization() async {
    const channel = MethodChannel('yorin/platform');
    final l10n = context.l10n;
    String? message;
    try {
      if (await channel.invokeMethod<bool>('ignoringBatteryOptimizations') ?? false) {
        message = l10n.settingsAdvancedBatteryDone;
      } else if (!(await channel.invokeMethod<bool>('requestIgnoreBatteryOptimizations') ?? false)) {
        message = l10n.settingsAdvancedBatteryMissing;
      }
    } on PlatformException {
      message = l10n.settingsAdvancedBatteryMissing;
    }
    if (message != null && mounted) setState(() => _message = message);
  }

  @override
  Widget build(BuildContext context) {
    return SettingsPage(
      title: context.l10n.settingsSectionAdvanced,
      children: [
        if (defaultTargetPlatform == TargetPlatform.android)
          SettingsGroup(
            hasLeading: false,
            children: [
              SettingsButtonRow(title: context.l10n.settingsAdvancedOnboardingGuide, onTap: () => ref.read(onboardingProvider.notifier).present()),
              SettingsButtonRow(title: context.l10n.settingsAdvancedManageNotifications, onTap: _manageNotifications),
              SettingsButtonRow(
                title: context.l10n.settingsAdvancedBatteryTitle,
                subtitle: context.l10n.settingsAdvancedBatterySubtitle,
                onTap: _disableBatteryOptimization,
              ),
            ],
          ),
        SettingsGroup(
          hasLeading: false,
          footer: context.l10n.settingsAdvancedFooter,
          children: [
            SettingsButtonRow(title: context.l10n.settingsAdvancedClearCoverCache, onTap: _clearCovers),
            // Android's Data > Clear chapter cache with its size, and the switch that does it on every launch.
            SettingsButtonRow(
              title: context.l10n.settingsAdvancedClearChapterCache,
              subtitle: context.l10n.settingsAdvancedChapterCacheUsed(
                formattedSize(ref.watch(_pageCacheSizeProvider).value ?? 0),
              ),
              onTap: _clearChapterCache,
            ),
            SettingsSwitchRow(
              title: context.l10n.settingsAdvancedAutoClearChapterCache,
              value: ref.watch(boolSettingProvider(AppSettingKeys.autoClearChapterCache)),
              onChanged: (on) => ref.read(boolSettingProvider(AppSettingKeys.autoClearChapterCache).notifier).set(on),
            ),
            SettingsButtonRow(title: context.l10n.settingsAdvancedClearDatabase, destructive: true, onTap: _clearDatabase),
          ],
        ),
        // Native Settings › Advanced › Extensions: `TrustExtension.revokeAll`, the extensions the user trusted by hand.
        if (ref.watch(mihonEnabledProvider))
          SettingsGroup(
            header: context.l10n.settingsAdvancedExtensionsHeader,
            hasLeading: false,
            children: [
              // Native Settings › Advanced › Extensions › Installer.
              SettingsPickerRow<String>(
                title: context.l10n.settingsAdvancedInstaller,
                value: ref.watch(stringSettingProvider(SettingKeys.extensionInstaller)),
                options: [
                  ('legacy', context.l10n.settingsAdvancedInstallerLegacy),
                  ('packageInstaller', 'PackageInstaller'),
                  ('private', context.l10n.settingsAdvancedInstallerPrivate),
                ],
                onChanged: (value) => ref.read(stringSettingProvider(SettingKeys.extensionInstaller).notifier).set(value),
              ),
              SettingsButtonRow(title: context.l10n.settingsAdvancedRevokeTrust, onTap: _revokeTrust),
            ],
          ),
        // Android's Advanced > Data.
        if (_android)
          SettingsGroup(
            header: context.l10n.settingsAdvancedDataHeader,
            hasLeading: false,
            children: [
              SettingsButtonRow(
                title: context.l10n.settingsAdvancedReindexDownloads,
                subtitle: context.l10n.settingsAdvancedReindexDownloadsSubtitle,
                onTap: _reindexDownloads,
              ),
            ],
          ),
        // Android's Advanced > Network (`NetworkPreferences`).
        SettingsGroup(
          header: context.l10n.settingsAdvancedNetwork,
          footer: context.l10n.settingsAdvancedNetworkFooter,
          hasLeading: false,
          children: [
            if (_android) ...[
              SettingsButtonRow(title: context.l10n.settingsAdvancedClearCookies, onTap: _clearCookies),
              SettingsButtonRow(title: context.l10n.settingsAdvancedClearWebView, onTap: _clearWebView),
            ],
            SettingsPickerRow<int>(
              title: context.l10n.settingsAdvancedDoh,
              value: ref.watch(intSettingProvider(AppSettingKeys.dohProvider)),
              options: [
                (-1, context.l10n.settingsAdvancedDohDisabled),
                for (final e in NetworkOptions.dohProviders.entries) (e.key, e.value.$1),
              ],
              onChanged: (value) => ref.read(intSettingProvider(AppSettingKeys.dohProvider).notifier).set(value),
            ),
            SettingsValueRow(
              title: context.l10n.settingsAdvancedUserAgent,
              value: ref.watch(stringSettingProvider(AppSettingKeys.defaultUserAgent)).isEmpty
                  ? context.l10n.settingsAdvancedUserAgentBuiltIn
                  : ref.watch(stringSettingProvider(AppSettingKeys.defaultUserAgent)),
              onTap: _editUserAgent,
            ),
            SettingsSwitchRow(
              title: context.l10n.settingsAdvancedVerboseLogging,
              value: ref.watch(boolSettingProvider(AppSettingKeys.verboseLogging)),
              onChanged: (on) => ref.read(boolSettingProvider(AppSettingKeys.verboseLogging).notifier).set(on),
            ),
            SettingsSwitchRow(
              title: context.l10n.settingsAdvancedRedactHeaders,
              value: ref.watch(boolSettingProvider(AppSettingKeys.redactHeaders)),
              onChanged: (on) => ref.read(boolSettingProvider(AppSettingKeys.redactHeaders).notifier).set(on),
            ),
            SettingsRow(
              title: context.l10n.settingsDebugInfoTitle,
              onTap: () => pushSettingsPage(
                context,
                context.l10n.settingsDebugInfoTitle,
                DebugInfoScreen(appInfo: ref.read(appInfoProvider).versionWithBuild),
              ),
            ),
          ],
        ),
        // Android's Advanced > Library (`LibraryPreferences`).
        if (_android)
          SettingsGroup(
            header: context.l10n.settingsAdvancedLibraryHeader,
            hasLeading: false,
            children: [
              SettingsButtonRow(
                title: context.l10n.settingsAdvancedResetReaderFlags,
                subtitle: context.l10n.settingsAdvancedResetReaderFlagsSubtitle,
                onTap: _resetReaderFlags,
              ),
              SettingsSwitchRow(
                title: context.l10n.settingsAdvancedUpdateTitles,
                subtitle: context.l10n.settingsAdvancedUpdateTitlesSubtitle,
                value: ref.watch(boolSettingProvider(AppSettingKeys.updateLibraryTitles)),
                onChanged: (on) => ref.read(boolSettingProvider(AppSettingKeys.updateLibraryTitles).notifier).set(on),
              ),
            ],
          ),
        SettingsGroup(
          header: context.l10n.settingsAdvancedDebugging,
          footer: context.l10n.settingsAdvancedDebuggingFooter,
          hasLeading: false,
          children: [
            SettingsSwitchRow(
              title: context.l10n.settingsAdvancedShowFps,
              value: ref.watch(boolSettingProvider(AppSettingKeys.showFps)),
              onChanged: (on) => ref.read(boolSettingProvider(AppSettingKeys.showFps).notifier).set(on),
            ),
            SettingsSwitchRow(
              title: context.l10n.settingsAdvancedShowPerfGraphs,
              value: ref.watch(boolSettingProvider(AppSettingKeys.showPerfGraphs)),
              onChanged: (on) => ref.read(boolSettingProvider(AppSettingKeys.showPerfGraphs).notifier).set(on),
            ),
          ],
        ),
        // The result is its own section: a `Label` with checkmark.circle.fill, in secondary.
        if (_message != null)
          SettingsGroup(
            children: [
              SettingsLabelRow(
                title: _message!,
                leading: Icon(CupertinoIcons.checkmark_circle_fill, size: 20, color: settingsSecondaryLabel(context)),
                color: settingsSecondaryLabel(context),
              ),
            ],
          ),
      ],
    );
  }
}
