/// The Friends build's platform pieces: HTTP over dio, the session in secure storage, the JSON files in Application
/// Support/FriendsLeague, image bytes from the network, and the two that need a package not in pubspec yet (JPEG
/// encoding and the photo picker), behind interfaces with `.dart.pending` implementations (see the build report).
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path_provider/path_provider.dart';

import '../core/arena_memory.dart';
import '../core/friends_client.dart';
import '../core/friends_models.dart';

/// [FriendsTransport] over dio: every status comes back as a response, never as an exception.
class DioFriendsTransport implements FriendsTransport {
  DioFriendsTransport([Dio? dio]) : _dio = dio ?? Dio();

  final Dio _dio;

  @override
  Future<FriendsResponse> send(FriendsRequest request) async {
    final response = await _dio.requestUri<List<int>>(
      request.url,
      data: request.body == null ? null : Stream.fromIterable([request.body!]),
      options: Options(
        method: request.method,
        headers: {...request.headers, if (request.body != null) Headers.contentLengthHeader: request.body!.length},
        responseType: ResponseType.bytes,
        validateStatus: (_) => true,
        sendTimeout: request.body == null ? null : request.timeout,
        receiveTimeout: request.timeout,
      ),
    );
    return FriendsResponse(response.statusCode ?? 0, Uint8List.fromList(response.data ?? const []));
  }
}

/// The session in the Keychain / Keystore, this device only (iOS keeps it in the Keychain too).
class SecureSessionStorage implements FriendsSessionStorage {
  SecureSessionStorage({FlutterSecureStorage? storage, this.key = 'yorin.friends.session'})
      : _storage = storage ??
            const FlutterSecureStorage(
              iOptions: IOSOptions(accessibility: KeychainAccessibility.first_unlock_this_device, synchronizable: false),
              mOptions: MacOsOptions(accessibility: KeychainAccessibility.first_unlock_this_device, synchronizable: false),
            );

  final FlutterSecureStorage _storage;
  final String key;

  /// A Keychain/Keystore failure throws (the caller retries later) rather than reading as "no session": that would
  /// let the next registration sign up a new player and overwrite this one's session for good. A value that no
  /// longer parses reads as none.
  @override
  Future<FriendsSession?> load() async {
    final text = await _storage.read(key: key);
    if (text == null) return null;
    try {
      return FriendsSession.fromJson(jsonDecode(text));
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> save(FriendsSession session) async {
    try {
      await _storage.write(key: key, value: jsonEncode(session.toJson()));
    } catch (_) {
      // Kept in memory for this run.
    }
  }

  @override
  Future<void> clear() async {
    try {
      await _storage.delete(key: key);
    } catch (_) {}
  }
}

/// JSON files in Application Support/FriendsLeague, written atomically.
class IoSocialFiles implements SocialFiles {
  IoSocialFiles({Future<Directory> Function()? root}) : _root = root ?? getApplicationSupportDirectory;

  final Future<Directory> Function() _root;
  Directory? _directory;

  Future<Directory> _dir() async {
    final known = _directory;
    if (known != null) return known;
    final dir = Directory('${(await _root()).path}${Platform.pathSeparator}FriendsLeague');
    await dir.create(recursive: true);
    return _directory = dir;
  }

  Future<File> _file(String name) async => File('${(await _dir()).path}${Platform.pathSeparator}$name');

  @override
  Future<String?> read(String name) async {
    try {
      final file = await _file(name);
      return await file.exists() ? await file.readAsString() : null;
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> write(String name, String contents) async {
    try {
      final file = await _file(name);
      final temp = File('${file.path}.tmp');
      await temp.writeAsString(contents, flush: true);
      await temp.rename(file.path);
    } catch (_) {}
  }

  @override
  Future<void> delete(String name) async {
    try {
      final file = await _file(name);
      if (await file.exists()) await file.delete();
    } catch (_) {}
  }
}

/// Downloads an image's bytes (a cover the app shows, with its source's headers).
abstract interface class SocialImageLoader {
  Future<Uint8List?> load(String url, {Map<String, String> headers = const {}});
}

class DioImageLoader implements SocialImageLoader {
  DioImageLoader([Dio? dio])
      : _dio = dio ?? Dio(BaseOptions(connectTimeout: const Duration(seconds: 15), receiveTimeout: const Duration(seconds: 30)));

  final Dio _dio;

  @override
  Future<Uint8List?> load(String url, {Map<String, String> headers = const {}}) async {
    if (url.startsWith('file://') || url.startsWith('/')) {
      try {
        return await File(url.startsWith('file://') ? Uri.parse(url).toFilePath() : url).readAsBytes();
      } catch (_) {
        return null;
      }
    }
    try {
      final response = await _dio.get<List<int>>(url, options: Options(responseType: ResponseType.bytes, headers: headers));
      final data = response.data;
      return data == null || data.isEmpty ? null : Uint8List.fromList(data);
    } catch (_) {
      return null;
    }
  }
}

/// Resizes and encodes images as JPEG (covers, avatars, card art). The app overrides
/// `socialImageCodecProvider` with `ImagePackageCodec` (`plugins/image_codec.dart.pending`, package `image`);
/// without it, covers keep their original URLs and pictures can't be uploaded.
abstract interface class SocialImageCodec {
  /// [image] (any format the platform decodes) at most [maxWidth] × [maxHeight] (never upscaled), as JPEG.
  Future<Uint8List?> jpeg(Uint8List image, {required int maxWidth, int? maxHeight, required int quality});

  /// A card's art: [image] cropped by [crop] (fractions of the image: left, top, width, height) onto a
  /// [width] × [height] canvas, zoomed out past aspect-fill onto grey `#808080` when the crop is larger than the
  /// image. Null when it can't decode or encode.
  Future<Uint8List?> cardArt(Uint8List image, {required ({double left, double top, double width, double height}) crop,
      required int width, required int height, required int quality});

  bool get isAvailable;
}

class NoImageCodec implements SocialImageCodec {
  const NoImageCodec();

  @override
  bool get isAvailable => false;

  @override
  Future<Uint8List?> jpeg(Uint8List image, {required int maxWidth, int? maxHeight, required int quality}) async => null;

  @override
  Future<Uint8List?> cardArt(Uint8List image, {required ({double left, double top, double width, double height}) crop,
          required int width, required int height, required int quality}) async =>
      null;
}

/// Picks one picture from the photo library. The app overrides `socialImagePickerProvider` with
/// `PluginImagePicker` (`plugins/image_picker.dart.pending`, package `image_picker`).
abstract interface class SocialImagePicker {
  bool get isAvailable;
  Future<Uint8List?> pick();
}

class NoImagePicker implements SocialImagePicker {
  const NoImagePicker();

  @override
  bool get isAvailable => false;

  @override
  Future<Uint8List?> pick() async => null;
}
