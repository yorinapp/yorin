/// Pin to top for the manga, media and novel libraries (`contracts/fixtures/library/README.md`; iOS
/// `LibraryPinning.swift`): the sync clock for a pin and the menu and selection-bar wording.
library;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/l10n.dart';
import '../account/account_controller.dart';

/// Now on the sync clock: device time plus the server offset when signed in (0 when not).
int pinClockNow(Ref ref) => DateTime.now().millisecondsSinceEpoch + ref.read(accountControllerProvider).clockOffset;

/// [pinClockNow] for a widget.
int pinClockNowOf(WidgetRef ref) =>
    DateTime.now().millisecondsSinceEpoch + ref.read(accountControllerProvider).clockOffset;

/// The menu and selection-bar wording: "Unpin" only when every title is pinned.
abstract final class PinAction {
  static String title(L10n l10n, {required bool allPinned}) => allPinned ? l10n.libraryUnpin : l10n.libraryPinToTop;

  static IconData icon({required bool allPinned}) => allPinned ? CupertinoIcons.pin_slash : CupertinoIcons.pin;

  /// The SF Symbol of the native context menu.
  static String symbol({required bool allPinned}) => allPinned ? 'pin.slash' : 'pin';

  static bool allPinned(Iterable<int> pins) => pins.isNotEmpty && pins.every((p) => p > 0);
}
