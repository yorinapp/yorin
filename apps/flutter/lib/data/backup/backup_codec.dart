import 'dart:io' show gzip;
import 'dart:typed_data';

import 'backup.dart';

/// Reads and writes `.tachibk` files: gzip around the protobuf of [Backup].
///
/// [appId] says which app writes the backup (`ShioriExtras.appId`). It is injected, never
/// derived here: use [backupAppIdFor] with the platform at the composition root.
class BackupCodec {
  const BackupCodec({required this.appId});

  final String appId;

  /// Extras stamped with this app's [appId].
  ShioriExtras extras({
    List<BackupStremioAddon> stremioAddons = const [],
    List<BackupMediaSourceRepo> mediaSourceRepos = const [],
    List<BackupSetting> settings = const [],
    List<BackupNovelSourceRepo> novelRepos = const [],
    List<BackupMangaSourceRepo> mangaRepos = const [],
  }) => ShioriExtras(
    appId: appId,
    stremioAddons: stremioAddons,
    mediaSourceRepos: mediaSourceRepos,
    settings: settings,
    novelRepos: novelRepos,
    mangaRepos: mangaRepos,
  );

  /// A backup file's bytes: gzip (as every app writes them) or bare protobuf.
  /// Throws [BackupFormatException] when it can't be read.
  Backup decode(List<int> file) => Backup.decode(decompress(file));

  /// The gzipped backup. Gzip bytes vary between zlib builds; the protobuf inside doesn't.
  Uint8List encode(Backup backup) =>
      Uint8List.fromList(gzip.encode(backup.encode()));

  /// The protobuf inside [file]; bare protobuf is returned as it is.
  static List<int> decompress(List<int> file) {
    if (!isGzip(file)) return file;
    final List<int> raw;
    try {
      raw = gzip.decode(file);
    } on FormatException {
      throw const BackupFormatException('could not decompress');
    }
    // A cut-off file inflates to what was there without an error: check the trailer's length
    // (ISIZE, the uncompressed size mod 2^32) so a partial backup is never restored.
    final n = file.length;
    final size = n < 18
        ? -1
        : file[n - 4] |
              file[n - 3] << 8 |
              file[n - 2] << 16 |
              file[n - 1] << 24;
    if (size != raw.length & 0xFFFFFFFF) {
      throw const BackupFormatException('truncated gzip');
    }
    return raw;
  }

  static bool isGzip(List<int> data) =>
      data.length > 2 && data[0] == 0x1F && data[1] == 0x8B;
}

/// `ShioriExtras.appId` for the platform the app runs on (`Platform.operatingSystem`): readers
/// branch on it, so the Flutter app keeps the native apps' values.
String backupAppIdFor(String operatingSystem) => switch (operatingSystem) {
  'ios' => ShioriExtras.iosAppId,
  'android' => ShioriExtras.androidAppId,
  _ => throw ArgumentError.value(
    operatingSystem,
    'operatingSystem',
    'no backup app id',
  ),
};
