/// Where Books keeps its files (iOS `NovelFiles`): `<app support>/novels/{books,covers}`. A path saved in the
/// database is relative to the `novels` folder (`books/<sha256>.<ext>`), so a moved container or a restore keeps them.
library;

import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../../data/db/novel_records.dart';
import '../../../sources/js/js_sources_provider.dart';

class NovelFiles {
  const NovelFiles(this.root);

  /// `<app support>/novels`.
  final Directory root;

  static NovelFiles under(Directory appSupport) => NovelFiles(Directory(p.join(appSupport.path, 'novels')));

  Directory get books => Directory(p.join(root.path, 'books'));
  Directory get covers => Directory(p.join(root.path, 'covers'));

  /// The `file_path` stored for a book with this hash.
  static String relativeBookPath(String sha256, {String ext = 'epub'}) => 'books/$sha256.$ext';

  /// The hex part of a `sha256:<hex>` url.
  static String? hashIn(String url) => url.startsWith('sha256:') ? url.substring('sha256:'.length) : null;

  File file(String relative) => File(p.join(root.path, relative));

  File coverFile(String sha256) => File(p.join(covers.path, '$sha256.img'));

  /// The imported file of a book (EPUB, PDF or another format), when it is on this device.
  File? bookFile(NovelRecord novel) {
    final candidates = <String>[
      ?novel.filePath,
    ];
    final sha = novel.fileSha256 ?? hashIn(novel.url);
    if (sha != null) {
      candidates.addAll([relativeBookPath(sha), relativeBookPath(sha, ext: 'pdf')]);
    }
    for (final relative in candidates) {
      final f = file(relative);
      if (f.existsSync()) return f;
    }
    return null;
  }

  /// The format of an imported file Yorin does not read itself (`mobi`, `fb2.zip`, ...), from its stored extension.
  static String? otherFormat(NovelRecord novel) {
    final path = novel.filePath;
    if (path == null) return null;
    final name = p.basename(path);
    final dot = name.indexOf('.');
    if (dot < 0) return null;
    final ext = name.substring(dot + 1).toLowerCase();
    return const ['epub', 'pdf', ''].contains(ext) ? null : ext;
  }

  /// Copies [data] to `books/<sha>.<ext>` (or moves [moving] there) and keeps [cover] next to it.
  Future<void> store(List<int> data, {required String sha256, required String ext, List<int>? cover, File? moving}) async {
    await books.create(recursive: true);
    final destination = file(relativeBookPath(sha256, ext: ext));
    if (!await destination.exists()) {
      if (moving != null) {
        try {
          await moving.rename(destination.path);
        } on FileSystemException {
          await moving.copy(destination.path);
          await moving.delete();
        }
      } else {
        final temp = File('${destination.path}.part');
        await temp.writeAsBytes(data, flush: true);
        await temp.rename(destination.path);
      }
    } else if (moving != null) {
      try {
        await moving.delete();
      } catch (_) {}
    }
    if (cover != null && cover.isNotEmpty) {
      await covers.create(recursive: true);
      try {
        await coverFile(sha256).writeAsBytes(cover, flush: true);
      } catch (_) {}
    }
  }
}

final novelFilesProvider = FutureProvider<NovelFiles>((ref) async {
  final root = await ref.watch(jsStorageDirectoryProvider.future);
  return NovelFiles.under(root);
});
