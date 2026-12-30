/// Folder sync (iOS `MangaSync/SyncFolder.swift`, `SyncFile.swift`, `SyncEngine.swift`): every device writes one file
/// of its library, progress and categories into a shared folder and merges the others' files, with the contract's
/// merge rule (`contracts/fixtures/sync/merge-cases.json`). Each device only ever writes its own file, so two devices
/// never write the same file, and a merge is safe to run any number of times.
///
/// The file holds contract rows (the same ones account sync pushes), gzipped JSON, in
/// `<folder>/Yorin Sync/rows/<installId>.json.gz`. No Flutter imports.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import '../cloud_database.dart';
import '../cloud_json.dart';
import '../cloud_row.dart';
import '../cloud_sync_engine.dart';

/// One app install taking part in folder sync.
class FolderSyncDevice {
  const FolderSyncDevice({
    required this.installId,
    required this.name,
    this.brand = 'Yorin',
    this.model = '',
    this.appVersion = '',
  });

  final String installId;
  final String name;
  final String brand;
  final String model;
  final String appVersion;

  JsonMap toJson() => {'id': installId, 'n': name, 'b': brand, 'm': model, 'v': appVersion};

  static FolderSyncDevice? fromJson(Object? json) {
    final object = Cj.object(json);
    final id = object == null ? null : Cj.string(object['id']);
    if (object == null || id == null || id.isEmpty) return null;
    return FolderSyncDevice(
      installId: id,
      name: Cj.string(object['n']) ?? '',
      brand: Cj.string(object['b']) ?? '',
      model: Cj.string(object['m']) ?? '',
      appVersion: Cj.string(object['v']) ?? '',
    );
  }

  @override
  bool operator ==(Object other) =>
      other is FolderSyncDevice &&
      other.installId == installId &&
      other.name == name &&
      other.brand == brand &&
      other.model == model &&
      other.appVersion == appVersion;

  @override
  int get hashCode => Object.hash(installId, name, brand, model, appVersion);
}

/// Another device seen in the folder.
class FolderSyncPeer {
  const FolderSyncPeer({required this.device, required this.writtenAt, required this.libraryCount});

  final FolderSyncDevice device;

  /// When it last wrote its file, ms since epoch.
  final int writtenAt;
  final int libraryCount;

  String get id => device.installId;

  JsonMap toJson() => {'d': device.toJson(), 'at': writtenAt, 'lib': libraryCount};

  static FolderSyncPeer? fromJson(Object? json) {
    final object = Cj.object(json);
    final device = object == null ? null : FolderSyncDevice.fromJson(object['d']);
    if (object == null || device == null) return null;
    return FolderSyncPeer(
      device: device,
      writtenAt: Cj.integer(object['at']) ?? 0,
      libraryCount: Cj.integer(object['lib']) ?? 0,
    );
  }
}

/// A file from a newer build that older readers must not merge.
class FolderSyncNewerFormat implements Exception {
  const FolderSyncNewerFormat(this.deviceName);
  final String deviceName;
  @override
  String toString() => '$deviceName uses a newer sync format. Update the app on this device to sync with it.';
}

/// `Yorin Sync/rows/<installId>.json.gz`: one device's rows and who wrote them.
///
/// Versioning as iOS: `fv` is the version that wrote the file, `mr` the oldest reader that understands it. A change
/// older readers would misread raises `mr`, and they skip the file and say so.
class FolderSyncFile {
  FolderSyncFile({required this.device, required this.writtenAt, required this.rows});

  static const formatVersion = 1;
  static const minReaderVersion = 1;

  final FolderSyncDevice device;
  final int writtenAt;
  final List<CloudRow> rows;

  int get libraryCount =>
      rows.where((r) => r.table == CloudTable.library && !r.deleted && (r.data['favorite'] ?? true) != false).length;

  /// The rows in a fixed order, so two writes of the same state are byte-identical.
  static List<CloudRow> ordered(Iterable<CloudRow> rows) =>
      rows.toList()..sort((a, b) {
        final t = a.table.index.compareTo(b.table.index);
        return t != 0 ? t : a.key.compareTo(b.key);
      });

  JsonMap toJson() => {
    'fv': formatVersion,
    'mr': minReaderVersion,
    'd': device.toJson(),
    'at': writtenAt,
    'rows': [
      for (final row in ordered(rows)) {'t': row.table.name, ...row.toJson()},
    ],
  };

  /// The rows alone as JSON text, to tell whether a file would say what the one there already says.
  String get rowsFingerprint => jsonEncode([for (final row in ordered(rows)) {'t': row.table.name, ...row.toJson()}]);

  static FolderSyncFile decode(JsonMap json) {
    final device = FolderSyncDevice.fromJson(json['d']);
    if (device == null) throw const FormatException('not a sync file');
    if ((Cj.integer(json['mr']) ?? 1) > formatVersion) throw FolderSyncNewerFormat(device.name);
    final rows = <CloudRow>[];
    for (final raw in (json['rows'] as List?) ?? const []) {
      final object = Cj.object(raw);
      final table = object == null ? null : CloudTable.fromName(Cj.string(object['t']));
      if (object == null || table == null) continue;
      final row = CloudRow.fromJson(table, object);
      if (row != null) rows.add(row);
    }
    return FolderSyncFile(device: device, writtenAt: Cj.integer(json['at']) ?? 0, rows: rows);
  }

  /// Gzipped JSON bytes, made off the main isolate.
  Future<List<int>> encoded() => Isolate.run(() => gzip.encode(utf8.encode(jsonEncode(toJson()))));

  /// Reads plain or gzipped JSON.
  static Future<FolderSyncFile> read(List<int> bytes) async {
    final json = await Isolate.run(() {
      final plain = bytes.length > 2 && bytes[0] == 0x1f && bytes[1] == 0x8b ? gzip.decode(bytes) : bytes;
      return jsonDecode(utf8.decode(plain));
    });
    final object = Cj.object(json);
    if (object == null) throw const FormatException('not a sync file');
    return decode(object);
  }
}

/// The shared folder: `<picked folder>/Yorin Sync/rows/<installId>.json.gz`, one file per device.
class FolderSyncFolder {
  const FolderSyncFolder(this.root);

  static const directoryName = 'Yorin Sync';
  static const rowsName = 'rows';
  static const fileExtension = 'json.gz';

  final Directory root;

  Directory get rowsDirectory => Directory('${root.path}${Platform.pathSeparator}$directoryName${Platform.pathSeparator}$rowsName');

  File file(String installId) => File('${rowsDirectory.path}${Platform.pathSeparator}$installId.$fileExtension');

  /// The real file name behind an iCloud placeholder (`.name.json.gz.icloud`), if it is one.
  static String? placeholderTarget(String name) {
    if (!name.startsWith('.') || !name.endsWith('.icloud')) return null;
    final target = name.substring(1, name.length - '.icloud'.length);
    return target.endsWith('.$fileExtension') ? target : null;
  }

  /// The device files on this device, and the names still downloading from a cloud drive.
  Future<({List<File> ready, List<String> pending})> list() async {
    final ready = <File>[];
    final pending = <String>[];
    final directory = rowsDirectory;
    if (!await directory.exists()) return (ready: ready, pending: pending);
    await for (final entity in directory.list(followLinks: false)) {
      if (entity is! File) continue;
      final name = entity.uri.pathSegments.last;
      final placeholder = placeholderTarget(name);
      if (placeholder != null) {
        pending.add(placeholder);
        continue;
      }
      if (name.startsWith('.') || !name.endsWith('.$fileExtension')) continue;
      ready.add(entity);
    }
    ready.sort((a, b) => a.path.compareTo(b.path));
    pending.removeWhere((p) => ready.any((f) => f.uri.pathSegments.last == p));
    return (ready: ready, pending: pending);
  }

  /// Writes through a temporary file and a rename, so a drive never hands out a half-written file.
  Future<void> write(List<int> bytes, String installId) async {
    await rowsDirectory.create(recursive: true);
    final target = file(installId);
    final temp = File('${target.path}.tmp');
    await temp.writeAsBytes(bytes, flush: true);
    await temp.rename(target.path);
  }

  /// "Forget device": removes its file. What it synced stays on the others.
  Future<void> remove(String installId) async {
    final target = file(installId);
    if (await target.exists()) await target.delete();
  }
}

class FolderSyncResult {
  FolderSyncResult({
    required this.report,
    required this.peers,
    required this.pending,
    required this.problems,
    required this.wroteFile,
  });

  /// What the other devices' files changed here.
  final CloudApplyReport report;
  final List<FolderSyncPeer> peers;

  /// Device files still downloading from a cloud drive; read on a later sync.
  final List<String> pending;

  /// Files that could not be read, with why.
  final List<String> problems;

  /// Whether this device's file was rewritten (it is left alone when nothing changed).
  final bool wroteFile;

  int get changes => report.total;
}

/// One sync: read every other device's file, merge them into the database, publish this device's merged state.
class FolderSyncRunner {
  FolderSyncRunner({
    required this.database,
    required this.folder,
    required this.device,
    this.heartbeat = const Duration(hours: 6),
  });

  final CloudDatabase database;
  final FolderSyncFolder folder;
  final FolderSyncDevice device;

  /// An unchanged file is still rewritten after this long, so the others see the device is alive.
  final Duration heartbeat;

  Future<FolderSyncResult> run({DateTime? now}) async {
    final time = now ?? DateTime.now();
    final listing = await folder.list();
    final remotes = <FolderSyncFile>[];
    FolderSyncFile? own;
    final problems = <String>[];
    final ownName = folder.file(device.installId).uri.pathSegments.last;
    for (final file in listing.ready) {
      final name = file.uri.pathSegments.last;
      final isOwn = name == ownName;
      try {
        final parsed = await FolderSyncFile.read(await file.readAsBytes());
        if (isOwn || parsed.device.installId == device.installId) {
          if (isOwn) own = parsed;
        } else {
          remotes.add(parsed);
        }
      } catch (e) {
        // Our own file unreadable is not a problem: it is about to be rewritten.
        if (!isOwn) problems.add('$name: ${e is FolderSyncNewerFormat ? e : 'not a readable sync file'}');
      }
    }
    final report = CloudApplyReport();
    final incoming = [for (final remote in remotes) ...remote.rows];
    if (incoming.isNotEmpty) {
      final applied = await database.quietly(() => database.applyFromFolder(incoming));
      report
        ..library += applied.library
        ..progress += applied.progress
        ..categories += applied.categories
        ..added += applied.added;
    }
    final file = FolderSyncFile(
      device: device,
      writtenAt: time.millisecondsSinceEpoch,
      rows: await database.allRows(),
    );
    final wrote = await _publish(file, own, time);
    return FolderSyncResult(
      report: report,
      peers: [
        for (final remote in remotes)
          FolderSyncPeer(device: remote.device, writtenAt: remote.writtenAt, libraryCount: remote.libraryCount),
      ]..sort((a, b) => b.writtenAt.compareTo(a.writtenAt)),
      pending: listing.pending,
      problems: problems,
      wroteFile: wrote,
    );
  }

  /// Writes this device's file unless it would say the same as the one already there. A device with nothing yet
  /// writes none.
  Future<bool> _publish(FolderSyncFile file, FolderSyncFile? previous, DateTime now) async {
    if (previous != null) {
      final fresh = now.millisecondsSinceEpoch - previous.writtenAt < heartbeat.inMilliseconds;
      if (fresh && previous.device == file.device && previous.rowsFingerprint == file.rowsFingerprint) return false;
    } else if (file.rows.isEmpty) {
      return false;
    }
    await folder.write(await file.encoded(), device.installId);
    return true;
  }
}
