/// The setup half of a sync (iOS `YorinAccount/Setup/SetupSync.swift`). No Flutter imports.
library;

import 'setup_mirror.dart';

/// What one sync did with setup rows.
class SetupSyncReport {
  /// Rows pulled and merged this sync.
  int pulled = 0;
  int pushed = 0;

  /// Items set up on this device (installed, added or updated).
  int installed = 0;
  int removed = 0;
  int needsUser = 0;
  int failed = 0;

  /// This device's own changes found since the last sync.
  int collected = 0;

  /// Why part of setup sync didn't finish (pushing or catching up); the library sync went on.
  String? error;

  /// Something the user should hear about: items were set up or removed here.
  bool get changedDevice => installed > 0 || removed > 0;
}

/// This device's side of setup sync: what it has, and how it sets up what the account holds.
abstract interface class SetupSyncDevice {
  /// The device's setup as it is now.
  Future<SetupCollection> collect();

  /// Plans and applies the mirror's pending rows. Called after each pull.
  Future<SetupSyncReport> apply(SetupMirror mirror);
}

/// The setup half of a sync (`CloudSyncEngine` runs it around the library rows).
class SetupSyncHooks {
  const SetupSyncHooks({required this.mirror, required this.device});
  final SetupMirror mirror;
  final SetupSyncDevice device;
}
