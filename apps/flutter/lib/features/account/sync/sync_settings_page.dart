/// Settings › Sync (iOS `SyncSettingsView`): the sync folder, this device, Continuity and what syncs. The Yorin
/// account is the top row of Settings, not part of this page.
library;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../l10n/l10n.dart';
import '../../settings/widgets/settings_page.dart';
import 'folder_sync_screen.dart';

class SyncSettingsPage extends ConsumerWidget {
  const SyncSettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      SettingsPage(title: context.l10n.accountSyncTitle, children: const [FolderSyncGroups()]);
}
