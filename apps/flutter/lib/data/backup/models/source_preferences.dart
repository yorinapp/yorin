// Mihon's per-source preferences (top-level 105).
//
// Ported from apps/android/app/src/main/java/eu/kanade/tachiyomi/data/backup/models/BackupPreference.kt:
// `BackupSourcePreferences(sourceKey, prefs)` where each `BackupPreference(key, value)` holds a sealed
// `PreferenceValue`. kotlinx encodes a sealed value as a message with the class's serial name in field 1 and the
// value message in field 2; every value class keeps its value in its own field 1.
import 'dart:typed_data';

import '../value.dart';
import '../wire.dart';

/// The value of a [BackupPreference]: one of Mihon's six `PreferenceValue` classes.
sealed class BackupPreferenceValue with BackupValue {
  const BackupPreferenceValue();

  /// The package of Mihon's `PreferenceValue` classes, which is their serial name's prefix.
  static const serialPrefix = 'eu.kanade.tachiyomi.data.backup.models.';

  /// The class name kotlinx writes in field 1.
  String get serialName;

  void _writeValue(ProtoWriter w);

  static BackupPreferenceValue? decode(List<int> bytes) {
    String? name;
    Uint8List? value;
    final r = ProtoReader(bytes);
    while (r.next()) {
      switch (r.field) {
        case 1:
          name = r.readString();
        case 2:
          value = r.readBytes();
        default:
          r.skip();
      }
    }
    if (name == null) return null;
    final inner = value ?? Uint8List(0);
    final short = name.startsWith(serialPrefix) ? name.substring(serialPrefix.length) : name;
    switch (short) {
      case 'IntPreferenceValue':
        return BackupIntPreference(_one(inner, (r) => r.readInt()) ?? 0);
      case 'LongPreferenceValue':
        return BackupLongPreference(_one(inner, (r) => r.readInt()) ?? 0);
      case 'FloatPreferenceValue':
        return BackupFloatPreference(_one(inner, (r) => r.readFloat()) ?? 0);
      case 'StringPreferenceValue':
        return BackupStringPreference(_one(inner, (r) => r.readString()) ?? '');
      case 'BooleanPreferenceValue':
        return BackupBoolPreference(_one(inner, (r) => r.readBool()) ?? false);
      case 'StringSetPreferenceValue':
        final values = <String>[];
        final s = ProtoReader(inner);
        while (s.next()) {
          if (s.field == 1) {
            values.add(s.readString());
          } else {
            s.skip();
          }
        }
        return BackupStringSetPreference(values);
    }
    return null;
  }

  static T? _one<T>(Uint8List bytes, T Function(ProtoReader) read) {
    T? out;
    final r = ProtoReader(bytes);
    while (r.next()) {
      if (r.field == 1) {
        out = read(r);
      } else {
        r.skip();
      }
    }
    return out;
  }

  Uint8List encode() => encodeMessage((w) {
        w.writeString(1, '$serialPrefix$serialName', always: true);
        w.writeMessage(2, _writeValue);
      });
}

class BackupIntPreference extends BackupPreferenceValue {
  const BackupIntPreference(this.value);
  final int value;
  @override
  String get serialName => 'IntPreferenceValue';
  @override
  void _writeValue(ProtoWriter w) => w.writeInt(1, value, always: true);
  @override
  List<Object?> get props => [value];
}

class BackupLongPreference extends BackupPreferenceValue {
  const BackupLongPreference(this.value);
  final int value;
  @override
  String get serialName => 'LongPreferenceValue';
  @override
  void _writeValue(ProtoWriter w) => w.writeInt(1, value, always: true);
  @override
  List<Object?> get props => [value];
}

class BackupFloatPreference extends BackupPreferenceValue {
  const BackupFloatPreference(this.value);
  final double value;
  @override
  String get serialName => 'FloatPreferenceValue';
  @override
  void _writeValue(ProtoWriter w) => w.writeFloat(1, value, always: true);
  @override
  List<Object?> get props => [value];
}

class BackupStringPreference extends BackupPreferenceValue {
  const BackupStringPreference(this.value);
  final String value;
  @override
  String get serialName => 'StringPreferenceValue';
  @override
  void _writeValue(ProtoWriter w) => w.writeString(1, value, always: true);
  @override
  List<Object?> get props => [value];
}

class BackupBoolPreference extends BackupPreferenceValue {
  const BackupBoolPreference(this.value);
  final bool value;
  @override
  String get serialName => 'BooleanPreferenceValue';
  @override
  void _writeValue(ProtoWriter w) => w.writeBool(1, value, always: true);
  @override
  List<Object?> get props => [value];
}

class BackupStringSetPreference extends BackupPreferenceValue {
  const BackupStringSetPreference(this.value);
  final List<String> value;
  @override
  String get serialName => 'StringSetPreferenceValue';
  @override
  void _writeValue(ProtoWriter w) {
    for (final item in value) {
      w.writeString(1, item, always: true);
    }
  }

  @override
  List<Object?> get props => [value];
}

/// One preference: its key and value.
class BackupPreference with BackupValue {
  const BackupPreference({required this.key, required this.value});

  final String key;
  final BackupPreferenceValue value;

  /// Null when the value is of a class this app does not know.
  static BackupPreference? decode(List<int> bytes) {
    var key = '';
    BackupPreferenceValue? value;
    final r = ProtoReader(bytes);
    while (r.next()) {
      switch (r.field) {
        case 1:
          key = r.readString();
        case 2:
          value = BackupPreferenceValue.decode(r.readBytes());
        default:
          r.skip();
      }
    }
    return value == null ? null : BackupPreference(key: key, value: value);
  }

  Uint8List encode() => encodeMessage((w) {
        w.writeString(1, key, always: true);
        w.writeBytes(2, value.encode());
      });

  @override
  List<Object?> get props => [key, value];
}

/// Mihon's `BackupSourcePreferences` (top-level 105): the preferences of one source, under the name of its
/// SharedPreferences file (`source_<id>`).
class BackupSourcePreferences with BackupValue {
  const BackupSourcePreferences({required this.sourceKey, required this.prefs});

  final String sourceKey;
  final List<BackupPreference> prefs;

  factory BackupSourcePreferences.decode(List<int> bytes) {
    var key = '';
    final prefs = <BackupPreference>[];
    final r = ProtoReader(bytes);
    while (r.next()) {
      switch (r.field) {
        case 1:
          key = r.readString();
        case 2:
          final pref = BackupPreference.decode(r.readBytes());
          if (pref != null) prefs.add(pref);
        default:
          r.skip();
      }
    }
    return BackupSourcePreferences(sourceKey: key, prefs: prefs);
  }

  Uint8List encode() => encodeMessage((w) {
        w.writeString(1, sourceKey, always: true);
        for (final pref in prefs) {
          w.writeBytes(2, pref.encode());
        }
      });

  @override
  List<Object?> get props => [sourceKey, prefs];
}
