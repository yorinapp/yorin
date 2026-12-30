/// What "Download from…" picked per title (iOS `DownloadSourceMemory`): the stream label chosen for one title's
/// download, so its later episodes download from the same source without asking. The video download center reads it
/// through `mediaDownloadSourceLabelProvider`; the stream picker's download purpose writes it through
/// [DownloadSourceMemory.remember] once a stream is picked. A device setting, never synced or backed up.
library;

import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/settings/setting_keys.dart';
import '../../data/settings/setting_value.dart';
import '../settings/settings_providers.dart';

const downloadSourceMemoryKey = StringKey('media_download_source_labels', SettingKind.string, '', synced: false);

/// Titles whose choice is kept; the oldest go first.
const _capacity = 200;

class DownloadSourceMemory {
  DownloadSourceMemory(this.ref);
  final Ref ref;

  Map<String, String> _read() {
    final raw = ref.read(stringSettingProvider(downloadSourceMemoryKey));
    if (raw.isEmpty) return {};
    try {
      final value = jsonDecode(raw);
      if (value is Map) return {for (final e in value.entries) if (e.value is String) '${e.key}': e.value as String};
    } on FormatException {
      // Starts over.
    }
    return {};
  }

  /// The label picked for [mediaId]'s earlier download, or null.
  String? label(int mediaId) => _read()['$mediaId'];

  /// Keeps [label] for [mediaId] (null forgets it): "Download from…" on a title.
  Future<void> remember(int mediaId, String? label) {
    final map = _read()..remove('$mediaId');
    if (label != null && label.isNotEmpty) map['$mediaId'] = label;
    while (map.length > _capacity) {
      map.remove(map.keys.first);
    }
    return ref.read(stringSettingProvider(downloadSourceMemoryKey).notifier).set(jsonEncode(map));
  }
}

final downloadSourceMemoryProvider = Provider<DownloadSourceMemory>(DownloadSourceMemory.new);

/// The value for `mediaDownloadSourceLabelProvider.overrideWith`.
String? Function(int mediaId) downloadSourceLabelReader(Ref ref) {
  final memory = ref.watch(downloadSourceMemoryProvider);
  return memory.label;
}
