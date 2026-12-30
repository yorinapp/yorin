// Android's warning that extensions cannot be installed yet: the installer chosen in Settings › Advanced needs
// "Install unknown apps" for this app and it is off (native `ExtensionsScreen` `extension-permissions-warning`).
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/foundation.dart' show TargetPlatform, defaultTargetPlatform;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/settings/setting_keys.dart';
import '../settings/settings_providers.dart' show stringSettingProvider;
import '../../design/theme.dart';
import '../../design/widgets/ios_type.dart';
import '../../l10n/l10n.dart';
import '../../sources/mihon/mihon_sources.dart' show mihonEnabledProvider, mihonExtensionsProvider;
import 'source_widgets.dart' show SourcesCard;

/// Whether Android lets this app install apps. True where it does not matter (not Android, no host).
final canInstallPackagesProvider = FutureProvider.autoDispose<bool>((ref) async {
  if (defaultTargetPlatform != TargetPlatform.android) return true;
  try {
    return await ref.watch(mihonExtensionsProvider).canInstallPackages();
  } catch (_) {
    return true;
  }
});

/// Native `ExtensionInstaller.requiresSystemPermission`: the legacy and the PackageInstaller installers; the private
/// copy and Shizuku do not.
bool installerNeedsPermission(String installer) => installer == 'legacy' || installer == 'packageInstaller';

/// The tappable warning, empty while the permission is given, the installer does not need it, or off Android. Asks
/// again when the app comes back from Android's settings page.
class InstallPermissionBanner extends ConsumerStatefulWidget {
  const InstallPermissionBanner({super.key});

  @override
  ConsumerState<InstallPermissionBanner> createState() => _InstallPermissionBannerState();
}

class _InstallPermissionBannerState extends ConsumerState<InstallPermissionBanner> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) ref.invalidate(canInstallPackagesProvider);
  }

  @override
  Widget build(BuildContext context) {
    if (defaultTargetPlatform != TargetPlatform.android) return const SizedBox.shrink();
    if (!ref.watch(mihonEnabledProvider)) return const SizedBox.shrink();
    final installer = ref.watch(stringSettingProvider(SettingKeys.extensionInstaller));
    final granted = ref.watch(canInstallPackagesProvider).value ?? true;
    if (granted || !installerNeedsPermission(installer)) return const SizedBox.shrink();
    final palette = context.palette;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
      child: Semantics(
        button: true,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => ref.read(mihonExtensionsProvider).openInstallPermission(),
          child: SourcesCard(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(
              children: [
                const Icon(CupertinoIcons.exclamationmark_triangle_fill, size: 18, color: CupertinoColors.systemOrange),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(context.l10n.browseInstallPermissionWarning, style: IosType.footnote.copyWith(color: palette.onSurface)),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
