/// The media half of a folder sync (iOS `SyncEngine.runMedia`): read every other device's
/// `Shiori Sync/media/<installID>.json.gz`, merge them with this device's Anime and Movies & TV state in one
/// transaction, and publish this device's merged state as its own file. No Flutter imports.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../../../db/off_main_read.dart';
import '../../../db/yorin_database.dart';
import '../../cloud_database.dart';
import '../folder_sync.dart' show FolderSyncDevice;
import '../manga/sync_model.dart';
import '../manga/sync_storage.dart';
import 'media_sync_database.dart';
import 'media_sync_model.dart';

const mediaSyncDirectory = 'media';
const mediaSyncFileExtension = 'json.gz';

/// What one gzipped part of a sync (media or novels) did: counts, whether this device's file was rewritten, and the
/// names still downloading or unreadable (already prefixed with the directory, as iOS reports them).
class FolderSyncPartResult {
  FolderSyncPartResult({
    this.added = 0,
    this.changed = 0,
    this.progress = 0,
    this.categories = 0,
    this.wroteFile = false,
    this.pending = const [],
    this.problems = const [],
  });

  /// Entries that were not on this device.
  final int added;

  /// Library membership, flags and trackers.
  final int changed;

  /// Episodes or chapters.
  final int progress;
  final int categories;
  final bool wroteFile;
  final List<String> pending;
  final List<String> problems;

  int get total => added + changed + progress + categories;
}

List<int> _unzip(List<int> bytes) => bytes.length > 2 && bytes[0] == 0x1f && bytes[1] == 0x8b ? gzip.decode(bytes) : bytes;

SyncDevice _syncDevice(FolderSyncDevice d) =>
    SyncDevice(installId: d.installId, name: d.name, brand: d.brand, model: d.model, appVersion: d.appVersion);

typedef _Args = ({List<Uint8List> remotes, String id, String name});
typedef _Applied = ({int added, int changed, int episodes, int categories, int tracks, Uint8List snapshot});

/// Runs in the write isolate: decodes the other devices' files, merges them in and returns this device's new state.
_Applied _applyRemotes(YorinDatabase database, _Args args) {
  final remotes = [for (final bytes in args.remotes) MediaSyncFile.decode(_unzip(bytes)).snapshot];
  final outcome = applyMediaSync(database.raw, remotes, device: SyncPositionDevice(args.id, args.name));
  final r = outcome.report;
  return (
    added: r.mediaAdded,
    changed: r.mediaChanged,
    episodes: r.episodesChanged,
    categories: r.categoriesChanged,
    tracks: r.tracksChanged,
    snapshot: Uint8List.fromList(utf8.encode(swiftJson(outcome.snapshot))),
  );
}

class MediaFolderSyncRunner {
  MediaFolderSyncRunner({
    required this.cloud,
    required this.storage,
    required this.device,
    this.heartbeat = const Duration(hours: 6),
  });

  final CloudDatabase cloud;
  final SyncStorage storage;
  final FolderSyncDevice device;

  /// An unchanged file is still rewritten after this long, so the others see the device is alive.
  final Duration heartbeat;

  YorinDatabase get _database => cloud.database;

  Future<FolderSyncPartResult> run({DateTime? now}) async {
    final time = now ?? DateTime.now();
    final listing = await listSyncFiles(storage, mediaSyncDirectory, mediaSyncFileExtension);
    final ownName = '${device.installId}.$mediaSyncFileExtension';
    final remoteBytes = <Uint8List>[];
    MediaSyncFile? own;
    final problems = <String>[];
    for (final name in listing.ready) {
      final isOwn = name == ownName;
      try {
        final bytes = await storage.read(mediaSyncDirectory, name);
        if (bytes == null) continue;
        final file = MediaSyncFile.decode(_unzip(bytes));
        if (isOwn || file.device.installId == device.installId) {
          if (isOwn) own = file;
        } else {
          remoteBytes.add(Uint8List.fromList(bytes));
        }
      } catch (e) {
        // Our own file unreadable is not a problem: it is about to be rewritten.
        if (!isOwn) problems.add('$mediaSyncDirectory/$name: ${e is SyncNewerFormat ? e : 'not a readable sync file'}');
      }
    }
    final applied = await cloud.quietly(
      () => writeOffMainIsolate(_database, CloudDatabase.appliedTables, (remotes: remoteBytes, id: device.installId, name: device.name), _applyRemotes),
    );
    final snapshot = MediaSyncSnapshot.read(jsonDecode(utf8.decode(applied.snapshot)));
    final file = MediaSyncFile(device: _syncDevice(device), writtenAt: time.millisecondsSinceEpoch, snapshot: snapshot);
    final wrote = await _publish(file, own, time);
    return FolderSyncPartResult(
      added: applied.added,
      changed: applied.changed + applied.tracks,
      progress: applied.episodes,
      categories: applied.categories,
      wroteFile: wrote,
      pending: [for (final p in listing.pending) '$mediaSyncDirectory/$p'],
      problems: problems,
    );
  }

  /// Writes this device's media file unless it would say the same as the one there. A device that has never watched
  /// anything writes none.
  Future<bool> _publish(MediaSyncFile file, MediaSyncFile? previous, DateTime now) async {
    if (previous != null) {
      final fresh = now.millisecondsSinceEpoch - previous.writtenAt < heartbeat.inMilliseconds;
      if (fresh &&
          previous.device == file.device &&
          previous.format == file.format &&
          swiftJson(previous.snapshot) == swiftJson(file.snapshot)) {
        return false;
      }
    } else if (file.snapshot.isEmpty) {
      return false;
    }
    final bytes = await file.encoded();
    await storage.write(mediaSyncDirectory, '${device.installId}.$mediaSyncFileExtension', bytes);
    return true;
  }
}
