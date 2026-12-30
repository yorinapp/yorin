/// Runs [LegacyMediaDownloadExporter] in the background on Android after the update from the native app: one episode at
/// a time, a while after start-up, never blocking it. Watched once at startup (`app_startup.dart`).
library;

import 'dart:async';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../db/providers.dart';
import '../downloads/download_providers.dart' show mediaDownloadCenterProvider;
import '../downloads/media_download_center.dart';
import '../downloads/media_download_models.dart';
import '../settings/settings_providers.dart';
import 'android_importer.dart';
import 'import_models.dart';
import 'legacy_media_downloads.dart';
import 'migration_issue.dart';

/// The queue as the exporter sees it.
class CenterDownloadSink implements LegacyDownloadSink {
  CenterDownloadSink(this.center);

  final MediaDownloadCenter center;

  @override
  Directory folderOf(String itemId) => center.engine.folder(itemId);

  @override
  MediaDownloadItem? itemForEpisode(int episodeId) => center.itemForEpisode(episodeId);

  @override
  Future<bool> adopt(MediaDownloadItem item) => center.adoptFinished(item);
}

/// `SubtitleTranslations.sha`: the first 24 hex characters of the SHA-256 of the episode id's text.
String translatedSubtitleKey(int oldEpisodeId) => sha256.convert('$oldEpisodeId'.codeUnits).toString().substring(0, 24);

/// How long after start the export begins, so the first screens have the disk and the CPU to themselves.
const legacyExportDelay = Duration(seconds: 30);

final legacyMediaDownloadExportProvider = FutureProvider<LegacyExportResult?>((ref) async {
  if (!Platform.isAndroid) return null;
  final settings = await ref.watch(settingsStoreProvider.future);
  if (settings.get(AndroidImportKeys.completedAt) <= 0 || settings.get(AndroidImportKeys.mediaDownloadsExported)) return null;
  var cancelled = false;
  ref.onDispose(() => cancelled = true);
  await Future<void>.delayed(legacyExportDelay);
  if (cancelled) return null;

  final support = await getApplicationSupportDirectory();
  final paths = AndroidImportPaths.fromSupportDirectory(support.path);
  const port = ChannelLegacyDownloadsPort();
  final list = await port.list();
  if (list == null || list.isEmpty) {
    if (list != null) await settings.set(AndroidImportKeys.mediaDownloadsExported, true);
    return null;
  }
  final center = await ref.read(mediaDownloadCenterProvider.future);
  final external = await getExternalStorageDirectory();
  final ids = LegacyDownloadIds(paths: paths, library: ref.read(databaseProvider).raw);
  try {
    final exporter = LegacyMediaDownloadExporter(
      port: port,
      paths: paths,
      ids: ids,
      sink: CenterDownloadSink(center),
      keyHash: translatedSubtitleKey,
      externalDownloadsRoot: external == null ? null : p.join(external.path, 'media-downloads'),
    );
    final result = await exporter.run();
    await saveMigrationIssues(settings, replaceExportIssues(loadMigrationIssues(settings), legacyExportIssues(result)));
    if (result.settled) await settings.set(AndroidImportKeys.mediaDownloadsExported, true);
    return result;
  } finally {
    ids.close();
  }
});
