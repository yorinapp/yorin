/// One whole folder sync on the native layout (iOS `SyncEngine.run`): the manga file (`devices/`), then the media file
/// (`media/`, Anime and Movies & TV) and the novels file (`novels/`), the same read, merge and publish on each, so the
/// libraries of every mode keep syncing between Yorin on iOS, Android, desktop and this app. No Flutter imports.
library;

import '../cloud_database.dart';
import '../cloud_sync_engine.dart';
import 'folder_sync.dart';
import 'manga/manga_folder_sync.dart';
import 'manga/sync_extras.dart' show SyncExtrasStore;
import 'manga/sync_storage.dart';
import 'media/media_folder_sync.dart';
import 'novels/novel_folder_sync.dart';

class YorinFolderSyncRunner {
  YorinFolderSyncRunner({
    required this.cloud,
    required this.storage,
    required this.device,
    this.heartbeat = const Duration(hours: 6),
    this.extras,
  });

  /// The synced settings and custom covers, published in the manga file.
  final SyncExtrasStore? extras;

  final CloudDatabase cloud;
  final SyncStorage storage;
  final FolderSyncDevice device;
  final Duration heartbeat;

  Future<FolderSyncResult> run({DateTime? now}) async {
    final time = now ?? DateTime.now();
    final manga = await MangaFolderSyncRunner(cloud: cloud, storage: storage, device: device, heartbeat: heartbeat, extras: extras).run(now: time);
    final media = await MediaFolderSyncRunner(cloud: cloud, storage: storage, device: device, heartbeat: heartbeat).run(now: time);
    final novels = await NovelFolderSyncRunner(cloud: cloud, storage: storage, device: device, heartbeat: heartbeat).run(now: time);
    return FolderSyncResult(
      report: CloudApplyReport(
        added: manga.report.added + media.added + novels.added,
        library: manga.report.library + media.changed + novels.changed,
        progress: manga.report.progress + media.progress + novels.progress,
        categories: manga.report.categories + media.categories + novels.categories,
      ),
      peers: manga.peers,
      pending: [...manga.pending, ...media.pending, ...novels.pending],
      problems: [...manga.problems, ...media.problems, ...novels.problems],
      wroteFile: manga.wroteFile || media.wroteFile || novels.wroteFile,
    );
  }
}
