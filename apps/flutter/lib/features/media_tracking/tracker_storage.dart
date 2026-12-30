/// Where the TV trackers keep their tokens (secure storage) and sync bookkeeping (preferences), behind small
/// interfaces so tests use memory.
library;

import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Small string values, read synchronously once loaded.
abstract interface class TrackerValues {
  String? getString(String key);

  /// A bool the settings store wrote (`null` when unset or of another type).
  bool? getBool(String key);
  Future<void> setString(String key, String? value);
}

/// Secrets such as access tokens, never in backups.
abstract interface class TrackerSecrets {
  Future<String?> read(String key);
  Future<void> write(String key, String? value);
}

class MemoryTrackerValues implements TrackerValues {
  final Map<String, String> _map = {};
  final Map<String, bool> bools = {};

  @override
  String? getString(String key) => _map[key];

  @override
  bool? getBool(String key) => bools[key];

  @override
  Future<void> setString(String key, String? value) async {
    if (value == null) {
      _map.remove(key);
    } else {
      _map[key] = value;
    }
  }
}

class MemoryTrackerSecrets implements TrackerSecrets {
  final Map<String, String> _map = {};

  @override
  Future<String?> read(String key) async => _map[key];

  @override
  Future<void> write(String key, String? value) async {
    if (value == null) {
      _map.remove(key);
    } else {
      _map[key] = value;
    }
  }
}

class PrefsTrackerValues implements TrackerValues {
  PrefsTrackerValues(this._prefs);

  final SharedPreferences _prefs;

  static Future<PrefsTrackerValues> open() async => PrefsTrackerValues(await SharedPreferences.getInstance());

  @override
  String? getString(String key) {
    final value = _prefs.get(key);
    return value is String ? value : null;
  }

  @override
  bool? getBool(String key) {
    final value = _prefs.get(key);
    return value is bool ? value : null;
  }

  @override
  Future<void> setString(String key, String? value) async {
    if (value == null) {
      await _prefs.remove(key);
    } else {
      await _prefs.setString(key, value);
    }
  }
}

class SecureTrackerSecrets implements TrackerSecrets {
  SecureTrackerSecrets([FlutterSecureStorage? storage]) : _storage = storage ?? const FlutterSecureStorage();

  final FlutterSecureStorage _storage;

  @override
  Future<String?> read(String key) async {
    try {
      return await _storage.read(key: key);
    } on Object {
      return null;
    }
  }

  @override
  Future<void> write(String key, String? value) async {
    if (value == null) {
      await _storage.delete(key: key);
    } else {
      await _storage.write(key: key, value: value);
    }
  }
}

final trackerValuesProvider = FutureProvider<TrackerValues>((ref) => PrefsTrackerValues.open());
final trackerSecretsProvider = Provider<TrackerSecrets>((ref) => SecureTrackerSecrets());

/// A JSON object kept in one value.
Map<String, Object?> readJsonMap(TrackerValues values, String key) {
  final text = values.getString(key);
  if (text == null) return {};
  try {
    final decoded = jsonDecode(text);
    return decoded is Map ? decoded.cast<String, Object?>() : {};
  } on FormatException {
    return {};
  }
}

Future<void> writeJson(TrackerValues values, String key, Object? json) =>
    values.setString(key, jsonEncode(json));
