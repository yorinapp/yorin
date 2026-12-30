/// Sizes of what the app keeps on disk and clearing the caches (Settings › Advanced › Data and storage; iOS
/// `ImageLoader.clear()` and the download folder's size). The cover cache is `cached_network_image`'s default
/// store, the page cache is the reader's `PageDiskCache`; both live under the temporary directory.
library;

import 'dart:io';

import 'package:flutter/painting.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../data/db/yorin_database.dart';
import '../../data/downloads/download_paths.dart';

/// One kind of stored data.
class StorageUsage {
  const StorageUsage({this.covers = 0, this.pages = 0, this.downloads = 0, this.database = 0});

  final int covers;
  final int pages;
  final int downloads;
  final int database;

  int get total => covers + pages + downloads + database;
}

abstract interface class StorageService {
  Future<StorageUsage> usage();

  /// Clears the decoded images in memory and the downloaded covers on disk.
  Future<void> clearCoverCache();

  /// Clears the reader's page cache (Android's "chapter cache") and returns how many files it deleted.
  Future<int> clearPageCache();

  /// The bytes the reader's page cache holds.
  Future<int> pageCacheSize();
}

class DiskStorageService implements StorageService {
  const DiskStorageService();

  static const coverFolder = 'libCachedImageData';
  static const pageFolders = ['yorin_reader_pages', 'page_cache', 'reader_pages', 'PageCache'];

  static Future<int> sizeOf(Directory dir) async {
    if (!await dir.exists()) return 0;
    var total = 0;
    try {
      await for (final entity in dir.list(recursive: true, followLinks: false)) {
        if (entity is File) total += await entity.length();
      }
    } on FileSystemException {
      // Files vanishing while counting are not an error.
    }
    return total;
  }

  @override
  Future<StorageUsage> usage() async {
    final temp = await getTemporaryDirectory();
    final support = await getApplicationSupportDirectory();
    var pages = 0;
    for (final name in pageFolders) {
      pages += await sizeOf(Directory(p.join(temp.path, name)));
    }
    var database = 0;
    final file = File(p.join(support.path, YorinDatabase.fileName));
    if (await file.exists()) database += await file.length();
    return StorageUsage(
      covers: await sizeOf(Directory(p.join(temp.path, coverFolder))),
      pages: pages,
      downloads: await sizeOf(DownloadPaths.rootIn(support)),
      database: database,
    );
  }

  @override
  Future<void> clearCoverCache() async {
    PaintingBinding.instance.imageCache
      ..clear()
      ..clearLiveImages();
    final temp = await getTemporaryDirectory();
    final dir = Directory(p.join(temp.path, coverFolder));
    if (await dir.exists()) await dir.delete(recursive: true);
  }

  @override
  Future<int> pageCacheSize() async {
    final temp = await getTemporaryDirectory();
    var total = 0;
    for (final name in pageFolders) {
      total += await sizeOf(Directory(p.join(temp.path, name)));
    }
    return total;
  }

  @override
  Future<int> clearPageCache() async {
    final temp = await getTemporaryDirectory();
    var deleted = 0;
    for (final name in pageFolders) {
      final dir = Directory(p.join(temp.path, name));
      if (!await dir.exists()) continue;
      await for (final entity in dir.list(recursive: true, followLinks: false)) {
        if (entity is File) deleted++;
      }
      await dir.delete(recursive: true);
    }
    return deleted;
  }
}

final storageServiceProvider = Provider<StorageService>((ref) => const DiskStorageService());
