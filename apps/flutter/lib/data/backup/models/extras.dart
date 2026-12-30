// Top-level 7700, `ShioriExtras`: what Yorin backs up that no Tachiyomi fork has a field for
// (docs/media-backup-format.md "ShioriExtras"; `BackupShioriExtras.swift`).
import 'dart:typed_data';

import '../value.dart';
import '../wire.dart';

/// `ShioriExtras` (top-level 7700).
class ShioriExtras with BackupValue {
  ShioriExtras({
    this.formatVersion = currentFormatVersion,
    required this.appId,
    this.stremioAddons = const [],
    this.mediaSourceRepos = const [],
    this.settings = const [],
    this.novelRepos = const [],
    this.mangaRepos = const [],
  });

  static const currentFormatVersion = 1;

  /// Readers branch on [appId]; a new value is a contract change.
  static const iosAppId = 'shiori-ios';
  static const androidAppId = 'shiori-android';
  static const desktopAppId = 'shiori-desktop';

  final int formatVersion;

  /// Which app wrote the backup: [iosAppId], [androidAppId] or [desktopAppId].
  final String appId;
  final List<BackupStremioAddon> stremioAddons;
  final List<BackupMediaSourceRepo> mediaSourceRepos;

  /// App preferences by key (`watching.*`, `novels.*`, `desktop.*`); readers skip unknown keys.
  final List<BackupSetting> settings;

  /// LNReader plugin repos (field 6), never mixed into [mediaSourceRepos].
  final List<BackupNovelSourceRepo> novelRepos;

  /// Manga source repos that aren't APK repos (field 7).
  final List<BackupMangaSourceRepo> mangaRepos;

  /// Nothing to write: the backup leaves 7700 out.
  bool get isEmpty =>
      stremioAddons.isEmpty &&
      mediaSourceRepos.isEmpty &&
      settings.isEmpty &&
      novelRepos.isEmpty &&
      mangaRepos.isEmpty;

  factory ShioriExtras.decode(List<int> bytes) {
    var formatVersion = 0;
    var appId = '';
    final addons = <BackupStremioAddon>[];
    final mediaRepos = <BackupMediaSourceRepo>[];
    final settings = <BackupSetting>[];
    final novelRepos = <BackupNovelSourceRepo>[];
    final mangaRepos = <BackupMangaSourceRepo>[];
    final r = ProtoReader(bytes);
    while (r.next()) {
      switch (r.field) {
        case 1:
          formatVersion = r.readInt();
        case 2:
          appId = r.readString();
        case 3:
          addons.add(BackupStremioAddon.decode(r.readBytes()));
        case 4:
          mediaRepos.add(BackupMediaSourceRepo.decode(r.readBytes()));
        case 5:
          settings.add(BackupSetting.decode(r.readBytes()));
        case 6:
          novelRepos.add(BackupNovelSourceRepo.decode(r.readBytes()));
        case 7:
          mangaRepos.add(BackupMangaSourceRepo.decode(r.readBytes()));
        default:
          r.skip();
      }
    }
    return ShioriExtras(
      formatVersion: formatVersion,
      appId: appId,
      stremioAddons: addons,
      mediaSourceRepos: mediaRepos,
      settings: settings,
      novelRepos: novelRepos,
      mangaRepos: mangaRepos,
    );
  }

  Uint8List encode() => encodeMessage((w) {
    w.writeInt(1, formatVersion, always: true);
    w.writeString(2, appId);
    for (final a in stremioAddons) {
      w.writeBytes(3, a.encode());
    }
    for (final m in mediaSourceRepos) {
      w.writeBytes(4, m.encode());
    }
    for (final s in settings) {
      w.writeBytes(5, s.encode());
    }
    for (final n in novelRepos) {
      w.writeBytes(6, n.encode());
    }
    for (final m in mangaRepos) {
      w.writeBytes(7, m.encode());
    }
  });

  @override
  List<Object?> get props => [
    formatVersion,
    appId,
    stremioAddons,
    mediaSourceRepos,
    settings,
    novelRepos,
    mangaRepos,
  ];
}

/// A Stremio add-on. [enabled] is always written, so a reader defaulting it either way agrees;
/// an absent field reads as false.
class BackupStremioAddon with BackupValue {
  BackupStremioAddon({
    required this.transportUrl,
    this.manifestJson = '',
    this.position = 0,
    this.enabled = true,
    this.addedAt = 0,
  });

  final String transportUrl;
  final String manifestJson;
  final int position;
  final bool enabled;
  final int addedAt;

  factory BackupStremioAddon.decode(List<int> bytes) {
    var transportUrl = '', manifest = '';
    var position = 0, addedAt = 0;
    var enabled = false;
    final r = ProtoReader(bytes);
    while (r.next()) {
      switch (r.field) {
        case 1:
          transportUrl = r.readString();
        case 2:
          manifest = r.readString();
        case 3:
          position = r.readInt();
        case 4:
          enabled = r.readBool();
        case 5:
          addedAt = r.readInt();
        default:
          r.skip();
      }
    }
    return BackupStremioAddon(
      transportUrl: transportUrl,
      manifestJson: manifest,
      position: position,
      enabled: enabled,
      addedAt: addedAt,
    );
  }

  Uint8List encode() => encodeMessage((w) {
    w.writeString(1, transportUrl, always: true);
    w.writeString(2, manifestJson);
    w.writeInt(3, position);
    w.writeBool(4, enabled, always: true);
    w.writeInt(5, addedAt);
  });

  @override
  List<Object?> get props => [
    transportUrl,
    manifestJson,
    position,
    enabled,
    addedAt,
  ];
}

/// A media source repo. [kind] is `shiori` (a signed `kind:"media"` index), `zangetsu`, or
/// `aniyomi` (Android's APK repos).
class BackupMediaSourceRepo with BackupValue {
  BackupMediaSourceRepo({
    required this.url,
    this.name = '',
    this.kind = 'shiori',
    this.signingKey,
  });

  final String url;
  final String name;
  final String kind;
  final String? signingKey;

  factory BackupMediaSourceRepo.decode(List<int> bytes) {
    var url = '', name = '', kind = '';
    String? signingKey;
    final r = ProtoReader(bytes);
    while (r.next()) {
      switch (r.field) {
        case 1:
          url = r.readString();
        case 2:
          name = r.readString();
        case 3:
          kind = r.readString();
        case 4:
          signingKey = r.readString();
        default:
          r.skip();
      }
    }
    return BackupMediaSourceRepo(
      url: url,
      name: name,
      kind: kind,
      signingKey: signingKey,
    );
  }

  Uint8List encode() => encodeMessage((w) {
    w.writeString(1, url, always: true);
    w.writeString(2, name);
    w.writeString(3, kind);
    w.writeString(4, signingKey);
  });

  @override
  List<Object?> get props => [url, name, kind, signingKey];
}

/// A setting's value: the field number it is written in says its type.
sealed class SettingValue with BackupValue {
  const SettingValue();
}

/// Field 2.
final class BoolSetting extends SettingValue {
  const BoolSetting(this.value);
  final bool value;
  @override
  List<Object?> get props => [value];
}

/// Field 3, a zigzag varint (`sint64`).
final class IntSetting extends SettingValue {
  const IntSetting(this.value);
  final int value;
  @override
  List<Object?> get props => [value];
}

/// Field 4, fixed64.
final class DoubleSetting extends SettingValue {
  const DoubleSetting(this.value);
  final double value;
  @override
  List<Object?> get props => [value];
}

/// Field 5.
final class StringSetting extends SettingValue {
  const StringSetting(this.value);
  final String value;
  @override
  List<Object?> get props => [value];
}

/// Field 6, repeated. An empty list can't be told apart from no value: both read as this, empty.
final class StringListSetting extends SettingValue {
  const StringListSetting(this.value);
  final List<String> value;
  @override
  List<Object?> get props => [value];
}

/// One setting: a key and exactly one value. The value is always written, even when false, 0
/// or empty.
class BackupSetting with BackupValue {
  BackupSetting({required this.key, required this.value});

  final String key;
  final SettingValue value;

  factory BackupSetting.decode(List<int> bytes) {
    var key = '';
    SettingValue value = const StringListSetting([]);
    final strings = <String>[];
    final r = ProtoReader(bytes);
    while (r.next()) {
      switch (r.field) {
        case 1:
          key = r.readString();
        case 2:
          value = BoolSetting(r.readBool());
        case 3:
          value = IntSetting(r.readSint64());
        case 4:
          value = DoubleSetting(r.readDouble());
        case 5:
          value = StringSetting(r.readString());
        case 6:
          strings.add(r.readString());
          value = StringListSetting(List.of(strings));
        default:
          r.skip();
      }
    }
    return BackupSetting(key: key, value: value);
  }

  Uint8List encode() => encodeMessage((w) {
    w.writeString(1, key, always: true);
    switch (value) {
      case BoolSetting(:final value):
        w.writeBool(2, value, always: true);
      case IntSetting(:final value):
        w.writeSint64(3, value, always: true);
      case DoubleSetting(:final value):
        w.writeDouble(4, value, always: true);
      case StringSetting(:final value):
        w.writeString(5, value, always: true);
      case StringListSetting(:final value):
        for (final s in value) {
          w.writeString(6, s, always: true);
        }
    }
  });

  @override
  List<Object?> get props => [key, value];
}

/// An LNReader plugin repo (`ShioriExtras.novelRepos`).
class BackupNovelSourceRepo with BackupValue {
  BackupNovelSourceRepo({required this.url, this.name = ''});

  final String url;
  final String name;

  factory BackupNovelSourceRepo.decode(List<int> bytes) {
    var url = '', name = '';
    final r = ProtoReader(bytes);
    while (r.next()) {
      switch (r.field) {
        case 1:
          url = r.readString();
        case 2:
          name = r.readString();
        default:
          r.skip();
      }
    }
    return BackupNovelSourceRepo(url: url, name: name);
  }

  Uint8List encode() => encodeMessage((w) {
    w.writeString(1, url, always: true);
    w.writeString(2, name);
  });

  @override
  List<Object?> get props => [url, name];
}

/// A manga source repo that isn't an APK repo (`ShioriExtras.mangaRepos`). All three fields are
/// always written.
class BackupMangaSourceRepo with BackupValue {
  BackupMangaSourceRepo({
    required this.url,
    this.name = '',
    required this.kind,
  });

  /// A Yorin JS `index.json`.
  static const kindYorinJs = 'yorin-js';

  /// An Aidoku source list.
  static const kindAidoku = 'aidoku';

  /// The repos of the shim formats (sources step 3); this app keeps them with its media repos
  /// (`media_source_repo.kind` is the format).
  static const kindPaperback = 'paperback';
  static const kindMana = 'mana';
  static const kindSuwatte = 'suwatte';
  static const kindSeanime = 'seanime';
  static const shimKinds = {kindPaperback, kindMana, kindSuwatte, kindSeanime};

  /// An IReader index, for its JS and its APK/JAR entries alike: one kind (docs/media-backup-format.md,
  /// "ShioriExtras"). This app keeps it with its novel repos (`novel_source_repo.kind = 'ireader'`) and, on Android,
  /// in `manga.hostedSources.repositories` for the JVM host.
  static const kindIReader = 'ireader';

  /// A Kotatsu parsers file (its address) and a Shosetsu repository (sources step 4, the JVM host).
  static const kindKotatsu = 'kotatsu';
  static const kindShosetsu = 'shosetsu';

  final String url;
  final String name;
  final String kind;

  factory BackupMangaSourceRepo.decode(List<int> bytes) {
    var url = '', name = '', kind = '';
    final r = ProtoReader(bytes);
    while (r.next()) {
      switch (r.field) {
        case 1:
          url = r.readString();
        case 2:
          name = r.readString();
        case 3:
          kind = r.readString();
        default:
          r.skip();
      }
    }
    return BackupMangaSourceRepo(url: url, name: name, kind: kind);
  }

  Uint8List encode() => encodeMessage((w) {
    w.writeString(1, url, always: true);
    w.writeString(2, name, always: true);
    w.writeString(3, kind, always: true);
  });

  @override
  List<Object?> get props => [url, name, kind];
}
