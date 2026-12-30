/// Feeds the Android Updates home screen widgets (`tachiyomi.presentation.widget.UpdatesGridGlanceReceiver` and
/// `...UpdatesGridCoverScreenGlanceReceiver`, `UpdatesWidgets.kt`): the newest updated library entries, one cover each,
/// as cached files plus the widget's texts, written whenever chapters change. The widget draws from that file, so a
/// widget placed with the native app shows the covers again after the first launch of this app.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../app/services/external_link_center.dart' show buildUrlScheme;
import '../../data/db/providers.dart';
import '../../data/db/repositories/history_repository.dart';
import '../../data/settings/setting_keys.dart';
import '../../data/settings/settings_providers.dart';
import '../../l10n/l10n.dart';

/// The widget's file content for [updates]: distinct entries, newest first, at most [limit].
String updatesWidgetJson(
  List<UpdateEntry> updates, {
  required Map<int, String> covers,
  required String scheme,
  required bool locked,
  required String emptyText,
  required String lockedText,
  int limit = 24,
}) {
  final seen = <int>{};
  final items = <Map<String, Object>>[];
  for (final u in updates) {
    final id = u.manga.id;
    if (id == null || !seen.add(id)) continue;
    items.add({'id': id, 'cover': covers[id] ?? ''});
    if (items.length >= limit) break;
  }
  return jsonEncode({'scheme': scheme, 'locked': locked, 'emptyText': emptyText, 'lockedText': lockedText, 'items': items});
}

typedef CoverFetch = Future<List<int>?> Function(String url);

class UpdatesWidgetSync {
  UpdatesWidgetSync({
    required this.history,
    required this.coversDirectory,
    required this.locked,
    required this.push,
    CoverFetch? fetch,
    this.scheme = buildUrlScheme,
  }) : _fetch = fetch ?? _dioFetch;

  final HistoryRepository history;
  final Future<Directory> Function() coversDirectory;
  final bool Function() locked;
  final Future<void> Function(String json) push;
  final CoverFetch _fetch;
  final String scheme;

  static Future<List<int>?> _dioFetch(String url) async {
    try {
      final r = await Dio(BaseOptions(connectTimeout: const Duration(seconds: 8), receiveTimeout: const Duration(seconds: 15)))
          .get<List<int>>(url, options: Options(responseType: ResponseType.bytes));
      return r.data;
    } catch (_) {
      return null;
    }
  }

  /// Writes the widget's data now.
  Future<void> sync() async {
    final l10n = currentL10n();
    final isLocked = locked();
    final updates = isLocked ? const <UpdateEntry>[] : history.recentUpdates(limit: 60);
    final dir = await coversDirectory();
    await dir.create(recursive: true);
    final covers = <int, String>{};
    final keep = <String>{};
    final seen = <int>{};
    for (final u in updates) {
      final id = u.manga.id;
      final url = u.manga.thumbnailUrl;
      if (id == null || url == null || url.isEmpty || !seen.add(id) || seen.length > 24) continue;
      final file = File(p.join(dir.path, '$id-${sha1.convert(utf8.encode(url)).toString().substring(0, 10)}.img'));
      keep.add(file.path);
      if (!file.existsSync()) {
        final bytes = await _fetch(url);
        if (bytes == null || bytes.isEmpty) continue;
        await file.writeAsBytes(bytes, flush: true);
      }
      covers[id] = file.path;
    }
    // Covers of entries that left the widget go.
    for (final f in dir.listSync().whereType<File>()) {
      if (!keep.contains(f.path)) f.deleteSync();
    }
    await push(updatesWidgetJson(updates, covers: covers, scheme: scheme, locked: isLocked, emptyText: l10n.widgetNoRecentUpdates, lockedText: l10n.widgetLocked));
  }
}

/// Keeps the widgets current on Android: once at start, then a few seconds after the chapters change. Watch at startup.
final updatesWidgetSyncProvider = Provider<void>((ref) {
  if (!Platform.isAndroid) return;
  const channel = MethodChannel('app.yorin/widgets');
  final sync = UpdatesWidgetSync(
    history: ref.watch(historyRepositoryProvider),
    coversDirectory: () async => Directory(p.join((await getApplicationSupportDirectory()).path, 'widget_covers')),
    locked: () => ref.read(settingsStoreProvider).value?.get(SettingKeys.useBiometrics) ?? false,
    push: (json) => channel.invokeMethod('update', {'json': json}),
  );
  Timer? timer;
  void later() {
    timer?.cancel();
    timer = Timer(const Duration(seconds: 5), () async {
      try {
        await sync.sync();
      } on MissingPluginException {
        // No widget host (tests).
      } catch (_) {
        // The widget keeps what it had.
      }
    });
  }

  final changes = ref.watch(databaseProvider).watch({'chapters', 'mangas'}, () => 0).listen((_) => later());
  ref.listen(boolSettingProvider(SettingKeys.useBiometrics), (_, _) => later());
  ref.onDispose(() {
    timer?.cancel();
    changes.cancel();
  });
  later();
});
