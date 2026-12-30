/// The translation cache: one small file per (text, languages, engine, model) key under the app cache folder, never
/// backed up. `contracts/fixtures/translation` "Cache key" defines the key; this class only stores text by key.
library;

import 'dart:io';

abstract interface class TranslationCache {
  Future<String?> get(String key);
  Future<void> put(String key, String value);
  Future<int> sizeBytes();
  Future<void> clear();
}

class DiskTranslationCache implements TranslationCache {
  DiskTranslationCache(this.directory);

  final Directory directory;

  File _file(String key) => File('${directory.path}/${key.substring(0, 2)}/$key');

  @override
  Future<String?> get(String key) async {
    try {
      final f = _file(key);
      return await f.exists() ? await f.readAsString() : null;
    } on Object {
      return null;
    }
  }

  @override
  Future<void> put(String key, String value) async {
    try {
      final f = _file(key);
      await f.parent.create(recursive: true);
      await f.writeAsString(value);
    } on Object {
      // A cache that can't be written costs only a second request.
    }
  }

  @override
  Future<int> sizeBytes() async {
    var total = 0;
    if (!await directory.exists()) return 0;
    await for (final e in directory.list(recursive: true, followLinks: false)) {
      if (e is File) total += await e.length();
    }
    return total;
  }

  @override
  Future<void> clear() async {
    if (await directory.exists()) await directory.delete(recursive: true);
  }
}

class MemoryTranslationCache implements TranslationCache {
  final Map<String, String> values = {};

  @override
  Future<String?> get(String key) async => values[key];

  @override
  Future<void> put(String key, String value) async => values[key] = value;

  @override
  Future<int> sizeBytes() async => values.values.fold<int>(0, (a, b) => a + b.length);

  @override
  Future<void> clear() async => values.clear();
}
