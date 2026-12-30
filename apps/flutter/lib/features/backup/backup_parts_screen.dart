/// Android's "Create backup" and "Restore backup" option pages (native `CreateBackupScreen`, `RestoreBackupScreen`):
/// switches for the parts to put in a backup, or to bring back from one, and one button.
library;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/foundation.dart' show TargetPlatform, defaultTargetPlatform;

import '../../data/backup/backup_parts.dart';
import '../../design/widgets/yorin_page_route.dart';
import '../../l10n/l10n.dart';
import '../settings/widgets/settings_controls.dart';
import '../settings/widgets/settings_group.dart';
import '../settings/widgets/settings_page.dart';

/// Whether this device has the option pages: Android, where the native app has them.
bool get hasBackupPartsPages => defaultTargetPlatform == TargetPlatform.android;

/// Asks what a new backup holds; null when the user goes back.
Future<BackupParts?> askBackupParts(BuildContext context, {BackupParts initial = const BackupParts()}) {
  return Navigator.of(context).push<BackupParts>(
    YorinPageRoute<BackupParts>(title: context.l10n.backupPartsCreateTitle, builder: (_) => CreateBackupPartsPage(initial: initial)),
  );
}

/// Asks what to bring back from a backup; null when the user goes back.
Future<RestoreParts?> askRestoreParts(BuildContext context, {RestoreParts initial = const RestoreParts()}) {
  return Navigator.of(context).push<RestoreParts>(
    YorinPageRoute<RestoreParts>(title: context.l10n.backupPartsRestoreTitle, builder: (_) => RestoreBackupPartsPage(initial: initial)),
  );
}

class CreateBackupPartsPage extends StatefulWidget {
  const CreateBackupPartsPage({super.key, required this.initial});
  final BackupParts initial;

  @override
  State<CreateBackupPartsPage> createState() => _CreateBackupPartsPageState();
}

class _CreateBackupPartsPageState extends State<CreateBackupPartsPage> {
  late BackupParts _parts = widget.initial;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final p = _parts;
    // Native: chapters, tracking and history need entries or books; all read entries needs the library entries.
    final hasEntries = p.libraryEntries || p.novels;
    Widget row(String title, bool value, BackupParts Function(bool) set, {bool enabled = true}) => SettingsSwitchRow(
      title: title,
      value: value,
      onChanged: enabled ? (on) => setState(() => _parts = set(on)) : null,
    );
    return SettingsPage(
      title: l10n.backupPartsCreateTitle,
      children: [
        SettingsGroup(
          header: l10n.backupPartsLibraryHeader,
          hasLeading: false,
          children: [
            row(l10n.backupPartsEntries, p.libraryEntries, (on) => p.copyWith(libraryEntries: on)),
            row(l10n.backupPartsBooks, p.novels, (on) => p.copyWith(novels: on)),
            row(l10n.backupPartsChapters, p.chapters, (on) => p.copyWith(chapters: on), enabled: hasEntries),
            row(l10n.backupPartsTracking, p.tracking, (on) => p.copyWith(tracking: on), enabled: hasEntries),
            row(l10n.backupPartsHistory, p.history, (on) => p.copyWith(history: on), enabled: hasEntries),
            row(l10n.backupPartsCategories, p.categories, (on) => p.copyWith(categories: on)),
            row(l10n.backupPartsReadEntries, p.readEntries, (on) => p.copyWith(readEntries: on), enabled: p.libraryEntries),
          ],
        ),
        SettingsGroup(
          header: l10n.backupPartsSettingsHeader,
          hasLeading: false,
          children: [
            row(l10n.backupPartsAppSettings, p.appSettings, (on) => p.copyWith(appSettings: on)),
            row(l10n.backupPartsExtensionStores, p.extensionStores, (on) => p.copyWith(extensionStores: on)),
            row(l10n.backupPartsSourceSettings, p.sourceSettings, (on) => p.copyWith(sourceSettings: on)),
          ],
        ),
        SettingsGroup(
          hasLeading: false,
          children: [
            SettingsButtonRow(
              title: l10n.backupPartsCreate,
              onTap: p.canCreate ? () => Navigator.of(context).pop(p) : null,
            ),
          ],
        ),
      ],
    );
  }
}

class RestoreBackupPartsPage extends StatefulWidget {
  const RestoreBackupPartsPage({super.key, required this.initial});
  final RestoreParts initial;

  @override
  State<RestoreBackupPartsPage> createState() => _RestoreBackupPartsPageState();
}

class _RestoreBackupPartsPageState extends State<RestoreBackupPartsPage> {
  late RestoreParts _parts = widget.initial;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final p = _parts;
    Widget row(String title, bool value, RestoreParts Function(bool) set) =>
        SettingsSwitchRow(title: title, value: value, onChanged: (on) => setState(() => _parts = set(on)));
    return SettingsPage(
      title: l10n.backupPartsRestoreTitle,
      children: [
        SettingsGroup(
          hasLeading: false,
          children: [
            row(l10n.backupPartsLibraryHeader, p.libraryEntries, (on) => p.copyWith(libraryEntries: on)),
            row(l10n.backupPartsBooks, p.novels, (on) => p.copyWith(novels: on)),
            row(l10n.backupPartsCategories, p.categories, (on) => p.copyWith(categories: on)),
            row(l10n.backupPartsAppSettings, p.appSettings, (on) => p.copyWith(appSettings: on)),
            row(l10n.backupPartsExtensionStores, p.extensionStores, (on) => p.copyWith(extensionStores: on)),
            row(l10n.backupPartsSourceSettings, p.sourceSettings, (on) => p.copyWith(sourceSettings: on)),
          ],
        ),
        SettingsGroup(
          hasLeading: false,
          children: [
            SettingsButtonRow(
              title: l10n.backupPartsRestore,
              onTap: p.canRestore ? () => Navigator.of(context).pop(p) : null,
            ),
          ],
        ),
      ],
    );
  }
}
