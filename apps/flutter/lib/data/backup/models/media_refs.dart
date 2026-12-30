// Links from an entry to other services, shared by anime and novels.
import 'dart:typed_data';

import '../value.dart';
import '../wire.dart';

/// An id on another service (`BackupAnime.7701`, `BackupNovel.17`): `mal`, `anilist`, `imdb`, ….
class BackupExternalId with BackupValue {
  BackupExternalId({required this.provider, required this.value});

  final String provider;
  final String value;

  factory BackupExternalId.decode(List<int> bytes) {
    var provider = '', value = '';
    final r = ProtoReader(bytes);
    while (r.next()) {
      switch (r.field) {
        case 1:
          provider = r.readString();
        case 2:
          value = r.readString();
        default:
          r.skip();
      }
    }
    return BackupExternalId(provider: provider, value: value);
  }

  Uint8List encode() => encodeMessage((w) {
    w.writeString(1, provider, always: true);
    w.writeString(2, value, always: true);
  });

  @override
  List<Object?> get props => [provider, value];
}

/// The Stremio meta an entry came from (`BackupAnime.7703`): `type` `series`/`movie`, `id`.
class BackupStremioRef with BackupValue {
  BackupStremioRef({required this.type, required this.id});

  final String type;
  final String id;

  factory BackupStremioRef.decode(List<int> bytes) {
    var type = '', id = '';
    final r = ProtoReader(bytes);
    while (r.next()) {
      switch (r.field) {
        case 1:
          type = r.readString();
        case 2:
          id = r.readString();
        default:
          r.skip();
      }
    }
    return BackupStremioRef(type: type, id: id);
  }

  Uint8List encode() => encodeMessage((w) {
    w.writeString(1, type, always: true);
    w.writeString(2, id, always: true);
  });

  @override
  List<Object?> get props => [type, id];
}
