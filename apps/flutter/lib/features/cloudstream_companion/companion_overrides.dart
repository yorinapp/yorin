/// Wires the CloudStream add-on (Android) into the app: the platform channel, and the add-on as a connection the
/// repository page, Browse and Settings › Sources list.
library;

import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:yorin_extensions/yorin_extensions.dart';

import '../stremio/data/stremio_hub.dart' show engineAddonWakeProvider;
import '../../data/backup/backup_providers.dart' show cloudStreamRepoStoreProvider;
import '../media_tracking/media_track_toasts.dart' show MediaTrackToastStyle;
import '../media_tracking/media_tracking_providers.dart' show mediaTrackingManagerProvider;
import 'companion_hub.dart';

List<Override> cloudStreamCompanionOverrides() => [
      // "CloudStream add-on updated to 1.0.4", once, as the native toast.
      companionNoticeProvider.overrideWith(
        (ref) => (message) => ref.read(mediaTrackingManagerProvider)?.toasts.show(message, style: MediaTrackToastStyle.success),
      ),
      cloudStreamPlatformProvider.overrideWith(
        (ref) => !kIsWeb && Platform.isAndroid ? MethodChannelCloudStreamPlatform() : const NoCloudStreamPlatform(),
      ),
      // Backups carry the repositories added for the add-on (top-level 7705); iOS has none and skips the field.
      // A refused call to one of its extensions wakes it and reads its new address (stremio_hub `_engineCall`).
      engineAddonWakeProvider.overrideWith(
        (ref) => () => !kIsWeb && Platform.isAndroid ? ref.read(cloudStreamCompanionProvider.notifier).wakeForCall() : Future.value(),
      ),
      cloudStreamRepoStoreProvider.overrideWith(
        (ref) => !kIsWeb && Platform.isAndroid ? CompanionBackupStore(ref.read(cloudStreamCompanionProvider.notifier)) : null,
      ),
    ];
