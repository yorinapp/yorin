/// Android: a notification when installed extensions have updates (native `ExtensionApiWorker`, channel
/// `ext_apk_update_channel`, id `ID_UPDATES_TO_EXTS`). It is posted when the count changes to more than zero, and
/// removed when nothing is left to update. Watch once at startup.
library;

import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/l10n.dart';
import '../sources/sources_catalog.dart' show uniqueCatalogProvider;
import 'notification_backend.dart';
import 'notification_providers.dart' show notificationBackendProvider;

const extensionUpdatesNotificationId = 'extension-updates';

final extensionUpdateNotificationProvider = Provider<void>((ref) {
  if (!Platform.isAndroid) return;
  final backend = ref.watch(notificationBackendProvider);
  var shown = 0;
  ref.listen(uniqueCatalogProvider, (_, entries) {
    final count = entries.where((e) => e.installed && e.hasUpdate).length;
    if (count == shown) return;
    shown = count;
    unawaited(() async {
      try {
        if (count == 0) {
          await backend.cancel(extensionUpdatesNotificationId);
        } else {
          final l10n = currentL10n();
          await backend.show(AppNotification(
            identifier: extensionUpdatesNotificationId,
            title: l10n.notifyExtensionUpdatesTitle,
            body: l10n.notifyExtensionUpdatesBody(count),
            channel: NotificationChannel.extensionUpdates,
          ));
        }
      } catch (_) {
        // No permission: the Sources screen still shows the updates.
      }
    }());
  });
});
