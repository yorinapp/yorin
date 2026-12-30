// Source names and Mihon's APK extension repos.
import 'dart:typed_data';

import '../value.dart';
import '../wire.dart';

/// A source name: manga (101, or 100 in the old layout), anime (503) and novel (7703) sources.
class BackupSource with BackupValue {
  BackupSource({required this.name, required this.sourceId});

  final String name;
  final int sourceId;

  /// The old list (top-level 100) has the name in field 0 and the id in field 1.
  factory BackupSource.decode(List<int> bytes, {bool broken = false}) {
    final nameField = broken ? 0 : 1;
    var name = '';
    var id = 0;
    final r = ProtoReader(bytes);
    while (r.next()) {
      final f = r.field;
      if (f == nameField) {
        name = r.readString();
      } else if (f == nameField + 1) {
        id = r.readInt();
      } else {
        r.skip();
      }
    }
    return BackupSource(name: name, sourceId: id);
  }

  /// Manga sources leave a zero id out, as iOS always has; anime and novel sources always
  /// write it ([alwaysId]).
  Uint8List encode({bool alwaysId = false}) => encodeMessage((w) {
    w.writeString(1, name);
    w.writeInt(2, sourceId, always: alwaysId);
  });

  @override
  List<Object?> get props => [name, sourceId];
}

/// Mihon's `BackupExtensionStore` (top-level 106): an APK extension repo. Android writes it;
/// iOS and desktop skip it. Fields go in kotlinx's declaration order (1, 2, 3, 5, 4, 6, 7, 8);
/// the non-null ones are always written, the nullable ones only when set.
class BackupExtensionRepo with BackupValue {
  BackupExtensionRepo({
    required this.indexUrl,
    required this.name,
    this.badgeLabel,
    required this.signingKey,
    required this.contactWebsite,
    this.contactDiscord,
    this.isLegacy,
    this.extensionListUrl,
  });

  final String indexUrl;
  final String name;
  final String? badgeLabel;
  final String signingKey;
  final String contactWebsite;
  final String? contactDiscord;
  final bool? isLegacy;
  final String? extensionListUrl;

  factory BackupExtensionRepo.decode(List<int> bytes) {
    var indexUrl = '', name = '', signingKey = '', website = '';
    String? badge, discord, listUrl;
    bool? legacy;
    final r = ProtoReader(bytes);
    while (r.next()) {
      switch (r.field) {
        case 1:
          indexUrl = r.readString();
        case 2:
          name = r.readString();
        case 3:
          badge = r.readString();
        case 4:
          website = r.readString();
        case 5:
          signingKey = r.readString();
        case 6:
          discord = r.readString();
        case 7:
          legacy = r.readBool();
        case 8:
          listUrl = r.readString();
        default:
          r.skip();
      }
    }
    return BackupExtensionRepo(
      indexUrl: indexUrl,
      name: name,
      badgeLabel: badge,
      signingKey: signingKey,
      contactWebsite: website,
      contactDiscord: discord,
      isLegacy: legacy,
      extensionListUrl: listUrl,
    );
  }

  Uint8List encode() => encodeMessage((w) {
    w.writeString(1, indexUrl, always: true);
    w.writeString(2, name, always: true);
    w.writeString(3, badgeLabel, always: true);
    w.writeString(5, signingKey, always: true);
    w.writeString(4, contactWebsite, always: true);
    w.writeString(6, contactDiscord, always: true);
    if (isLegacy != null) w.writeBool(7, isLegacy!, always: true);
    w.writeString(8, extensionListUrl, always: true);
  });

  @override
  List<Object?> get props => [
    indexUrl,
    name,
    badgeLabel,
    signingKey,
    contactWebsite,
    contactDiscord,
    isLegacy,
    extensionListUrl,
  ];
}
