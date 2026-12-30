/// What the reader asks of the device beyond Flutter's own widgets, behind one interface so each platform plugin can
/// be wired without touching the reader: rotation lock, the screen staying awake, the screen's brightness, and
/// sharing a page. The default does what Flutter alone can (rotation) and leaves the rest to the plugins named in
/// the report's wiring.
library;

import 'dart:io' show Platform;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show BuildContext, MediaQuery;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'reader_settings.dart';

abstract interface class ReaderPlatform {
  /// What [savePage] says where this build cannot save to Photos.
  static const saveUnavailable = 'The page could not be saved';

  /// Keeps the display on while the reader is open (iOS `isIdleTimerDisabled`).
  Future<void> setKeepScreenOn(bool on);

  /// Sets the screen brightness 0..1, or hands it back to the system with null.
  Future<void> setScreenBrightness(double? value);

  /// Locks or frees the rotation for [orientation]. The side held now ([current], or failing that [currentIsLandscape])
  /// is what "locked landscape" and "locked to current" keep; [isPad] allows upside down portrait.
  Future<void> applyOrientation(
    ReaderOrientation orientation, {
    required bool currentIsLandscape,
    DeviceOrientation? current,
    bool isPad = false,
  });

  /// Frees rotation again when the reader closes.
  Future<void> restoreOrientation();

  /// Shares a page's encoded bytes with the system share sheet as a file called [name] (with its extension); false
  /// when this build cannot.
  Future<bool> sharePage({required Uint8List bytes, required String name});

  /// Saves an image's bytes to the photo library ("Save to Photos"): null when saved, otherwise why not (iOS
  /// `ImageExport.saveToPhotos`'s error, such as the Photos permission refused).
  Future<String?> savePage(Uint8List bytes);

  /// Saves a page the way Android's reader does: into Pictures/Yorin, in a folder of the manga's name when [folder]
  /// is given, as [name] (without extension) with [extension]. Platforms without that save as [savePage] does.
  Future<String?> savePageNamed(Uint8List bytes, {required String name, required String extension, String? folder});

  /// Shows [bytes] on their own with Live Text (iOS `ReaderLiveTextView`, VisionKit), titled [title]; completes when
  /// the reader is back. False where Live Text cannot run.
  Future<bool> showLiveText(Uint8List bytes, {required String title});
}

class DefaultReaderPlatform implements ReaderPlatform {
  const DefaultReaderPlatform();

  @override
  Future<void> setKeepScreenOn(bool on) async {}

  @override
  Future<void> setScreenBrightness(double? value) async {}

  @override
  Future<void> applyOrientation(
    ReaderOrientation orientation, {
    required bool currentIsLandscape,
    DeviceOrientation? current,
    bool isPad = false,
  }) =>
      SystemChrome.setPreferredOrientations(orientationMask(
        orientation,
        current: current ?? (currentIsLandscape ? DeviceOrientation.landscapeRight : DeviceOrientation.portraitUp),
        isPad: isPad,
      ));

  @override
  Future<void> restoreOrientation() => SystemChrome.setPreferredOrientations(const []);

  @override
  Future<bool> sharePage({required Uint8List bytes, required String name}) async => false;

  @override
  Future<String?> savePage(Uint8List bytes) async => ReaderPlatform.saveUnavailable;

  @override
  Future<String?> savePageNamed(Uint8List bytes, {required String name, required String extension, String? folder}) =>
      savePage(bytes);

  @override
  Future<bool> showLiveText(Uint8List bytes, {required String title}) async => false;
}

/// The interface orientations the reader allows (iOS `ReaderOrientation.mask(current:isPad:)`); empty leaves
/// rotation free. Portrait and landscape follow the device between both sides; the locked kinds keep one side, the one
/// held now when it is of the right kind. Flutter's `DeviceOrientation.landscapeLeft` is UIKit's
/// `UIInterfaceOrientationMask.landscapeLeft` (the engine maps them by name).
List<DeviceOrientation> orientationMask(ReaderOrientation orientation, {required DeviceOrientation current, required bool isPad}) =>
    switch (orientation) {
      ReaderOrientation.defaultOrientation || ReaderOrientation.free => const [],
      ReaderOrientation.portrait =>
        isPad ? const [DeviceOrientation.portraitUp, DeviceOrientation.portraitDown] : const [DeviceOrientation.portraitUp],
      ReaderOrientation.landscape => const [DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight],
      ReaderOrientation.lockedPortrait =>
        current == DeviceOrientation.portraitDown && isPad ? const [DeviceOrientation.portraitDown] : const [DeviceOrientation.portraitUp],
      ReaderOrientation.lockedLandscape =>
        current == DeviceOrientation.landscapeLeft ? const [DeviceOrientation.landscapeLeft] : const [DeviceOrientation.landscapeRight],
      ReaderOrientation.lockedCurrent => switch (current) {
          DeviceOrientation.landscapeLeft => const [DeviceOrientation.landscapeLeft],
          DeviceOrientation.landscapeRight => const [DeviceOrientation.landscapeRight],
          DeviceOrientation.portraitDown when isPad => const [DeviceOrientation.portraitDown],
          _ => const [DeviceOrientation.portraitUp],
        },
    };

/// Whether this device honours a rotation lock (iOS `OrientationLock.isSupported`): phones, not iPads (which run in
/// split view) and not desktops.
bool orientationLockSupported(BuildContext context) {
  if (Platform.isAndroid) return true;
  if (!Platform.isIOS) return false;
  return MediaQuery.sizeOf(context).shortestSide < 600;
}

final readerPlatformProvider = Provider<ReaderPlatform>((ref) => const DefaultReaderPlatform());
