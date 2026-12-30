// Yorin's own top-level messages: the Binge queue (7704) and CloudStream repositories (7705).
import 'dart:typed_data';

import '../value.dart';
import '../wire.dart';

/// One series of the Binge queue (top-level 7704), in queue order. Manga only.
class BackupQueueEntry with BackupValue {
  BackupQueueEntry({
    required this.source,
    required this.url,
    this.dailyCount = 0,
  });

  final int source;
  final String url;

  /// Chapters a day, 1…20, or 0 when not set (then not written).
  final int dailyCount;

  factory BackupQueueEntry.decode(List<int> bytes) {
    var source = 0, dailyCount = 0;
    var url = '';
    final r = ProtoReader(bytes);
    while (r.next()) {
      switch (r.field) {
        case 1:
          source = r.readInt();
        case 2:
          url = r.readString();
        case 3:
          dailyCount = r.readInt();
        default:
          r.skip();
      }
    }
    return BackupQueueEntry(source: source, url: url, dailyCount: dailyCount);
  }

  Uint8List encode() => encodeMessage((w) {
    w.writeInt(1, source, always: true);
    w.writeString(2, url, always: true);
    w.writeInt(3, dailyCount);
  });

  @override
  List<Object?> get props => [source, url, dailyCount];
}

/// A CloudStream repository (top-level 7705, Android only) with the extensions installed from
/// it. [url] and [name] are always written.
class BackupCloudStreamRepo with BackupValue {
  BackupCloudStreamRepo({
    required this.url,
    this.name = '',
    this.extensions = const [],
  });

  final String url;
  final String name;
  final List<BackupCloudStreamExtension> extensions;

  factory BackupCloudStreamRepo.decode(List<int> bytes) {
    var url = '', name = '';
    final extensions = <BackupCloudStreamExtension>[];
    final r = ProtoReader(bytes);
    while (r.next()) {
      switch (r.field) {
        case 1:
          url = r.readString();
        case 2:
          name = r.readString();
        case 3:
          extensions.add(BackupCloudStreamExtension.decode(r.readBytes()));
        default:
          r.skip();
      }
    }
    return BackupCloudStreamRepo(url: url, name: name, extensions: extensions);
  }

  Uint8List encode() => encodeMessage((w) {
    w.writeString(1, url, always: true);
    w.writeString(2, name, always: true);
    for (final e in extensions) {
      w.writeBytes(3, e.encode());
    }
  });

  @override
  List<Object?> get props => [url, name, extensions];
}

/// An installed CloudStream extension: its `internalName` (always written) and name.
class BackupCloudStreamExtension with BackupValue {
  BackupCloudStreamExtension({required this.internalName, this.name = ''});

  final String internalName;
  final String name;

  factory BackupCloudStreamExtension.decode(List<int> bytes) {
    var internalName = '', name = '';
    final r = ProtoReader(bytes);
    while (r.next()) {
      switch (r.field) {
        case 1:
          internalName = r.readString();
        case 2:
          name = r.readString();
        default:
          r.skip();
      }
    }
    return BackupCloudStreamExtension(internalName: internalName, name: name);
  }

  Uint8List encode() => encodeMessage((w) {
    w.writeString(1, internalName, always: true);
    w.writeString(2, name);
  });

  @override
  List<Object?> get props => [internalName, name];
}
