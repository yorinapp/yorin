import 'package:flutter/services.dart';

import '../../../data/account/folder/manga/sync_storage.dart';

/// Folder sync in an Android document tree (`app.yorin/sync_folder`, `SyncFolderChannel.kt`): the `content://` URI the
/// native app's `folder_sync_tree_uri` held, still granted after the in-place update.
class SafSyncStorage implements SyncStorage {
  const SafSyncStorage(this.tree);

  /// A folder path that is a document tree rather than a file path.
  static bool isTree(String path) => path.startsWith('content://');

  static const _channel = MethodChannel('app.yorin/sync_folder');

  final String tree;

  Map<String, Object?> _args(String dir, [String? name, List<int>? bytes]) => {
    'tree': tree,
    'dir': dir,
    'name': ?name,
    if (bytes != null) 'bytes': bytes is Uint8List ? bytes : Uint8List.fromList(bytes),
  };

  /// Asks for a folder with the system's tree picker and keeps the grant. Null when cancelled.
  static Future<({String uri, String name})?> pick() async {
    final result = await _channel.invokeMapMethod<String, String>('pick');
    final uri = result?['uri'];
    return uri == null ? null : (uri: uri, name: result?['name'] ?? '');
  }

  @override
  Future<List<String>> list(String directory) async =>
      (await _channel.invokeListMethod<String>('list', _args(directory))) ?? const [];

  @override
  Future<List<int>?> read(String directory, String name) =>
      _channel.invokeMethod<Uint8List>('read', _args(directory, name));

  @override
  Future<void> write(String directory, String name, List<int> bytes) =>
      _channel.invokeMethod<void>('write', _args(directory, name, bytes));

  @override
  Future<void> remove(String directory, String name) => _channel.invokeMethod<void>('remove', _args(directory, name));

  @override
  Future<bool> exists(String directory, String name) async =>
      (await _channel.invokeMethod<bool>('exists', _args(directory, name))) ?? false;
}
