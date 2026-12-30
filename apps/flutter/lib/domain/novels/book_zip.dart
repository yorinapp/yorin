/// A read-only view of a zip file held in memory (EPUBs, comics, FB2 archives): entries by exact name.
library;

import 'dart:typed_data';

import 'package:archive/archive.dart';

class BookZip {
  BookZip._(this._archive, this._byName);

  final Archive _archive;
  final Map<String, ArchiveFile> _byName;

  /// Throws a [FormatException] when [data] is not a readable zip.
  factory BookZip(Uint8List data) {
    final Archive archive;
    try {
      archive = ZipDecoder().decodeBytes(data);
    } catch (e) {
      throw FormatException('not a zip: $e');
    }
    final byName = <String, ArchiveFile>{};
    for (final file in archive.files) {
      byName.putIfAbsent(file.name, () => file);
    }
    if (byName.isEmpty) throw const FormatException('empty zip');
    return BookZip._(archive, byName);
  }

  /// Every entry name (directories end in `/`).
  Iterable<String> get names => _byName.keys;

  int get length => _archive.length;

  bool contains(String name) => _byName.containsKey(name);

  /// The bytes of the entry [name], or null when there is none (or it cannot be inflated). [limit] cuts the result.
  Uint8List? contents(String name, {int? limit}) {
    final file = _byName[name];
    if (file == null || !file.isFile) return null;
    try {
      final bytes = file.readBytes();
      if (bytes == null) return null;
      if (limit != null && bytes.length > limit) return Uint8List.sublistView(bytes, 0, limit);
      return bytes;
    } catch (_) {
      return null;
    }
  }
}
