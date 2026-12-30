import 'package:collection/collection.dart';

/// The type a setting is stored with. Matches the backup's `Setting` value fields (`ShioriExtras` field 5,
/// docs/media-backup-format.md): 2 bool, 3 sint64, 4 double, 5 string, 6 repeated string.
enum SettingKind { bool, int, double, string, strings }

/// One setting value as the backup and sync carry it: exactly one of the five kinds.
sealed class SettingValue {
  const SettingValue();

  SettingKind get kind;

  /// The plain Dart value (`bool`, `int`, `double`, `String` or `List<String>`).
  Object get raw;

  /// Wraps a plain Dart value of one of the five kinds; null for anything else.
  static SettingValue? fromRaw(Object? raw) => switch (raw) {
    final bool v => BoolSetting(v),
    final int v => IntSetting(v),
    final double v => DoubleSetting(v),
    final String v => StringSetting(v),
    final List<String> v => StringsSetting(v),
    final List<Object?> v when v.every((e) => e is String) => StringsSetting(v.cast<String>()),
    _ => null,
  };
}

final class BoolSetting extends SettingValue {
  const BoolSetting(this.value);
  final bool value;
  @override
  SettingKind get kind => SettingKind.bool;
  @override
  Object get raw => value;
  @override
  bool operator ==(Object other) => other is BoolSetting && other.value == value;
  @override
  int get hashCode => value.hashCode;
  @override
  String toString() => 'BoolSetting($value)';
}

final class IntSetting extends SettingValue {
  const IntSetting(this.value);
  final int value;
  @override
  SettingKind get kind => SettingKind.int;
  @override
  Object get raw => value;
  @override
  bool operator ==(Object other) => other is IntSetting && other.value == value;
  @override
  int get hashCode => value.hashCode;
  @override
  String toString() => 'IntSetting($value)';
}

final class DoubleSetting extends SettingValue {
  const DoubleSetting(this.value);
  final double value;
  @override
  SettingKind get kind => SettingKind.double;
  @override
  Object get raw => value;
  @override
  bool operator ==(Object other) => other is DoubleSetting && other.value == value;
  @override
  int get hashCode => value.hashCode;
  @override
  String toString() => 'DoubleSetting($value)';
}

final class StringSetting extends SettingValue {
  const StringSetting(this.value);
  final String value;
  @override
  SettingKind get kind => SettingKind.string;
  @override
  Object get raw => value;
  @override
  bool operator ==(Object other) => other is StringSetting && other.value == value;
  @override
  int get hashCode => value.hashCode;
  @override
  String toString() => 'StringSetting($value)';
}

final class StringsSetting extends SettingValue {
  StringsSetting(List<String> value) : value = List.unmodifiable(value);
  final List<String> value;
  @override
  SettingKind get kind => SettingKind.strings;
  @override
  Object get raw => value;
  @override
  bool operator ==(Object other) => other is StringsSetting && const ListEquality<String>().equals(other.value, value);
  @override
  int get hashCode => const ListEquality<String>().hash(value);
  @override
  String toString() => 'StringsSetting($value)';
}
