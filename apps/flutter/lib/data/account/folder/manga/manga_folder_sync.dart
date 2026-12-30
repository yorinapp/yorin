/// One folder sync on the native format (iOS `SyncEngine.swift`, `SyncFile.swift`): read every other device's
/// `Shiori Sync/devices/<installID>.json`, merge them with this device's state in one transaction, and publish this
/// device's merged state as its own file. Each device writes only its own file, so a merge is safe to run any number
/// of times on any number of devices, and the apps (iOS, Android, desktop, this one) read each other's files.
/// No Flutter imports.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import '../../../db/off_main_read.dart';
import '../../../db/yorin_database.dart';
import '../../cloud_database.dart';
import '../../cloud_sync_engine.dart';
import '../folder_sync.dart' show FolderSyncDevice, FolderSyncPeer, FolderSyncResult;
import 'sync_database.dart';
import 'sync_extras.dart';
import 'sync_model.dart';
import 'sync_storage.dart';

const syncDevicesDirectory = 'devices';
const syncFileExtension = 'json';

/// Plain or gzipped JSON.
List<int> _unzip(List<int> bytes) => bytes.length > 2 && bytes[0] == 0x1f && bytes[1] == 0x8b ? gzip.decode(bytes) : bytes;

SyncDevice _syncDevice(FolderSyncDevice d) =>
    SyncDevice(installId: d.installId, name: d.name, brand: d.brand, model: d.model, appVersion: d.appVersion);

typedef _Args = ({List<Uint8List> remotes, String id, String name});
typedef _Applied = ({int added, int changed, int chapters, int categories, int tracks, Uint8List snapshot});

/// Runs in the write isolate: decodes the other devices' files, merges them in and returns this device's new state.
_Applied _applyRemotes(YorinDatabase database, _Args args) {
  final remotes = [for (final bytes in args.remotes) SyncFile.decode(_unzip(bytes)).snapshot];
  final outcome = applySync(database.raw, remotes, device: SyncPositionDevice(args.id, args.name));
  final r = outcome.report;
  return (
    added: r.mangaAdded,
    changed: r.mangaChanged,
    chapters: r.chaptersChanged,
    categories: r.categoriesChanged,
    tracks: r.tracksChanged,
    snapshot: Uint8List.fromList(utf8.encode(swiftJson(outcome.snapshot))),
  );
}

class MangaFolderSyncRunner {
  MangaFolderSyncRunner({
    required this.cloud,
    required this.storage,
    required this.device,
    this.heartbeat = const Duration(hours: 6),
    this.extras,
  });

  /// The synced settings and custom covers (iOS `AppSyncExtras`); without it a device passes its own file's through.
  final SyncExtrasStore? extras;

  final CloudDatabase cloud;
  final SyncStorage storage;
  final FolderSyncDevice device;

  /// An unchanged file is still rewritten after this long, so the others see the device is alive.
  final Duration heartbeat;

  YorinDatabase get _database => cloud.database;

  Future<FolderSyncResult> run({DateTime? now}) async {
    final time = now ?? DateTime.now();
    final listing = await listSyncFiles(storage, syncDevicesDirectory, syncFileExtension);
    final ownName = '${device.installId}.$syncFileExtension';
    final remotes = <SyncFile>[];
    final remoteBytes = <Uint8List>[];
    SyncFile? own;
    final problems = <String>[];
    for (final name in listing.ready) {
      final isOwn = name == ownName;
      try {
        final bytes = await storage.read(syncDevicesDirectory, name);
        if (bytes == null) continue;
        final file = SyncFile.decode(_unzip(bytes));
        if (isOwn || file.device.installId == device.installId) {
          if (isOwn) own = file;
        } else {
          remotes.add(file);
          remoteBytes.add(Uint8List.fromList(bytes));
        }
      } catch (e) {
        // Our own file unreadable is not a problem: it is about to be rewritten.
        if (!isOwn) problems.add('$name: ${e is SyncNewerFormat ? e : 'not a readable sync file'}');
      }
    }
    final applied = await cloud.quietly(
      () => writeOffMainIsolate(_database, CloudDatabase.appliedTables, (remotes: remoteBytes, id: device.installId, name: device.name), _applyRemotes),
    );
    final snapshot = SyncSnapshot.read(jsonDecode(utf8.decode(applied.snapshot)));
    // What every device published, merged with this device's own settings and covers (the latest change per key
    // wins), applied here, and published as this device's state.
    SyncExtras? published = own?.extras;
    final store = extras;
    if (store != null) {
      final local = await store.localExtras(storage);
      final merged = SyncExtras.merge([local, for (final remote in remotes) ?remote.extras]);
      final outcome = await store.apply(merged, storage);
      published = outcome.extras;
    }
    final file = SyncFile(
      device: _syncDevice(device),
      writtenAt: time.millisecondsSinceEpoch,
      snapshot: snapshot,
      extras: published,
    );
    final wrote = await _publish(file, own, time);
    return FolderSyncResult(
      report: CloudApplyReport(
        added: applied.added,
        library: applied.changed + applied.tracks,
        progress: applied.chapters,
        categories: applied.categories,
      ),
      peers: [
        for (final remote in remotes)
          FolderSyncPeer(
            device: FolderSyncDevice(
              installId: remote.device.installId,
              name: remote.device.name,
              brand: remote.device.brand,
              model: remote.device.model,
              appVersion: remote.device.appVersion,
            ),
            writtenAt: remote.writtenAt,
            libraryCount: remote.snapshot.manga.where((m) => m.library.value.favorite).length,
          ),
      ]..sort((a, b) => b.writtenAt.compareTo(a.writtenAt)),
      pending: listing.pending,
      problems: problems,
      wroteFile: wrote,
    );
  }

  /// Writes this device's file unless it would say the same as the one already there. A device with nothing yet
  /// writes none.
  Future<bool> _publish(SyncFile file, SyncFile? previous, DateTime now) async {
    if (previous != null) {
      final fresh = now.millisecondsSinceEpoch - previous.writtenAt < heartbeat.inMilliseconds;
      if (fresh &&
          previous.device == file.device &&
          previous.format == file.format &&
          swiftJson(previous.snapshot) == swiftJson(file.snapshot) &&
          swiftJson(previous.extras?.toJson()) == swiftJson(file.extras?.toJson())) {
        return false;
      }
    } else if (file.snapshot.manga.isEmpty && file.snapshot.categories.isEmpty) {
      return false;
    }
    final bytes = await Isolate.run(file.encoded);
    await storage.write(syncDevicesDirectory, '${device.installId}.$syncFileExtension', bytes);
    return true;
  }

  /// "Forget device": removes its file. What it synced stays on the others.
  Future<void> forget(String installId) => storage.remove(syncDevicesDirectory, '$installId.$syncFileExtension');
}
