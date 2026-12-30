/// What the user sees of the one-time Android import (docs/flutter-rewrite.md section 8): after a successful run a
/// "Welcome to the new Yorin" notice with what moved and, by name, what did not (it never holds the user up); when
/// nothing could be moved at all, the choice to try again or restore from the backup the last native release wrote ([PreSwitchBackup]) or its automatic backup. Shown once, at the first frame after
/// the import ran.
library;

import 'dart:io';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../data/backup/backup_providers.dart';
import '../data/importer/android_import_bootstrap.dart';
import '../data/importer/android_importer.dart';
import '../data/importer/import_models.dart';
import '../data/importer/migration_issue.dart';
import '../data/importer/pre_switch_backup.dart';
import '../data/settings/settings_providers.dart';
import '../features/details/details_database.dart' show appDatabaseProvider;
import '../features/onboarding/welcome_new_yorin.dart';
import '../features/onboarding/whats_new/whats_new_state.dart' show whatsNewProvider;
import 'router.dart';
import '../design/widgets/yorin_alert.dart';
import '../l10n/l10n.dart';

/// The build's extra import steps (the Friends session in the Friends build); bootstrap overrides it.
final androidImportExtensionsProvider = Provider<List<LegacyImportExtension>>((ref) => const []);

/// Shows the notice for this launch's import, if one ran.
Future<void> showAndroidImportNotice(ProviderContainer ref) async {
  final outcome = ref.read(androidImportOutcomeProvider);
  if (outcome == null) return;
  ref.read(androidImportOutcomeProvider.notifier).dismiss();
  final context = await rootContext();
  if (context == null || !context.mounted) return;
  switch (outcome.status) {
    case ImportStatus.alreadyDone || ImportStatus.nothingToImport:
      return;
    case ImportStatus.imported || ImportStatus.importedWithErrors:
      ref.read(whatsNewProvider.notifier).updatedFromNative();
      await _welcome(context, outcome);
    case ImportStatus.failed:
      await _failed(context, ref, outcome);
  }
}

Future<void> _welcome(BuildContext context, ImportOutcome outcome) =>
    showWelcomeNewYorin(context, WelcomeSummary.fromAndroid(outcome));

enum _Choice { retry, restore, later }

Future<void> _failed(BuildContext context, ProviderContainer ref, ImportOutcome outcome) async {
  final choice = await showCupertinoDialog<_Choice>(
    context: context,
    builder: (dialog) => YorinAlertDialog(
      title: Text(dialog.l10n.coreImportFailedTitle),
      content: Text(
        outcome.error is Object && isOutOfSpace(outcome.error!)
            ? dialog.l10n.coreImportNoSpace
            : dialog.l10n.coreImportCouldNotRead('${outcome.error}'),
      ),
      actions: [
        CupertinoDialogAction(onPressed: () => Navigator.pop(dialog, _Choice.retry), child: Text(dialog.l10n.coreTryAgain)),
        CupertinoDialogAction(
          onPressed: () => Navigator.pop(dialog, _Choice.restore),
          child: Text(dialog.l10n.coreImportRestoreFromBackup),
        ),
        CupertinoDialogAction(
          isDestructiveAction: true,
          onPressed: () => Navigator.pop(dialog, _Choice.later),
          child: Text(dialog.l10n.coreNotNow),
        ),
      ],
    ),
  );
  if (choice == null || choice == _Choice.later) return;
  final next = switch (choice) {
    _Choice.retry => await _run(ref),
    _Choice.restore => await _restore(ref),
    _Choice.later => null,
  };
  if (next == null) return;
  ref.read(androidImportOutcomeProvider.notifier).set(next);
  await showAndroidImportNotice(ref);
}

/// Runs the import again into the open database (the app is already running on it).
Future<ImportOutcome?> _run(ProviderContainer ref) async {
  try {
    final settings = await ref.read(settingsStoreProvider.future);
    final importer = await createAndroidImporter(settings: settings, extensions: ref.read(androidImportExtensionsProvider));
    final db = await ref.read(appDatabaseProvider.future);
    return await importer.run(database: db);
  } catch (error) {
    return ImportOutcome(ImportStatus.failed, error: error);
  }
}

/// Restores, like Settings › Backup, the full backup the last native release wrote on launch
/// (`<support>/pre-switch-backup/yorin-pre-switch-<versionCode>.tachibk`, [PreSwitchBackup]), or else the old app's
/// newest automatic backup (`<storage_dir>/autobackup/*.tachibk`). A folder the old app reached through the Storage
/// Access Framework (a `content://` tree) can't be read from here: the message then names the folder, for
/// Settings › Backup › Restore.
Future<ImportOutcome?> _restore(ProviderContainer ref) async {
  final context = rootNavigatorKey.currentContext;
  String? folder;
  File? newest;
  try {
    final settings = await ref.read(settingsStoreProvider.future);
    final importer = await createAndroidImporter(settings: settings);
    newest = await PreSwitchBackup.newestIn(importer.paths.preSwitchBackupDir);
    folder = importer.legacyBackupFolder();
  } catch (_) {}
  if (newest == null && folder != null && !folder.startsWith('content:')) {
    final dir = Directory(p.join(folder.startsWith('file:') ? Uri.parse(folder).toFilePath() : folder, 'autobackup'));
    try {
      final files = [
        await for (final e in dir.list())
          if (e is File && e.path.endsWith('.tachibk')) e,
      ]..sort((a, b) => b.path.compareTo(a.path));
      newest = files.firstOrNull;
    } on FileSystemException {
      newest = null;
    }
  }
  if (newest == null) {
    if (context != null && context.mounted) {
      await showCupertinoDialog<void>(
        context: context,
        builder: (dialog) => YorinAlertDialog(
          title: Text(dialog.l10n.coreImportRestoreFromBackup),
          content: Text(
            folder == null ? dialog.l10n.coreImportRestoreHowLast : dialog.l10n.coreImportRestoreHowFolder,
          ),
          actions: [CupertinoDialogAction(onPressed: () => Navigator.pop(dialog), child: Text(dialog.l10n.commonOk))],
        ),
      );
    }
    return null;
  }
  try {
    await ref.read(backupServiceProvider).restoreFile(await newest.readAsBytes());
    // The restore stands in for the import: partial, so the old files stay for now.
    final settings = await ref.read(settingsStoreProvider.future);
    await settings.set(AndroidImportKeys.completedAs, 'partial');
    await settings.set(AndroidImportKeys.completedAt, DateTime.now().millisecondsSinceEpoch);
    return ImportOutcome(ImportStatus.imported, warnings: [MigrationIssue(currentL10n().coreImportRestoredFromAutoBackup, area: MigrationArea.trackers)]);
  } catch (error) {
    return ImportOutcome(ImportStatus.failed, error: error);
  }
}
