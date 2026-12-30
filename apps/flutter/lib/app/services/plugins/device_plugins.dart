/// The plugin-backed implementations of the small device ports the Phase 3 features declare (network, battery,
/// keep-awake, brightness and volume, files, sharing, QR codes, app identity). Each feature keeps a plugin-free
/// default; `feature_overrides.dart` installs these.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:battery_plus/battery_plus.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:screen_brightness/screen_brightness.dart';
import 'package:share_plus/share_plus.dart';
import 'package:volume_controller/volume_controller.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../../../data/downloads/download_network.dart';
import '../../../features/backup/backup_files.dart' as backup;
import '../../../features/habits/recap_share.dart';
import '../../../features/novels/books/books_platform.dart';
import '../../../features/novels/reader/novel_reader_host.dart' show NovelFontNames;
import '../../../features/recents/library_update/update_scheduling.dart';
import '../../../features/servers/yorin_server_hub.dart';
import '../../../player/player_platform.dart' as player;
import '../../../domain/media/subtitle_files.dart';
import '../../../design/widgets/yorin_nav_bar.dart';
import '../../../design/widgets/yorin_page_route.dart';
import '../../../l10n/l10n.dart';

// MARK: Network and battery

bool _expensive(List<ConnectivityResult> results) =>
    results.contains(ConnectivityResult.mobile) && !results.contains(ConnectivityResult.wifi) &&
    !results.contains(ConnectivityResult.ethernet);

bool _online(List<ConnectivityResult> results) => results.any((r) => r != ConnectivityResult.none);

NetworkState _state(List<ConnectivityResult> results) =>
    NetworkState(online: _online(results), expensive: _expensive(results));

/// The network for the download queues, the library updater's Wi-Fi rule and the player's quality choice
/// (`connectivity_plus`; cellular without Wi-Fi counts as expensive), and the charger (`battery_plus`).
class PluginNetwork implements DownloadNetwork, NetworkGate, player.NetworkPath {
  PluginNetwork() {
    _subscription = _connectivity.onConnectivityChanged.listen((results) {
      final next = _state(results);
      if (next == _current) return;
      _current = next;
      _changes.add(next);
    });
    _connectivity.checkConnectivity().then((results) => _current = _state(results)).ignore();
  }

  final _connectivity = Connectivity();
  final _battery = Battery();
  final _changes = StreamController<NetworkState>.broadcast();
  StreamSubscription<List<ConnectivityResult>>? _subscription;
  NetworkState _current = NetworkState.unrestricted;

  @override
  NetworkState get current => _current;

  @override
  Stream<NetworkState> get changes => _changes.stream;

  Future<NetworkState> _check() async {
    try {
      _current = _state(await _connectivity.checkConnectivity());
    } catch (_) {}
    return _current;
  }

  @override
  Future<bool> isCharging() async {
    try {
      final state = await _battery.batteryState;
      return state == BatteryState.charging || state == BatteryState.full || state == BatteryState.connectedNotCharging;
    } catch (_) {
      return true;
    }
  }

  @override
  Future<bool> allowsAutomatic({required bool onlyOnWifi}) async {
    final state = await _check();
    return state.online && !(onlyOnWifi && state.expensive);
  }

  @override
  Future<bool> allowsAutomaticUpdate({required bool onlyOnWifi}) => allowsAutomatic(onlyOnWifi: onlyOnWifi);

  @override
  Future<bool> isExpensive() async => (await _check()).expensive;

  void dispose() {
    _subscription?.cancel();
    _changes.close();
  }
}

/// The battery level 0...1 for the novel reader's status bar.
Future<double?> batteryLevel() async {
  try {
    return (await Battery().batteryLevel) / 100;
  } catch (_) {
    return null;
  }
}

// MARK: Player

class WakelockKeepAwake implements player.KeepAwake {
  const WakelockKeepAwake();

  @override
  Future<void> set(bool on) async {
    try {
      await WakelockPlus.toggle(enable: on);
    } catch (_) {}
  }
}

/// The screen brightness of the app's window (`screen_brightness`) and the system volume (`volume_controller`, the
/// system HUD hidden while the player draws its own).
class PluginLevelControls implements player.LevelControls {
  PluginLevelControls() {
    VolumeController.instance.showSystemUI = false;
  }

  final _fallback = player.MemoryLevelControls();

  @override
  Future<double> brightness() async {
    try {
      return await ScreenBrightness.instance.application;
    } catch (_) {
      return _fallback.brightness();
    }
  }

  @override
  Future<void> setBrightness(double value) async {
    try {
      await ScreenBrightness.instance.setApplicationScreenBrightness(value.clamp(0.0, 1.0));
    } catch (_) {
      await _fallback.setBrightness(value);
    }
  }

  @override
  Future<void> resetBrightness() async {
    try {
      await ScreenBrightness.instance.resetApplicationScreenBrightness();
    } catch (_) {}
  }

  @override
  Future<double> volume() async {
    try {
      return await VolumeController.instance.getVolume();
    } catch (_) {
      return _fallback.volume();
    }
  }

  @override
  Future<void> setVolume(double value) async {
    try {
      await VolumeController.instance.setVolume(value.clamp(0.0, 1.0));
    } catch (_) {
      await _fallback.setVolume(value);
    }
  }
}

class FilePickerSubtitles implements player.FilePickerPort {
  const FilePickerSubtitles();

  @override
  Future<player.PickedFile?> pickSubtitleFile() async {
    final file = await FilePicker.pickFile(type: FileType.custom, allowedExtensions: SubtitleFiles.extensions);
    if (file == null) return null;
    return player.PickedFile(name: file.name, bytes: await file.readAsBytes());
  }
}

// MARK: Files

/// Backups: the Files picker, the save dialog (on iOS the Files export picker, iOS `.fileExporter`) and the folder
/// picker (on iOS through `app.yorin/folder_access`, which keeps a security-scoped bookmark).
class FilePickerBackupFiles implements backup.BackupFilesPort {
  const FilePickerBackupFiles();

  static const _folders = MethodChannel('app.yorin/folder_access');

  @override
  Future<backup.PickedFile?> pickBackupFile() async {
    final file = await FilePicker.pickFile();
    if (file == null) return null;
    return backup.PickedFile(name: file.name, bytes: await file.readAsBytes());
  }

  /// iOS: `UIDocumentPickerViewController(forExporting:)` (file_picker's iOS `saveFile`), the Files "Save" picker
  /// native's `.fileExporter` shows. Null back means cancelled.
  @override
  Future<bool> saveFile(String fileName, Uint8List bytes) async =>
      await FilePicker.saveFile(fileName: fileName, bytes: bytes) != null;

  /// Automatic backups write with `dart:io`, so only a folder with a file path will do (Android's document-tree
  /// folders without one are refused with a reason). On iOS the folder's bookmark is saved as it is picked.
  @override
  Future<String?> pickFolder() async {
    if (Platform.isIOS) return _folders.invokeMethod<String>('pick');
    final uri = await FilePicker.pickDirectory();
    if (uri == null) return null;
    if (uri.scheme == 'file' || uri.scheme.isEmpty) return uri.toFilePath();
    throw const FolderNotWritable();
  }

  @override
  Future<T> withFolder<T>(String path, Future<T> Function(String path) body) async {
    if (!Platform.isIOS) return body(path);
    Map<Object?, Object?>? opened;
    try {
      opened = await _folders.invokeMapMethod<Object?, Object?>('open', {'path': path});
    } on MissingPluginException {
      opened = null;
    }
    final token = opened?['token'];
    try {
      return await body(opened?['path'] as String? ?? path);
    } finally {
      if (token != null) await _folders.invokeMethod<void>('close', {'token': token});
    }
  }
}

class FolderNotWritable implements Exception {
  const FolderNotWritable();
  @override
  String toString() => currentL10n().coreFolderNotWritable;
}

class FilePickerBooks implements BookFilePicker {
  const FilePickerBooks();

  @override
  Future<List<PickedBookFile>> pick() async {
    final files = await FilePicker.pickFiles(type: FileType.custom, allowedExtensions: const ['epub', 'pdf']);
    return [
      for (final file in files)
        if (file.path case final path?) PickedBookFile(path),
    ];
  }
}

/// A font file for the novel reader (TTF, OTF, WOFF or WOFF2, iOS `NovelCustomFont.extensions`): its name without
/// the extension, the extension, the bytes and a data URL; null when cancelled.
Future<({String name, String extension, Uint8List bytes, String dataUrl})?> pickFontFile() async {
  final file = await FilePicker.pickFile(type: FileType.custom, allowedExtensions: NovelFontNames.extensions);
  if (file == null) return null;
  final extension = (file.extension ?? (file.name.contains('.') ? file.name.split('.').last : '')).toLowerCase();
  if (!NovelFontNames.extensions.contains(extension)) {
    throw FormatException(currentL10n().coreFontFileType);
  }
  final bytes = await file.readAsBytes();
  final name = file.name.replaceAll(RegExp(r'\.(ttf|otf|woff2?)$', caseSensitive: false), '');
  return (
    name: name,
    extension: extension,
    bytes: bytes,
    dataUrl: 'data:${NovelFontNames.mime(extension)};base64,${base64Encode(bytes)}',
  );
}

// MARK: Sharing

class SharePlusImageSharer implements ImageSharer {
  const SharePlusImageSharer();

  @override
  Future<void> share(Uint8List png, {required String name, String? text}) async {
    await SharePlus.instance.share(
      ShareParams(
        text: text,
        files: [XFile.fromData(png, mimeType: 'image/png', name: '$name.png')],
        fileNameOverrides: ['$name.png'],
      ),
    );
  }
}

Future<bool> shareFile(BuildContext context, File file) async {
  final box = context.findRenderObject();
  final origin = box is RenderBox && box.hasSize ? box.localToGlobal(Offset.zero) & box.size : null;
  final result = await SharePlus.instance.share(ShareParams(files: [XFile(file.path)], sharePositionOrigin: origin));
  // False only when no share sheet could open: closing it without sharing is the user's choice, as on iOS
  // (`UIActivityViewController`), not a reason to say where the file went instead.
  return result.status != ShareResultStatus.unavailable;
}

// MARK: QR codes

/// iOS `QRCodeImage` (`.padding(10)` on a white rounded rectangle): [size] is the whole white box, the code fills
/// it less 10 pt. `CIQRCodeGenerator` with correction level "M", which leaves one module of white around the code.
Widget qrCode(BuildContext context, String data, double size) {
  final inner = size - 20;
  final code = QrCode.fromData(data: data, errorCorrectLevel: QrErrorCorrectLevel.M);
  return Container(
    width: size,
    height: size,
    decoration: BoxDecoration(color: const Color(0xFFFFFFFF), borderRadius: BorderRadius.circular(12)),
    padding: const EdgeInsets.all(10),
    child: QrImageView.withQr(
      qr: code,
      size: inner,
      padding: EdgeInsets.all(inner / (code.moduleCount + 2)),
      backgroundColor: const Color(0xFFFFFFFF),
    ),
  );
}

/// A live camera view reporting each QR code's text once.
Widget qrScannerView(BuildContext context, void Function(String text) onCode) {
  String? last;
  return MobileScanner(
    onDetect: (capture) {
      for (final code in capture.barcodes) {
        final text = code.rawValue;
        if (text != null && text != last) {
          last = text;
          onCode(text);
          return;
        }
      }
    },
  );
}

/// [QrScanner] as a full-screen camera page on [navigatorKey]'s navigator.
class CameraQrScanner implements QrScanner {
  const CameraQrScanner(this.navigatorKey);
  final GlobalKey<NavigatorState> navigatorKey;

  @override
  Future<String?> scan() async {
    final navigator = navigatorKey.currentState;
    if (navigator == null) return null;
    return navigator.push<String>(
      YorinPageRoute(
        fullscreenDialog: true,
        builder: (context) {
          var done = false;
          return CupertinoPageScaffold(
            navigationBar: YorinNavigationBar(middle: Text(context.l10n.coreScanQrCode)),
            child: qrScannerView(context, (text) {
              if (done) return;
              done = true;
              Navigator.of(context).pop(text);
            }),
          );
        },
      ),
    );
  }
}

// MARK: Device

/// The device's own name (the iPhone's name, the Android model), for the account's device list.
Future<String?> systemDeviceName() async {
  try {
    final info = DeviceInfoPlugin();
    if (Platform.isIOS) return (await info.iosInfo).name;
    if (Platform.isAndroid) {
      final android = await info.androidInfo;
      return android.name.isNotEmpty ? android.name : '${android.manufacturer} ${android.model}';
    }
    if (Platform.isMacOS) return (await info.macOsInfo).computerName;
    if (Platform.isWindows) return (await info.windowsInfo).computerName;
    if (Platform.isLinux) return (await info.linuxInfo).prettyName;
  } catch (_) {}
  return null;
}

/// Whether the device is charging or full (iOS `UIDevice.batteryState` `.charging` or `.full`).
Future<bool> batteryCharging() async {
  try {
    final state = await Battery().batteryState;
    return state == BatteryState.charging || state == BatteryState.full;
  } catch (_) {
    return false;
  }
}
