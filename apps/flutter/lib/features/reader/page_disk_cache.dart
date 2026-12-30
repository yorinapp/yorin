/// The reader's second cache tier: page files in the cache directory, between the memory cache and the network. It
/// survives leaving the reader, so reopening a chapter (or going back a chapter) does not download again, and the
/// system may clear it any time. Bounded by size; the least recently written or read files go first.
library;

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

class PageDiskCache {
  PageDiskCache({Future<Directory> Function()? directory, this.maxBytes = 256 * 1024 * 1024})
      : _directory = directory ?? _defaultDirectory;

  final Future<Directory> Function() _directory;
  final int maxBytes;
  Directory? _resolved;
  int _writesSinceTrim = 0;

  /// Set when the cache directory cannot be had (no platform plugin, a read-only volume): every call then returns at
  /// once, and the reader goes straight to the network.
  bool _unavailable = false;

  static Future<Directory> _defaultDirectory() async =>
      Directory(p.join((await getTemporaryDirectory()).path, 'yorin_reader_pages'));

  /// The file name for [key]: a hash, so URLs of any length and characters are safe.
  static String fileNameFor(String key) => sha1.convert(key.codeUnits).toString();

  Future<Directory> _dir() async {
    final existing = _resolved;
    if (existing != null) return existing;
    final dir = await _directory();
    await dir.create(recursive: true);
    return _resolved = dir;
  }

  /// The cached bytes, or null. A read refreshes the file's age.
  Future<Uint8List?> read(String key) async {
    if (_unavailable) return null;
    try {
      final file = File(p.join((await _dir()).path, fileNameFor(key)));
      if (!await file.exists()) return null;
      final bytes = await file.readAsBytes();
      unawaited(file.setLastModified(DateTime.now()).then<void>((_) {}, onError: (Object _) {}));
      return bytes;
    } catch (_) {
      _unavailable = _resolved == null;
      return null;
    }
  }

  Future<void> write(String key, Uint8List bytes) async {
    if (_unavailable) return;
    try {
      final dir = await _dir();
      final target = File(p.join(dir.path, fileNameFor(key)));
      // Written beside, then renamed, so a reader never sees half a page.
      final temp = File('${target.path}.part');
      await temp.writeAsBytes(bytes, flush: false);
      await temp.rename(target.path);
      if (++_writesSinceTrim >= 16) {
        _writesSinceTrim = 0;
        unawaited(trim());
      }
    } catch (_) {
      // A full or read-only cache directory only costs the next download.
      _unavailable = _resolved == null;
    }
  }

  /// Deletes the oldest files until the total fits [maxBytes].
  Future<void> trim() async {
    try {
      final dir = await _dir();
      final files = <(File, int, DateTime)>[];
      var total = 0;
      await for (final entity in dir.list()) {
        if (entity is! File) continue;
        final stat = await entity.stat();
        files.add((entity, stat.size, stat.modified));
        total += stat.size;
      }
      if (total <= maxBytes) return;
      files.sort((a, b) => a.$3.compareTo(b.$3));
      for (final (file, size, _) in files) {
        if (total <= maxBytes) break;
        await file.delete();
        total -= size;
      }
    } catch (_) {
      // Trimming is best effort.
    }
  }

  /// Removes every cached page (a "clear cache" action).
  Future<void> clear() async {
    try {
      final dir = await _dir();
      if (await dir.exists()) await dir.delete(recursive: true);
      _resolved = null;
    } catch (_) {
      // Nothing to clear.
    }
  }
}
