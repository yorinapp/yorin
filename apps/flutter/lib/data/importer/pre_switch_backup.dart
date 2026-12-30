/// The full backup the last native release writes on launch, once per build, before this app replaces it
/// (docs/flutter-rewrite.md section 8). If a migration step fails, "Restore from backup" restores this file first.
///
/// - Android: `filesDir/pre-switch-backup/yorin-pre-switch-<versionCode>.tachibk` (`PreSwitchBackupWorker`).
///   `getApplicationSupportDirectory()` is `filesDir`, so the folder is `<support>/pre-switch-backup`.
/// - iOS: `Documents/Backups/yorin-pre-switch-<CFBundleVersion>.tachibk` (`PreSwitchBackup.swift`), next to the
///   automatic backups. `getApplicationDocumentsDirectory()` is `Documents`, so the folder is `<documents>/Backups`.
///
/// The native apps write under `<name>.partial` and rename only after the backup is complete, so a file with the
/// final name is a whole backup. Older ones are removed once a new one is written; if more than one is left, the
/// highest build wins.
library;

import 'dart:io';

import 'package:path/path.dart' as p;

abstract final class PreSwitchBackup {
  static const prefix = 'yorin-pre-switch-';
  static const extension = '.tachibk';

  /// Under `getApplicationSupportDirectory()` on Android.
  static const androidFolder = 'pre-switch-backup';

  /// Under `getApplicationDocumentsDirectory()` on iOS.
  static const iosFolder = 'Backups';

  static String androidDirectory(String supportDir) => p.join(supportDir, androidFolder);
  static String iosDirectory(String documentsDir) => p.join(documentsDir, iosFolder);

  /// Whether [fileName] is `yorin-pre-switch-<build>.tachibk` (not a `.partial` one still being written).
  static bool isPreSwitchBackup(String fileName) =>
      fileName.startsWith(prefix) && fileName.endsWith(extension) && fileName.length > prefix.length + extension.length;

  /// The build number in the name; -1 when it is not a number.
  static int buildOf(String fileName) =>
      int.tryParse(fileName.substring(prefix.length, fileName.length - extension.length)) ?? -1;

  /// The newest pre-switch backup in [directory] (highest build, then newest file), or null when there is none.
  static Future<File?> newestIn(String directory) async {
    final dir = Directory(directory);
    final found = <(File, int, DateTime)>[];
    try {
      await for (final entry in dir.list(followLinks: false)) {
        if (entry is! File) continue;
        final name = p.basename(entry.path);
        if (!isPreSwitchBackup(name)) continue;
        final build = buildOf(name);
        final stat = await entry.stat();
        if (stat.size == 0) continue;
        found.add((entry, build, stat.modified));
      }
    } on FileSystemException {
      return null;
    }
    if (found.isEmpty) return null;
    found.sort((a, b) {
      final byBuild = b.$2.compareTo(a.$2);
      return byBuild != 0 ? byBuild : b.$3.compareTo(a.$3);
    });
    return found.first.$1;
  }
}
