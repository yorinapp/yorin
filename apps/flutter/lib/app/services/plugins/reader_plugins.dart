/// The reader's device side (`ReaderPlatform`) on the plugins: the screen kept awake (`wakelock_plus`), the reader's
/// own brightness for the app's window (`screen_brightness`), sharing a page (`share_plus`) and saving it to Photos
/// (the Runner's `app.yorin/photos` channel on iOS).
library;

import 'dart:io';

import 'package:flutter/services.dart';
import 'package:screen_brightness/screen_brightness.dart';
import 'package:share_plus/share_plus.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../../../features/reader/reader_platform.dart';
import '../../../features/reader/reader_settings.dart';

class PluginReaderPlatform implements ReaderPlatform {
  const PluginReaderPlatform();

  static const _rotation = DefaultReaderPlatform();
  static const _photos = MethodChannel('app.yorin/photos');
  static const _liveText = MethodChannel('app.yorin/live_text');
  static const _orientation = MethodChannel('app.yorin/orientation');

  @override
  Future<void> setKeepScreenOn(bool on) async {
    try {
      await WakelockPlus.toggle(enable: on);
    } catch (_) {}
  }

  @override
  Future<void> setScreenBrightness(double? value) async {
    try {
      if (value == null) {
        await ScreenBrightness.instance.resetApplicationScreenBrightness();
      } else {
        await ScreenBrightness.instance.setApplicationScreenBrightness(value.clamp(0.0, 1.0));
      }
    } catch (_) {}
  }

  @override
  Future<void> applyOrientation(
    ReaderOrientation orientation, {
    required bool currentIsLandscape,
    DeviceOrientation? current,
    bool isPad = false,
  }) async =>
      _rotation.applyOrientation(
        orientation,
        currentIsLandscape: currentIsLandscape,
        current: current ?? await _interfaceOrientation(),
        isPad: isPad,
      );

  /// The side the screen is held on now (the window scene's `interfaceOrientation`, from the Runner's
  /// `app.yorin/orientation` channel), which Flutter does not report; null where the Runner cannot tell.
  static Future<DeviceOrientation?> _interfaceOrientation() async {
    if (!Platform.isIOS) return null;
    try {
      return switch (await _orientation.invokeMethod<String>('current')) {
        'portraitUp' => DeviceOrientation.portraitUp,
        'portraitDown' => DeviceOrientation.portraitDown,
        'landscapeLeft' => DeviceOrientation.landscapeLeft,
        'landscapeRight' => DeviceOrientation.landscapeRight,
        _ => null,
      };
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> restoreOrientation() => _rotation.restoreOrientation();

  @override
  Future<bool> sharePage({required Uint8List bytes, required String name}) async {
    try {
      // [name] carries the extension of the encoding (`ImageExport.encoded`): .png, or .jpg for huge pages.
      final file = name.replaceAll('/', '-');
      final result = await SharePlus.instance.share(
        ShareParams(files: [XFile.fromData(bytes, name: file)], fileNameOverrides: [file]),
      );
      return result.status != ShareResultStatus.unavailable;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> showLiveText(Uint8List bytes, {required String title}) async {
    if (!Platform.isIOS) return false;
    try {
      await _liveText.invokeMethod<void>('show', {'bytes': bytes, 'title': title});
      return true;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<String?> savePageNamed(Uint8List bytes, {required String name, required String extension, String? folder}) async {
    if (!Platform.isAndroid) return savePage(bytes);
    try {
      final saved = await _photos.invokeMethod<bool>('save', {'bytes': bytes, 'name': name, 'extension': extension, 'folder': folder}) ?? false;
      return saved ? null : ReaderPlatform.saveUnavailable;
    } on PlatformException catch (error) {
      return error.message ?? ReaderPlatform.saveUnavailable;
    } catch (_) {
      return ReaderPlatform.saveUnavailable;
    }
  }

  @override
  Future<String?> savePage(Uint8List bytes) async {
    if (!Platform.isIOS) return ReaderPlatform.saveUnavailable;
    try {
      final saved = await _photos.invokeMethod<bool>('save', bytes) ?? false;
      return saved ? null : ReaderPlatform.saveUnavailable;
    } on PlatformException catch (error) {
      // The Runner sends iOS's own message (`ExportError.photosDenied`, the library's error).
      return error.message ?? ReaderPlatform.saveUnavailable;
    } catch (_) {
      return ReaderPlatform.saveUnavailable;
    }
  }
}
