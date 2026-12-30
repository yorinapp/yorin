/// Fills the Sources page's "Yorin account" row and Browse's "Copy from your other devices" card
/// (`sourcesAccountSetupProvider`) from setup sync (iOS `SetupSyncSourcesSlot`). Kept in its own file: it is the only
/// place that knows the Sources page's slot.
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;

import '../../browse/browse_sources_empty.dart' show SourcesAccountSetup, sourcesAccountSetupProvider;
import '../account_controller.dart' show accountControllerProvider;
import 'setup_sync_controller.dart';
import 'setup_sync_ui.dart' show showSetupSheet;

/// A summary while signed in, with setup sync on and something in the account for this device; null otherwise.
SourcesAccountSetup? setupSyncSourcesSlot({required bool signedIn, required SetupSyncState setup}) {
  if (!signedIn || !setup.enabled || !setup.hasAny) return null;
  return SourcesAccountSetup(
    subtitle: setup.subtitle,
    count: setup.overview?.total ?? 0,
    needsYou: setup.needsYou > 0,
    open: showSetupSheet,
  );
}

final Override setupSyncSourcesSlotOverride = sourcesAccountSetupProvider.overrideWith((ref) {
  final signedIn = ref.watch(accountControllerProvider.select((state) => state.isSignedIn));
  final setup = ref.watch(setupSyncControllerProvider);
  // The overview is read from the mirror after a sync; before the first one this launch, read it now.
  if (signedIn && setup.enabled && setup.overview == null) {
    final controller = ref.read(setupSyncControllerProvider.notifier);
    Future.microtask(() => unawaited(controller.refresh().catchError((Object _) {})));
  }
  return setupSyncSourcesSlot(signedIn: signedIn, setup: setup);
});
