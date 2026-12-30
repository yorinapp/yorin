/// Custom covers (iOS `CustomCovers`): a cover the user picked for a series, kept as a file in the app's support
/// folder and shown instead of the source's. Local and library series can have one. Folder sync carries them
/// ([SyncCoverPort]): each change is logged with its time and, once published, its name in the sync folder.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:isolate' show Isolate;
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../data/account/folder/manga/sync_extras.dart';

class CustomCovers implements SyncCoverPort {
  CustomCovers({Future<Directory> Function()? directory, DateTime Function()? clock})
    : _directory = directory ?? _defaultDirectory,
      _clock = clock ?? DateTime.now;

  final Future<Directory> Function() _directory;
  final DateTime Function() _clock;

  /// The longest side of a synced cover, in pixels (iOS `AppSyncExtras.coverSize`).
  static const syncCoverSize = 600;

  static Future<Directory> _defaultDirectory() async =>
      Directory(p.join((await getApplicationSupportDirectory()).path, 'custom_covers'));

  Future<File> _file(int mangaId) async => File(p.join((await _directory()).path, '$mangaId.jpg'));

  /// Not a number, so it is never taken for a cover.
  Future<File> _logFile() async => File(p.join((await _directory()).path, '.sync.json'));

  /// The cover's `file://` URL when the series has one.
  Future<String?> urlOf(int mangaId) async {
    try {
      final file = await _file(mangaId);
      return await file.exists() ? file.uri.toString() : null;
    } catch (_) {
      return null;
    }
  }

  Future<void> set(Uint8List bytes, int mangaId) async {
    await _write(bytes, mangaId);
    await logChange(CoverSyncEntry(_clock().millisecondsSinceEpoch, null), mangaId);
  }

  Future<void> _write(Uint8List bytes, int mangaId) async {
    final file = await _file(mangaId);
    await file.parent.create(recursive: true);
    await file.writeAsBytes(bytes, flush: true);
  }

  Future<void> reset(int mangaId) async {
    await _remove(mangaId);
    await logChange(CoverSyncEntry(_clock().millisecondsSinceEpoch, null), mangaId);
  }

  Future<void> _remove(int mangaId) async {
    try {
      final file = await _file(mangaId);
      if (await file.exists()) await file.delete();
    } catch (_) {
      // Nothing to reset.
    }
  }

  /// Library and local series may have a custom cover (iOS `CustomCovers.canChange`).
  static bool canChange({required bool favorite, required bool local}) => favorite || local;

  // MARK: Folder sync

  @override
  Future<Set<int>> withCover() async {
    final dir = await _directory();
    if (!await dir.exists()) return {};
    final ids = <int>{};
    await for (final e in dir.list(followLinks: false)) {
      final id = e is File ? int.tryParse(p.basenameWithoutExtension(e.path)) : null;
      if (id != null) ids.add(id);
    }
    return ids;
  }

  @override
  Future<Map<int, CoverSyncEntry>> log() async {
    try {
      final file = await _logFile();
      if (!await file.exists()) return {};
      final json = jsonDecode(await file.readAsString());
      if (json is! Map) return {};
      final all = <int, CoverSyncEntry>{};
      for (final e in json.entries) {
        final id = int.tryParse('${e.key}');
        final entry = CoverSyncEntry.read(e.value);
        if (id != null && entry != null) all[id] = entry;
      }
      return all;
    } on Object {
      return {};
    }
  }

  @override
  Future<int> version(int mangaId) async {
    final file = await _file(mangaId);
    return await file.exists() ? (await file.lastModified()).millisecondsSinceEpoch : 0;
  }

  @override
  Future<void> logChange(CoverSyncEntry entry, int mangaId) async {
    final all = await log();
    all[mangaId] = entry;
    final file = await _logFile();
    await file.parent.create(recursive: true);
    await file.writeAsString(jsonEncode({for (final e in all.entries) '${e.key}': e.value.toJson()}), flush: true);
  }

  @override
  Future<Uint8List?> syncCopy(int mangaId) async {
    try {
      final file = await _file(mangaId);
      if (!await file.exists()) return null;
      final bytes = await file.readAsBytes();
      return await Isolate.run(() => _jpegCopy(bytes));
    } on Object {
      return null;
    }
  }

  /// [bytes] as a JPEG of at most [syncCoverSize] pixels on the long side (quality 80), or null if not an image.
  static Uint8List? _jpegCopy(Uint8List bytes) {
    final image = img.decodeImage(bytes);
    if (image == null) return null;
    final longest = image.width > image.height ? image.width : image.height;
    final scaled = longest > syncCoverSize
        ? img.copyResize(
            image,
            width: image.width >= image.height ? syncCoverSize : null,
            height: image.height > image.width ? syncCoverSize : null,
            interpolation: img.Interpolation.average,
          )
        : image;
    return Uint8List.fromList(img.encodeJpg(scaled, quality: 80));
  }

  @override
  Future<void> applySynced(
    Uint8List? data, {
    required String? name,
    required int changedAt,
    required int mangaId,
  }) async {
    if (data != null) {
      if (img.decodeImage(data) == null) throw const FormatException('not an image');
      await _write(data, mangaId);
    } else {
      await _remove(mangaId);
    }
    await logChange(CoverSyncEntry(changedAt, name), mangaId);
  }
}

final customCoversProvider = Provider<CustomCovers>((ref) => CustomCovers());
